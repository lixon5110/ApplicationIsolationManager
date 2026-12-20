using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading;
using Forms = System.Windows.Forms;

namespace Guard.Tests;

internal static class WindowsAppsTests
{
    private const string Child = "--guard-identity-test-window";
    private static bool Hosted =>
        Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true" &&
        Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") == "github-hosted";
    private static bool Live => Hosted || Environment.GetEnvironmentVariable("GUARD_LIVE_TESTS") == "1";

    // Compiled into the tests only. Child processes have a short independent
    // lifetime even if the supervising test is interrupted.
    public static bool RunFixture(string[] args)
    {
        if (args.Length != 1 || args[0] != Child) return false;
        if (!Live) return true;
        using var window = new Forms.Form { Text = "Guard test window", Width = 260, Height = 130 };
        using var stop = new Forms.Timer { Interval = 30000 };
        stop.Tick += (_, _) => window.Close();
        stop.Start();
        Forms.Application.Run(window);
        return true;
    }

    public static void Run()
    {
        Check.Group("Windows selection and session boundaries", Selection);
        Check.Group("Windows Authenticode identity", MicrosoftSignature);
        if (Live) Check.Group("Owned GUI fixtures and normal close", OwnedApps);
        else Console.WriteLine("SKIP owned windows (set GUARD_LIVE_TESTS=1 in a disposable Windows session)");
    }

    private static void Selection()
    {
        Check.That(WindowsApps.Scan().Available, "current Windows session can be observed");
        foreach (string path in new[]
        {
            "", "WeChat.exe", @"\\unavailable\share\WeChat.exe", @"\\?\C:\Weixin.exe",
            @"C:\skydive.exe:other", @"C:\Apps\..\Skydive.exe", @"C:\directory\image.dll"
        })
            Check.That(WindowsApps.InspectForRule(path) == null, "unsafe or inapplicable selection rejected");
        Check.That(WindowsApps.Inspect(@"C:\Apps\ChatGPT.exe", AppRole.Controller) == null, "no host binding");
        Check.That(WindowsApps.Inspect(@"C:\Apps\WeChat.exe", AppRole.Controller) == null, "no chat as controller");
        Check.That(WindowsApps.Inspect(@"C:\Apps\Skydive.exe", AppRole.Chat) == null, "no controller as chat");
        using var self = Process.GetCurrentProcess();
        var fake = new AppInstance(self.Id, self.StartTime.ToUniversalTime().Ticks, "Skydive.exe", true);
        Check.That(WindowsApps.SuggestPath(fake) == null, "the guard cannot target itself");
        Check.That(WindowsApps.SuggestPath(fake with { Pid = -1 }) == null, "no negative PID");
    }

