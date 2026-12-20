using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using static Guard.Tests.Check;

namespace Guard.Tests;

/// <summary>
/// Exercise the real dispatcher, local preference store and file watcher. Every
/// desktop scan, quit action and chime is injected. Tests never start the polling timer.
/// </summary>
internal static class SessionTests
{
    private static readonly AppInstance Chat = new(101, 500, "Weixin.exe", true);
    private static readonly AppInstance Sky = new(202, 600, "Skydive.exe", true);
    private static readonly MonitorSnapshot Quiet = new(true, new[] { Chat }, Array.Empty<AppInstance>(), true);
    private static readonly MonitorSnapshot Both = Quiet with { Controllers = new[] { Sky } };
    private static readonly PairBinding Pair = new(
        new VerifiedFile(@"C:\Fixture\Weixin.exe", "CN=Local Fixture", "Sample", Chat.Name, new string('1', 64)),
        new VerifiedFile(@"C:\Fixture\Skydive.exe", "CN=Local Fixture", "Sample", Sky.Name, new string('2', 64)));
    private static readonly AppRule Denied = AppRule.FromFile(Pair.Chat);
    private static readonly AppRule Allowed = AppRule.Packaged("Example.Safe_publisher!Main", false);
    private const string PrivateValue = "UNRELATED-FIXTURE-VALUE";
    private static readonly Stopwatch Budget = new();

    public static void Run()
    {
        That(Application.Current.Dispatcher.CheckAccess() &&
             SynchronizationContext.Current is DispatcherSynchronizationContext,
             "session tests run on the application dispatcher");
        string temp = Path.Combine(Path.GetTempPath(), "GuardSession-" + Guid.NewGuid().ToString("N"));
        bool english = Theme.English;
        Budget.Restart();
        Directory.CreateDirectory(temp);
        try
        {
            DamageAndReset(Path.Combine(temp, "damage"));
            OverlapAndJournal(Path.Combine(temp, "overlap"));
            HostHints(Path.Combine(temp, "hosts"));
            CancelScan(Path.Combine(temp, "scan"));
            CancelVerification(Path.Combine(temp, "verification"));
            AcceptedRequest(Path.Combine(temp, "accepted"));
            RequestFallback(Path.Combine(temp, "rejected"));
            RestoreAndUndo(Path.Combine(temp, "restore"));
            ReviewAndInvalidate(Path.Combine(temp, "review"));
        }
        finally
        {
            Theme.English = english;
            Directory.Delete(temp, true);
        }
    }

