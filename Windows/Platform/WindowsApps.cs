using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using Microsoft.Win32.SafeHandles;

namespace Guard;

/// <summary>Session-local discovery, read-only selection, and one normal window close.</summary>
public static class WindowsApps
{
    private static readonly int OwnPid;
    private static readonly int OwnSession;

    static WindowsApps()
    {
        using var self = Process.GetCurrentProcess();
        OwnPid = self.Id;
        OwnSession = self.SessionId;
    }

    // A filename can trigger a reminder. It is never sufficient to request a quit.
    // Only candidate applications need their start time and window checked.
    public static MonitorSnapshot Scan()
    {
        try
        {
            var chats = new List<AppInstance>();
            var controllers = new List<AppInstance>();
            bool host = false;
            var processes = Process.GetProcesses();
            try
            {
                foreach (var process in processes)
                {
                    var name = process.ProcessName + ".exe";
                    bool chat = Names.Matches(name, AppRole.Chat);
                    bool controller = Names.Matches(name, AppRole.Controller);
                    if (!(chat || controller || Names.IsHost(name)) ||
                        process.Id == OwnPid || process.SessionId != OwnSession) continue;
                    if (!chat && !controller) { host = true; continue; }

                    long started = 0;
                    bool window = false;
                    try
                    {
                        using var handle = OpenForQuery(process.Id);
                        if (!handle.IsInvalid) started = Started(handle);
                        window = process.MainWindowHandle != IntPtr.Zero;
                    }
                    catch (Exception e) when (Unavailable(e))
                    {
                        // A disappearing or inaccessible candidate may still warrant a warning.
                    }
                    (chat ? chats : controllers).Add(new AppInstance(process.Id, started, name, window));
                }
            }
            finally
            {
                foreach (var process in processes) process.Dispose();
            }
            return new MonitorSnapshot(true, chats.ToArray(), controllers.ToArray(), host);
        }
        catch (Exception e) when (Unavailable(e)) { return MonitorSnapshot.Unknown; }
    }

    /// <summary>Return a path for user review. No binding or trust follows from discovery.</summary>
    public static string? SuggestPath(AppInstance instance)
    {
        if (instance == null) return null;
        var role = Names.Matches(instance.Name, AppRole.Chat) ? AppRole.Chat : AppRole.Controller;
        if (!Candidate(instance, role)) return null;
        try
        {
            using var handle = OpenForQuery(instance.Pid);
            return RunningPath(handle, instance);
        }
        catch (Exception e) when (Unavailable(e)) { return null; }
    }

    /// <summary>Read a publisher and version for a rule. No executable is started.</summary>
    public static VerifiedFile? InspectForRule(string path)
    {
        try
        {
            using var file = Signatures.Open(path);
            return file == null ? null : Signatures.Read(file);
        }
        catch (Exception e) when (Unavailable(e)) { return null; }
    }

    public static VerifiedFile? Inspect(string path, AppRole role)
    {
        if (!Names.IsLocalPath(path) || !Names.Matches(Path.GetFileName(path), role)) return null;
        var identity = InspectForRule(path);
        return identity != null && identity.ValidFor(role) ? identity : null;
    }