    private static void MicrosoftSignature()
    {
        // Read known Microsoft files as data only. Do not assume every Windows
        // component has an embedded signature (many are catalog-signed).
        string programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        string[] candidates =
        {
            Path.Combine(programFiles, "dotnet", "dotnet.exe"),
            Path.Combine(programFiles, "PowerShell", "7", "pwsh.exe"),
            Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe")
        };
        var identity = candidates.Where(File.Exists).Select(WindowsApps.InspectForRule)
            .FirstOrDefault(file => file != null && file.Publisher.IndexOf("Microsoft", StringComparison.OrdinalIgnoreCase) >= 0);
        if (identity == null && !Hosted)
        {
            Console.WriteLine("SKIP no supported Microsoft-signed test file");
            return;
        }
        Check.That(identity != null, "Windows trusts a Microsoft-signed test executable");
        Check.That(AppRule.FromFile(identity!).Valid, "X.500 name and signed version make a valid rule");
        using var input = File.OpenRead(identity!.Path);
        using var sha = SHA256.Create();
        string digest = BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "");
        Check.That(digest == identity.Digest, "selected identity pins the complete executable");
        Check.That(WindowsApps.Inspect(identity.Path, AppRole.Controller) == null,
                   "trust alone cannot bind an unrelated executable");
    }

    private static void OwnedApps()
    {
        string directory = Directory.CreateDirectory(
            Path.Combine(Path.GetTempPath(), "GuardWindows-" + Guid.NewGuid().ToString("N"))).FullName;
        try
        {
            var test = Assembly.GetExecutingAssembly().Location;
            var root = Path.GetDirectoryName(test)!;
            foreach (string file in new[] { "Guard.Core.dll", "SkydiveWeChatGuard.exe", "Tomlyn.dll" })
            {
                string dependency = Path.Combine(root, file);
                if (File.Exists(dependency)) File.Copy(dependency, Path.Combine(directory, file));
            }
            string chatPath = Path.Combine(directory, "Weixin.exe");
            string controllerPath = Path.Combine(directory, "Skydive.exe");
            foreach (string path in new[] { chatPath, controllerPath })
            {
                File.Copy(test, path);
                if (File.Exists(test + ".config")) File.Copy(test + ".config", path + ".config");
            }
            Check.That(WindowsApps.InspectForRule(chatPath) == null, "unsigned synthetic executable not trusted");
            Check.That(WindowsApps.Inspect(controllerPath, AppRole.Controller) == null, "exact name is insufficient");

            using var chatProcess = StartChild(chatPath);
            try
            {
                using var controlProcess = StartChild(controllerPath);
                try { ObservePair(chatProcess, chatPath, controlProcess, controllerPath); }
                finally { CloseChild(controlProcess); }
            }
            finally { CloseChild(chatProcess); }
        }
        finally { Directory.Delete(directory, true); }
    }

    private static Process StartChild(string path) => Process.Start(new ProcessStartInfo(path, Child)
    {
        UseShellExecute = false,
        WorkingDirectory = Path.GetDirectoryName(path)!,
        CreateNoWindow = true
    }) ?? throw new InvalidOperationException("Test window failed to start");

    private static void CloseChild(Process child)
    {
        if (child.HasExited) return;
        child.Refresh();
        if (!child.HasExited) child.CloseMainWindow();
        if (!child.WaitForExit(32000)) throw new TimeoutException("Owned test window did not exit.");
    }

    private static void ObservePair(Process chatProcess, string chatPath, Process controlProcess, string controlPath)
    {
        var timer = Stopwatch.StartNew();
        AppInstance? chat = null, controller = null;
        while (timer.Elapsed < TimeSpan.FromSeconds(12) && !chatProcess.HasExited && !controlProcess.HasExited)
        {
            var scan = WindowsApps.Scan();
            chat = scan.Chats.SingleOrDefault(a => a.Pid == chatProcess.Id);
            controller = scan.Controllers.SingleOrDefault(a => a.Pid == controlProcess.Id);
            if (chat?.HasWindow == true && controller?.HasWindow == true) break;
            Thread.Sleep(100);
        }
        Check.That(chat?.HasWindow == true && controller?.HasWindow == true,
                   "both owned windows observed in one snapshot");
        Check.That(string.Equals(WindowsApps.SuggestPath(chat!), chatPath, StringComparison.OrdinalIgnoreCase),
                   "chat path comes from the running image");
        Check.That(string.Equals(WindowsApps.SuggestPath(controller!), controlPath, StringComparison.OrdinalIgnoreCase),
                   "controller path comes from the running image");
        Check.That(WindowsApps.SuggestPath(controller! with { StartedUtcTicks = 1 }) == null, "stale PID rejected");
        Check.That(WindowsApps.SuggestPath(controller! with { Name = "WeChat.exe" }) == null, "name mismatch rejected");
        Check.That(WindowsApps.SuggestPath(controller! with { Name = "Codex.exe" }) == null, "host not suggested");

        var binding = new PairBinding(
            new VerifiedFile(chatPath, "CN=Fixture", "Test", "Weixin.exe", new string('A', 64)),
            new VerifiedFile(controlPath, "CN=Fixture", "Test", "Skydive.exe", new string('B', 64)));
        Check.That(binding.Valid, "synthetic binding shape passes basic validation");
        bool authorizationChecked = false;
        Check.That(!WindowsApps.RequestClose(binding, chat!, controller!, () => { authorizationChecked = true; return false; })
                   && authorizationChecked, "withdrawn permission blocks a close");
        Check.That(!WindowsApps.RequestClose(binding, chat!, controller!), "forged selection never triggers a close");
        Check.That(!controlProcess.HasExited && !chatProcess.HasExited, "the production driver left both fixtures running");

        // Directly exercise the OS close API on only our own disposable child.
        // There is no test bypass in the shipping signature validation path.
        controlProcess.Refresh();
        Check.That(controlProcess.CloseMainWindow(), "OS accepted a normal close for our test window");
        Check.That(controlProcess.WaitForExit(5000), "owned controller exited");
        Check.That(!chatProcess.HasExited, "chat fixture continued running");
        Check.That(WindowsApps.SuggestPath(controller!) == null, "stale instance gone after exit");
        Check.That(!WindowsApps.Scan().Controllers.Any(a => a.Pid == controlProcess.Id), "scan no longer lists child");
    }
}
