using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using static Guard.Tests.Check;

namespace Guard.Tests;

// Runs the actual, unmodified WinExe on a fresh hosted runner. No test command
// line, special exit action or remote control surface is added to the product.
internal static class LaunchTests
{
    private delegate bool Visitor(IntPtr hwnd, IntPtr param);

    [DllImport("user32.dll")]
    private static extern bool EnumThreadWindows(uint threadId, Visitor visitor, IntPtr param);
    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("kernel32.dll")]
    private static extern bool IsWow64Process2(IntPtr process, out ushort image, out ushort machine);

    private static bool HasVisibleWindow(Process child)
    {
        child.Refresh();
        bool visible = false;
        foreach (ProcessThread thread in child.Threads)
        {
            using (thread)
            {
                EnumThreadWindows((uint)thread.Id, (hwnd, _) =>
                {
                    visible |= IsWindowVisible(hwnd);
                    return !visible;
                }, IntPtr.Zero);
            }
        }
        return visible;
    }

    private static Process Start(string path, bool background) => Process.Start(new ProcessStartInfo(
        path, background ? "--background" : "")
    {
        UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(path)!
    }) ?? throw new InvalidOperationException("Guard launch failed");

    public static bool Hosted => Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true" &&
        Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") == "github-hosted";

    // Used immediately before and after uninstall on an empty hosted profile.
    // One run binds the installed copy, the other binds the portable copy.
    public static void VerifyLoginFixture(string path, bool create)
    {
        var temp = Path.GetFullPath(Environment.GetEnvironmentVariable("RUNNER_TEMP")!).TrimEnd('\\') + @"\Guard-";
        if (!Hosted || !Path.GetFullPath(path).StartsWith(temp, StringComparison.OrdinalIgnoreCase) ||
            Path.GetFileName(path) != "SkydiveWeChatGuard.exe" || !File.Exists(path))
            throw new InvalidOperationException("Expected the disposable guard fixture");
        var shortcut = new LoginShortcut(path);
        That(shortcut.State() == (create ? StartupState.Off : StartupState.On), "expected fixture ownership");
        That(shortcut.Set(create), "toggle only the test copy's sign-in shortcut");
    }

    public static void Run(string path)
    {
        if (!Hosted || Path.GetFileName(path) != "SkydiveWeChatGuard.exe" || !Path.IsPathRooted(path))
            throw new InvalidOperationException("Only test the packaged app on disposable hosted runners.");
        string pref = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "SkydiveWeChatGuard", "preferences.xml");
        That(!File.Exists(pref), "launch test requires a new profile");
        using var first = Start(path, true);
        try
        {
            That(first.WaitForInputIdle(12000) && !first.HasExited, "tray app started");
            That(IsWow64Process2(first.Handle, out ushort image, out ushort machine), "identify actual process");
            Console.WriteLine("Guard architecture: OS 0x{0:X4}, guest 0x{1:X4}", machine, image);
            That(!HasVisibleWindow(first), "login launch starts without an open settings window");
            using var second = Start(path, false);
            That(second.WaitForExit(10000) && second.ExitCode == 0, "second process signals and exits");
            var timer = Stopwatch.StartNew();
            while (!first.HasExited && timer.ElapsedMilliseconds < 10000 && !HasVisibleWindow(first))
                Thread.Sleep(70);
            That(!first.HasExited && HasVisibleWindow(first), "original tray instance opened its settings");
            That(!File.Exists(pref), "first launch gives no automatic quit authorization");
        }
        finally
        {
            // This is the child we just launched on the disposable runner. The
            // shipping app has no force-quit code or special exit endpoint.
            if (!first.HasExited) first.Kill();
            if (!first.WaitForExit(5000)) throw new TimeoutException("Guard test child did not exit");
        }
    }
}