    /// <summary>
    /// Verify the exact pair again, including both signed files, while holding the
    /// process handles and read-only file handles. true means a request was sent.
    /// The app can still cancel the close or remain active in the system tray.
    /// </summary>
    public static bool RequestClose(PairBinding binding, AppInstance chat, AppInstance controller,
                                    Func<bool>? stillAuthorized = null)
    {
        if (binding == null || !binding.Valid || !Candidate(chat, AppRole.Chat) ||
            !Candidate(controller, AppRole.Controller) || !controller.HasWindow || chat.Pid == controller.Pid ||
            !Same(chat.Name, binding.Chat.FileName) || !Same(controller.Name, binding.Controller.FileName))
            return false;

        try
        {
            if (stillAuthorized != null && !stillAuthorized()) return false;
            using var source = OpenForQuery(chat.Pid);
            using var target = OpenForQuery(controller.Pid);
            if (!Same(RunningPath(source, chat), binding.Chat.Path) ||
                !Same(RunningPath(target, controller), binding.Controller.Path)) return false;

            using var chatFile = Signatures.Open(binding.Chat.Path);
            using var controllerFile = Signatures.Open(binding.Controller.Path);
            if (chatFile == null || controllerFile == null ||
                !Signatures.IsCurrent(chatFile, chat.StartedUtcTicks) ||
                !Signatures.IsCurrent(controllerFile, controller.StartedUtcTicks) ||
                Signatures.Read(chatFile) != binding.Chat ||
                (stillAuthorized != null && !stillAuthorized()) ||
                Signatures.Read(controllerFile) != binding.Controller) return false;

            // The files may be large. Recheck overlap, ambiguity, session and
            // launch times after verification and before posting a normal close.
            if (GuardEngine.Select(Scan(), binding, out var liveChat, out var liveTarget) != GuardStatus.Verifying ||
                liveChat != chat || liveTarget != controller) return false;
            using var app = Process.GetProcessById(controller.Pid);
            var window = app.MainWindowHandle;
            if (window == IntPtr.Zero ||
                !Signatures.IsCurrent(chatFile, chat.StartedUtcTicks) ||
                !Signatures.IsCurrent(controllerFile, controller.StartedUtcTicks) ||
                !Same(RunningPath(source, chat), binding.Chat.Path) ||
                !Same(RunningPath(target, controller), binding.Controller.Path) ||
                GetWindowThreadProcessId(window, out var owner) == 0 || owner != controller.Pid) return false;
            if (stillAuthorized != null && !stillAuthorized()) return false;
            return app.CloseMainWindow();
        }
        catch (Exception e) when (Unavailable(e)) { return false; }
    }

    private static bool Candidate(AppInstance app, AppRole role) =>
        app != null && app.Pid > 0 && app.Pid != OwnPid && app.StartedUtcTicks > 0 &&
        Names.Matches(app.Name, role);

    private static bool Same(string? left, string right) =>
        string.Equals(left, right, StringComparison.OrdinalIgnoreCase);

    private static bool Unavailable(Exception e) =>
        e is ArgumentException or IOException or UnauthorizedAccessException or SecurityException or
             InvalidOperationException or ExternalException or NotSupportedException or
             CryptographicException or TypeLoadException or OverflowException or OperationCanceledException;

    // PROCESS_QUERY_LIMITED_INFORMATION and SYNCHRONIZE. We never acquire
    // PROCESS_TERMINATE, memory access or input-control privileges.
    private static SafeProcessHandle OpenForQuery(int pid) => OpenProcess(0x1000 | 0x100000, false, pid);

    private static long Started(SafeProcessHandle process) =>
        GetProcessTimes(process, out long started, out _, out _, out _) && started > 0
            ? DateTime.FromFileTimeUtc(started).Ticks : 0;

    private static string? RunningPath(SafeProcessHandle process, AppInstance app)
    {
        const uint WaitTimeout = 258;
        if (process.IsInvalid || Started(process) != app.StartedUtcTicks ||
            !ProcessIdToSessionId(app.Pid, out int session) || session != OwnSession) return null;
        var path = new char[32768];
        int length = path.Length;
        if (!QueryFullProcessImageNameW(process, 0, path, ref length) || length < 1 || length >= path.Length ||
            WaitForSingleObject(process, 0) != WaitTimeout) return null;
        string value = new string(path, 0, length);
        return Names.IsLocalPath(value) && Same(Path.GetFileName(value), app.Name) ? value : null;
    }

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern SafeProcessHandle OpenProcess(uint rights, bool inheritHandle, int pid);

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern bool GetProcessTimes(SafeProcessHandle process, out long creation, out long exit,
                                                out long kernel, out long user);

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern bool ProcessIdToSessionId(int pid, out int session);

    [DllImport("kernel32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern bool QueryFullProcessImageNameW(SafeProcessHandle process, int flags, [Out] char[] path,
                                                          ref int length);

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern uint WaitForSingleObject(SafeProcessHandle handle, uint milliseconds);

    [DllImport("user32.dll", ExactSpelling = true)]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);
}