    private static void Pump(Func<bool> ready, string label)
    {
        if (ready()) return;
        var frame = new DispatcherFrame();
        var timer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher.CurrentDispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(10)
        };
        var started = Budget.Elapsed;
        timer.Tick += (_, _) =>
        {
            if (ready() || Budget.Elapsed - started > TimeSpan.FromSeconds(5) ||
                Budget.Elapsed > TimeSpan.FromSeconds(17)) frame.Continue = false;
        };
        timer.Start();
        try { Dispatcher.PushFrame(frame); }
        finally { timer.Stop(); }
        if (!ready()) throw new TimeoutException("No session result for " + label);
    }

    private static void Finish(Task task)
    {
        Pump(() => task.IsCompleted, "dispatcher continuation");
        task.GetAwaiter().GetResult();
    }

    private static GuardSession Fixture(string root) =>
        new(root, () => Quiet, (_, _, _, _) => false, () => { });

    private static void DamageAndReset(string root)
    {
        Directory.CreateDirectory(root);
        string file = Path.Combine(root, "preferences.xml");
        var invalid = Encoding.UTF8.GetBytes("<guard mode='AutoQuit'>" + PrivateValue);
        File.WriteAllBytes(file, invalid);
        using (var damaged = Fixture(root))
        {
            That(damaged.Damaged && !damaged.FirstRun && damaged.Options.Mode == GuardMode.Remind &&
                 damaged.Options.Binding == null, "unreadable preferences do not imply consent");
            That(damaged.Entries.Any(e => e.Kind == Event.BadSettings), "bad preferences are visible");
            That(!damaged.Save(Preferences.Default) && File.ReadAllBytes(file).SequenceEqual(invalid),
                 "ordinary edit cannot rewrite damaged settings");
            That(damaged.Save(Preferences.Default, reset: true) && !damaged.Damaged, "explicit reset succeeds");
            That(damaged.Save(damaged.Options with { Mask = true, Language = "en" }), "persist display options");
        }
        using var fresh = Fixture(root);
        That(!fresh.FirstRun && !fresh.Damaged && fresh.Options.Mask && Theme.English, "preferences survive re-open");
        That(fresh.Entries.Count == 1 && fresh.Entries[0].Kind == Event.Started, "journal is session-only");
    }

    private static void OverlapAndJournal(string root)
    {
        int ui = Environment.CurrentManagedThreadId;
        int chimes = 0, previews = 0, prompts = 0, dismissals = 0, requests = 0;
        bool fail = false, workerScans = true, dispatcherEvents = true;
        var snapshot = Quiet;
        using var session = new GuardSession(root, () =>
        {
            workerScans &= Environment.CurrentManagedThreadId != ui;
            return fail ? throw new IOException(PrivateValue) : snapshot;
        }, (_, _, _, _) => { requests++; return true; }, () => chimes++);
        session.Changed += _ => dispatcherEvents &= Environment.CurrentManagedThreadId == ui;
        session.Prompt += preview => { if (preview) previews++; else prompts++; };
        session.Dismiss += () => dismissals++;
        That(session.FirstRun && session.Save(session.Options with { Chime = true }), "first-run sound opt-in");
        Finish(session.RefreshAsync());
        That(!session.Attention && session.Status == GuardStatus.Idle, "only the host and chat are present");
        session.Preview();
        That(previews == 1 && prompts == 0 && chimes == 0, "local preview cannot trigger the guard");
        session.Mute(true);
        snapshot = Both;
        Finish(session.RefreshAsync());
        Finish(session.RefreshAsync());
        That(session.IsMuted && prompts == 1 && chimes == 0 && session.Attention, "mute affects sound only");
        That(session.Entries.Count(x => x.Kind == Event.Overlap) == 1, "one overlap event for two scans");
        session.Mute(false);
        fail = true;
        Finish(session.RefreshAsync());
        That(session.HasWarning && !session.Snapshot.Available &&
             session.Entries.Any(x => x.Kind == Event.ScanError), "failed scan is visible without error payload");
        fail = false;
        Finish(session.RefreshAsync());
        That(prompts == 1 && chimes == 0, "an interrupted scan does not restart the overlap");
        int before = dismissals;
        snapshot = Quiet;
        Finish(session.RefreshAsync());
        That(dismissals > before && session.OverlapDuration == TimeSpan.Zero &&
             session.Entries.Any(x => x.Kind == Event.Ended), "observed exit dismisses and ends the episode");
        snapshot = Both;
        Finish(session.RefreshAsync());
        That(prompts == 2 && chimes == 1 && requests == 0, "next overlap rearms sound and reminder only");
        That(workerScans && dispatcherEvents, "scans run off the UI thread and changes return to it");
        session.Mute(true);
        That(session.Save(session.Options with { Chime = false }) && !session.IsMuted, "sound off clears mute");
        PrivateJournal(session);
        for (int i = 0; i < 120; ++i) session.Add(Event.Backup);
        session.Add(Event.Mode);
        That(session.Entries.Count == 100 && session.Entries[0].Kind == Event.Mode &&
             session.Entries.Skip(1).All(x => x.Kind == Event.Backup), "bounded, newest-first log");
        session.ClearLog();
        That(session.Entries.Count == 0 && session.Snapshot.Overlap, "clearing the log leaves the episode intact");
    }

    private static void HostHints(string root)
    {
        int hints = 0, normal = 0, calls = 0, sounds = 0, closed = 0;
        var sample = Quiet;
        using var session = new GuardSession(root, () => sample,
            (_, _, _, _) => { calls++; return true; }, () => sounds++);
        session.Prompt += _ => { if (session.HostCheck) ++hints; else ++normal; };
        session.Dismiss += () => ++closed;
        Finish(session.RefreshAsync());
        That(hints == 0 && !session.HostCheck, "host fallback is off by default");
        That(session.Save(session.Options with { HostReminders = true, Chime = true }), "opt in");
        Finish(session.RefreshAsync());
        Finish(session.RefreshAsync());
        That(hints == 1 && normal == 0 && calls == 0 && sounds == 0 && session.Attention &&
            session.HostCheck && !session.Snapshot.Overlap && session.OverlapDuration == TimeSpan.Zero &&
            session.Entries.Count(e => e.Kind == Event.HostReminder) == 1, "host is a distinct, silent reminder");
        sample = MonitorSnapshot.Unknown;
        Finish(session.RefreshAsync());
        sample = Quiet;
        Finish(session.RefreshAsync());
        That(hints == 1, "a transient scan failure does not repeat the host reminder");
        sample = Both;
        Finish(session.RefreshAsync());
        That(hints == 1 && normal == 1 && sounds == 1 && !session.HostCheck && session.Snapshot.Overlap,
            "standalone detection supersedes an earlier host hint");
        sample = Quiet;
        Finish(session.RefreshAsync());
        That(hints == 1 && closed >= 1, "no second alert when the standalone app leaves a host running");
        sample = Quiet with { HostSeen = false };
        Finish(session.RefreshAsync());
        sample = Quiet;
        Finish(session.RefreshAsync());
        That(hints == 2, "a new host session can prompt again");
        That(session.Save(session.Options with { HostReminders = false }), "disable host hints");
        That(!session.HostCheck && !session.Attention && closed >= 2, "disabling dismisses the hint");
        foreach (var mode in new[] { GuardMode.Observe, GuardMode.AutoQuit })
        {
            That(session.Save(session.Options with { HostReminders = true, Mode = mode,
                Binding = mode == GuardMode.AutoQuit ? Pair : null }), "change mode with saved preference");
            Finish(session.RefreshAsync());
            That(hints == 2 && normal == 1 && !session.HostCheck && calls == 0 && sounds == 1,
                "host alone never authorizes a quit or overrides an alternative mode");
        }
    }

    private static void CancelScan(string root)
    {
        int scans = 0, prompts = 0;
        using var entered = new ManualResetEventSlim();
        using var release = new ManualResetEventSlim();
        using var session = new GuardSession(root, () =>
        {
            Interlocked.Increment(ref scans);
            entered.Set();
            return release.Wait(TimeSpan.FromSeconds(5)) ? Both : MonitorSnapshot.Unknown;
        }, (_, _, _, _) => false, () => { });
        session.Prompt += _ => prompts++;
        var pending = session.RefreshAsync();
        try
        {
            Pump(() => entered.IsSet, "mock scanner");
            That(session.RefreshAsync().IsCompleted && scans == 1, "overlapping polls are coalesced");
            session.Pause(true);
        }
        finally { release.Set(); }
        Finish(pending);
        Finish(session.RefreshAsync());
        That(scans == 1 && prompts == 0 && !session.Snapshot.Available, "paused session drops stale scan");
        session.Pause(false);
        Finish(session.RefreshAsync());
        That(scans == 2 && prompts == 1, "fresh scan after resume");
    }

    private static void CancelVerification(string root)
    {
        using var entered = new ManualResetEventSlim();
        using var release = new ManualResetEventSlim();
        int calls = 0, prompts = 0;
        bool selected = false, allowedAfter = true;
        int ui = Environment.CurrentManagedThreadId;
        using var session = new GuardSession(root, () => Both, (binding, chat, target, authorized) =>
        {
            Interlocked.Increment(ref calls);
            selected = binding == Pair && chat == Chat && target == Sky && authorized() &&
                Environment.CurrentManagedThreadId != ui;
            entered.Set();
            if (release.Wait(TimeSpan.FromSeconds(5))) allowedAfter = authorized();
            return allowedAfter;
        }, () => { });
        session.Prompt += _ => prompts++;
        That(session.Save(session.Options with { Mode = GuardMode.AutoQuit, Binding = Pair }), "enable selected pair");
        var pending = session.RefreshAsync();
        try
        {
            Pump(() => entered.IsSet, "synthetic verification");
            That(selected && session.Status == GuardStatus.Verifying, "only selected pair reaches worker");
            That(session.Save(Preferences.Default with { Mode = GuardMode.Observe }), "opt out during validation");
        }
        finally { release.Set(); }
        Finish(pending);
        Finish(session.RefreshAsync());
        That(!allowedAfter && calls == 1, "old request loses authorization before dispatch");
        That(session.Status == GuardStatus.Observing && prompts == 0 &&
             !session.Entries.Any(e => e.Kind is Event.Requested or Event.Rejected),
             "obsolete result cannot override the newer mode");
        using var loaded = Fixture(root);
        That(loaded.Options.Mode == GuardMode.Observe && loaded.Options.Binding == null, "opt-out survives restart");
        PrivateJournal(session);
    }

    private static void AcceptedRequest(string root)
    {
        int calls = 0, prompts = 0;
        var helper = Sky with { Pid = 303, Name = "SkydiveHelper.exe" };
        var snapshot = Both with { Controllers = new[] { Sky, helper } };
        using var session = new GuardSession(root, () => snapshot, (binding, chat, controller, authorized) =>
        {
            ++calls;
            return binding == Pair && chat == Chat && controller == Sky && authorized();
        }, () => { });
        session.Prompt += _ => prompts++;
        That(session.Save(session.Options with { Mode = GuardMode.AutoQuit, Binding = Pair }), "mock request setup");
        Finish(session.RefreshAsync());
        That(calls == 1 && prompts == 0 && session.Status == GuardStatus.Requested && session.Attention &&
             session.Entries.Count(x => x.Kind == Event.Requested) == 1, "accepted request does not establish exit");
        snapshot = MonitorSnapshot.Unknown;
        Finish(session.RefreshAsync());
        snapshot = Both;
        Finish(session.RefreshAsync());
        That(calls == 1 && prompts == 0 && session.Status == GuardStatus.Requested &&
             session.Entries.Count(x => x.Kind == Event.Requested) == 1,
             "recovering the requested state must not log a second attempt");
        snapshot = Both with { Chats = Array.Empty<AppInstance>() };
        Finish(session.RefreshAsync());
        snapshot = Both;
        Finish(session.RefreshAsync());
        That(calls == 1 && prompts == 0 && session.Status == GuardStatus.Requested &&
             session.Entries.Count(x => x.Kind == Event.Requested) == 1 &&
             session.Entries.Count(x => x.Kind == Event.Overlap) == 2,
             "new chat overlap preserves one outstanding request and its log entry");
        snapshot = Both with { Controllers = new[] { helper } };
        Finish(session.RefreshAsync());
        That(session.Status == GuardStatus.OtherController && session.HasWarning && prompts == 1 && calls == 1,
             "remaining helper is reported and never sent the request");
        snapshot = Quiet;
        Finish(session.RefreshAsync());
        That(session.Status == GuardStatus.Idle && !session.Attention, "observed end clears the warning");
    }

    private static void RequestFallback(string root)
    {
        int calls = 0, prompts = 0;
        var snapshot = Both;
        using var session = new GuardSession(root, () => snapshot, (_, _, _, _) =>
        {
            calls++;
            throw new IOException(PrivateValue);
        }, () => { });
        session.Prompt += _ => prompts++;
        That(session.Save(session.Options with { Mode = GuardMode.AutoQuit, Binding = Pair }), "mock rejection setup");
        Finish(session.RefreshAsync());
        Finish(session.RefreshAsync());
        That(calls == 1 && prompts == 1 && session.HasWarning && session.Status == GuardStatus.Rejected,
             "request error warns once without retry");
        snapshot = MonitorSnapshot.Unknown;
        Finish(session.RefreshAsync());
        snapshot = Both;
        Finish(session.RefreshAsync());
        That(calls == 1 && prompts == 1 && session.Status == GuardStatus.Rejected &&
             session.Entries.Count(x => x.Kind == Event.Rejected) == 1,
             "recovering the rejected state must not log a second failure");
        PrivateJournal(session);
        // A test-owned file in place of the preferences directory makes writes fail
        // deterministically without changing permissions or opening a system dialog.
        Directory.Move(root, root + "-saved");
        File.WriteAllText(root, "fixture");
        That(!session.Save(Preferences.Default) && session.Options.Binding == null &&
             session.Options.Mode == GuardMode.Remind, "failed persistence still disables quit for this session");
        That(session.Entries.Any(e => e.Kind == Event.SaveError), "save error exposed");
    }

    private static void RestoreAndUndo(string root)
    {
        using var session = Fixture(root);
        var original = Preferences.Default with { Rules = new[] { Denied }, Mask = true };
        var imported = Preferences.Default with
        {
            Mode = GuardMode.AutoQuit, Binding = Pair, Chime = true,
            Strict = true, Rules = new[] { Allowed, Denied }
        };
        That(session.Save(original) && session.Restore(imported), "apply reviewed rule changes");
        That(session.CanUndo && session.Options.Strict && session.Options.Rules.SequenceEqual(imported.Rules) &&
             session.Options.Mode == GuardMode.Remind && session.Options.Binding == null &&
             session.Options.Mask && !session.Options.Chime, "restore cannot import quit consent or display choices");
        That(session.Save(session.Options with { Chime = true }) && session.CanUndo, "audio edit retains undo");
        That(session.UndoRestore() && !session.Options.Strict && session.Options.Rules.SequenceEqual(original.Rules) &&
             session.Options.Chime && !session.UndoRestore(), "one undo restores rules and preserves later options");
        That(session.Restore(imported) && session.Save(session.Options with { Strict = false }) &&
             !session.CanUndo && !session.UndoRestore(), "editing policy discards stale undo");
    }

    private static void DocumentBoundary(GuardSession session, string root, string config, byte[] bytes)
    {
        // Exercise remote and redirected cases without contacting a network,
        // depending on a mapped drive or requiring symlink privileges.
        That(LocalDocument.LocalDrive(DriveType.Fixed) && LocalDocument.LocalDrive(DriveType.Removable)
             && !LocalDocument.LocalDrive(DriveType.Network) && !LocalDocument.LocalDrive(DriveType.Unknown),
             "only known local disk types qualify");
        That(LocalDocument.Regular(FileAttributes.Directory, true) &&
             !LocalDocument.Regular(FileAttributes.Directory | FileAttributes.ReparsePoint, true) &&
             !LocalDocument.Regular(FileAttributes.Directory | FileAttributes.Offline, true) &&
             !LocalDocument.Regular(FileAttributes.Normal, true), "parent paths must be ordinary local directories");
        That(!LocalDocument.Regular(FileAttributes.ReparsePoint, false) &&
             !LocalDocument.Regular(FileAttributes.Device, false) && !LocalDocument.Regular(FileAttributes.Offline, false)
             && !LocalDocument.Regular(FileAttributes.Directory, false), "unsafe file attributes rejected");

        using (var file = LocalDocument.Open(config, ".toml", bytes.Length) ?? throw new InvalidDataException())
        {
            That(file.CanRead && !file.CanWrite && LocalDocument.MatchesPath(file.SafeFileHandle, file.Name)
                 && !LocalDocument.MatchesPath(file.SafeFileHandle, file.Name + ".different"),
                 "handle must resolve to the selected path");
            Throws<IOException>(() => File.Open(config, FileMode.Open, FileAccess.Write, FileShare.ReadWrite).Dispose(),
                "verified handle excludes concurrent writes");
        }
        using (var file = File.Open(config, FileMode.Open, FileAccess.Read, FileShare.None))
        {
            That(LocalFiles.Read(file, bytes.Length).SequenceEqual(bytes) && file.CanRead,
                "bounded read uses the supplied handle, never reopens or closes it");
            Throws<InvalidDataException>(() => LocalFiles.Read(file, bytes.Length), "no partial reads from a used handle");
        }
        using (var tooLarge = LocalDocument.Open(config, ".toml", bytes.Length - 1))
            That(tooLarge == null, "oversized input rejected before watching or reading");
        string backup = Path.Combine(root, "backup.xml");
        File.WriteAllBytes(backup, PreferenceCodec.Encode(session.Options, true));
        using (var file = LocalDocument.Open(backup, ".xml", PreferenceCodec.Limit) ?? throw new InvalidDataException())
            That(PreferenceCodec.Decode(LocalFiles.Read(file, PreferenceCodec.Limit), true).Rules.SequenceEqual(session.Options.Rules),
                 "backup import reads a verified XML handle");
        string directory = Directory.CreateDirectory(Path.Combine(root, "folder.toml")).FullName;
        foreach (var invalid in new[] { directory, backup, config + ":stream.toml" })
        {
            Finish(session.ReviewFile(invalid));
            That(session.Phase == ReviewPhase.Failed && session.Review == null, "unsafe document cannot be reviewed");
        }
    }

    private static void ReviewAndInvalidate(string root)
    {
        using var session = Fixture(root);
        That(session.Save(Preferences.Default with { Rules = new[] { Denied } }), "local rule for file tests");
        Finish(session.RefreshAsync());
        var bytes = Encoding.UTF8.GetBytes("private = '" + PrivateValue + "'\n" +
            WindowsPolicy.Generate(session.Options.Rules, false));
        string config = Path.Combine(root, "config.toml");
        string other = Path.Combine(root, "other.toml");
        File.WriteAllBytes(config, bytes);
        File.WriteAllBytes(other, bytes);
        DocumentBoundary(session, root, config, bytes);
        using (var readLock = File.Open(config, FileMode.Open, FileAccess.Read, FileShare.Read))
            Finish(session.ReviewFile(config));
        That(session.Phase == ReviewPhase.Ready && session.Review?.Matches == true && !session.Attention,
             "read-only file handle suffices");
        That(File.ReadAllBytes(config).SequenceEqual(bytes), "review preserves every unrelated byte");
        File.AppendAllText(config, "\n# changed\n");
        Pump(() => session.Phase == ReviewPhase.Invalidated, "file write invalidation");
        That(session.Review == null, "external edit removes stale review");

        Finish(session.ReviewFile(config));
        File.AppendAllText(config, "# previous selection\n");
        // Do not pump the queued old watcher callback until a new review has started.
        Finish(session.ReviewFile(other));
        That(session.Phase == ReviewPhase.Ready && session.Review?.Matches == true,
             "previous watch cannot invalidate new selection");
        File.Move(other, other + ".moved");
        Pump(() => session.Phase == ReviewPhase.Invalidated, "file rename invalidation");
        That(session.Review == null && session.Entries.Count(e => e.Kind == Event.Invalidated) >= 2,
             "renamed file no longer counts");

        Finish(session.ReviewFile(config));
        File.Replace(other + ".moved", config, null);
        Pump(() => session.Phase == ReviewPhase.Invalidated, "atomic replacement");
        That(session.Review == null && File.ReadAllBytes(config).SequenceEqual(bytes),
             "replaced file requires a new review");

        var prior = session.ReviewFile(config);
        That(session.Save(session.Options with { Rules = new[] { Allowed } }), "edit while checking");
        Finish(prior);
        That(session.Review == null && session.Phase == ReviewPhase.None, "late result cannot restore stale rules");
        Finish(session.ReviewFile(config));
        That(session.Review?.Matches == false && session.Attention, "file mismatch remains visible");
        session.Pause(true);
        That(session.Phase == ReviewPhase.Invalidated && session.Review == null, "pause expires file review");
        session.Pause(false);
        Finish(session.ReviewFile(other));
        That(session.Phase == ReviewPhase.Failed && session.Review == null, "missing file is safe");
        File.WriteAllText(other, "broken = [" + PrivateValue);
        Finish(session.ReviewFile(other));
        That(session.Phase == ReviewPhase.Failed && session.Review == null, "invalid TOML is safe");
        PrivateJournal(session);
        string stored = File.ReadAllText(Path.Combine(root, "preferences.xml"));
        That(!stored.Contains(PrivateValue) && !stored.Contains(config) && !stored.Contains(other),
             "preferences never include selected configuration text or paths");
        Finish(session.ReviewFile(config));
        session.Dispose();
        That(session.Phase == ReviewPhase.None && session.Review == null && session.Entries.Count == 0,
             "dispose releases review and journal");
    }

    private static void PrivateJournal(GuardSession session)
    {
        string journal = string.Join("\n", session.Entries.Select(e => e.ToString()));
        That(!journal.Contains(PrivateValue) && !journal.Contains(Pair.Chat.Path) &&
             !journal.Contains(Pair.Controller.Digest) && !journal.Contains(Pair.Controller.Publisher),
             "no file contents, exception details, identities or paths enter the journal");
    }
}
