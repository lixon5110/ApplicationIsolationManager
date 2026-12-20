using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Media;
using System.Security;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;
using static Guard.Theme;

namespace Guard;

internal enum Event
{
    Started, ScanError, Overlap, Ended, Reminder, Requested, Rejected, Timeout, CheckManually, Mode,
    BindingFailed, BadSettings, SaveError, Rules, Review, Invalidated, Startup, Backup, Restored, Undone,
    FileError, ClipboardError, Muted, Unmuted, Paused, HostReminder
}

internal sealed record Entry(DateTimeOffset At, Event Kind);
internal enum ReviewPhase { None, Checking, Ready, Invalidated, Failed }
internal enum Change { Observation, Options, Policy, File, Journal, Duration, Audio }

/// <summary>All mutable view state belongs to the WPF dispatcher. OS reads and signature checks run off it.</summary>
internal sealed class GuardSession : IDisposable
{
    private readonly GuardEngine engine = new();
    private readonly Stopwatch watch = Stopwatch.StartNew();
    private readonly string directory;
    private readonly Dispatcher dispatcher = Dispatcher.CurrentDispatcher;
    private readonly DispatcherTimer timer;
    private readonly List<Entry> events = new();
    private readonly Func<MonitorSnapshot> scan;
    private readonly Func<PairBinding, AppInstance, AppInstance, Func<bool>, bool> request;
    private readonly Action chime;
    private bool busy;
    private bool rescan;
    private bool resumeWarning;
    private bool hostEpisode;
    private bool firstScan = true;
    private volatile bool stopped;
    private volatile bool suspended;
    private int revision;
    private int fileRevision;
    private FileSystemWatcher? fileWatch;
    private TimeSpan reviewed;
    private DateTimeOffset reviewedWall;
    private TimeSpan? overlapStart;
    private TimeSpan? muteUntil;
    private (AppRule[] Rules, bool Strict)? undo;

    public event Action<Change>? Changed;
    public event Action<bool>? Prompt;
    public event Action? Dismiss;
    public Preferences Options { get; private set; } = Preferences.Default;
    public MonitorSnapshot Snapshot { get; private set; } = MonitorSnapshot.Unknown;
    public GuardStatus Status { get; private set; } = GuardStatus.Unavailable;
    public bool FirstRun { get; }
    public bool Damaged { get; private set; }
    public bool MaskSessionOnly { get; private set; }
    public bool IsMuted => muteUntil.HasValue && watch.Elapsed < muteUntil;
    public TimeSpan OverlapDuration => overlapStart.HasValue ? watch.Elapsed - overlapStart.Value : TimeSpan.Zero;
    public bool CanUndo => undo.HasValue;
    public IReadOnlyList<Entry> Entries => events;
    public ReviewPhase Phase { get; private set; }
    public PolicyReview? Review { get; private set; }
    public bool HasWarning => NeedsAttention(Status);
    private static bool NeedsAttention(GuardStatus status) => status is GuardStatus.Unavailable or GuardStatus.Unbound or GuardStatus.NoWindow
        or GuardStatus.Ambiguous or GuardStatus.Rejected or GuardStatus.Timeout or GuardStatus.Cooldown
        or GuardStatus.OtherController;
    private bool HostPair => Snapshot.Available && Options.HostReminders && Options.Mode == GuardMode.Remind &&
                             Snapshot.HostSeen && Snapshot.Chats.Length != 0;
    public bool HostCheck => HostPair && !Snapshot.Overlap;
    public bool Attention => Snapshot.Overlap || HostCheck || HasWarning || Damaged ||
        Phase == ReviewPhase.Failed || (Review != null && !Review.Matches);

    public GuardSession(string directory, Func<MonitorSnapshot>? scan = null,
        Func<PairBinding, AppInstance, AppInstance, Func<bool>, bool>? request = null, Action? chime = null)
    {
        this.directory = directory;
        this.scan = scan ?? WindowsApps.Scan;
        this.request = request ?? WindowsApps.RequestClose;
        this.chime = chime ?? (() => SystemSounds.Exclamation.Play());
        timer = new DispatcherTimer(DispatcherPriority.Background, dispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(1200)
        };
        timer.Tick += (_, _) => Refresh();
        string path = Path.Combine(directory, "preferences.xml");
        try
        {
            if (File.Exists(path)) Options = PreferenceCodec.Decode(LocalFiles.Read(path));
            else FirstRun = true;
        }
        catch (Exception e) when (DataError(e))
        {
            Damaged = true;
            Add(Event.BadSettings);
        }
        Theme.Language(Options.Language);
        Add(Event.Started);
    }

    public static bool DataError(Exception e) => e is IOException or InvalidDataException or UnauthorizedAccessException
        or SecurityException or System.Xml.XmlException or ArgumentException or NotSupportedException
        or System.Runtime.InteropServices.COMException or System.ComponentModel.Win32Exception;

    public void Begin()
    {
        if (stopped) return;
        timer.Start();
        Refresh();
    }

    public void Add(Event kind)
    {
        events.Insert(0, new Entry(DateTimeOffset.Now, kind));
        if (events.Count > 100) events.RemoveAt(events.Count - 1);
        Changed?.Invoke(Change.Journal);
    }

    public void ClearLog()
    {
        events.Clear();
        Changed?.Invoke(Change.Journal);
    }

    private void Refresh()
    {
        if (stopped || suspended) return;
        if (busy) return;
        _ = RefreshAsync();
    }

    public async Task RefreshAsync()
    {
        if (stopped || suspended || busy) return;
        busy = true;
        try
        {
            if (muteUntil.HasValue && !IsMuted) Mute(false);
            if (Phase == ReviewPhase.Ready && (watch.Elapsed - reviewed >= TimeSpan.FromMinutes(10)
                || DateTimeOffset.Now < reviewedWall || DateTimeOffset.Now - reviewedWall >= TimeSpan.FromMinutes(10)))
                ExpireReview();
            int token = Volatile.Read(ref revision);
            MonitorSnapshot next;
            try { next = await Task.Run(scan); }
            catch (Exception e) when (e is not OutOfMemoryException) { next = MonitorSnapshot.Unknown; }
            bool Authorized() => !stopped && !suspended && Volatile.Read(ref revision) == token;
            if (!Authorized()) return;
            var update = engine.Step(next, Options.Mode, Options.Binding, watch.Elapsed);
            bool different = Snapshot.Available != next.Available || Snapshot.HostSeen != next.HostSeen ||
                !Snapshot.Chats.SequenceEqual(next.Chats) || !Snapshot.Controllers.SequenceEqual(next.Controllers);
            Snapshot = next;
            if (firstScan && !next.Available) Add(Event.ScanError);
            firstScan = false;
            if (update.OverlapStarted)
            {
                overlapStart = watch.Elapsed;
                Add(Event.Overlap);
                if (Options.Chime && !IsMuted) chime();
            }
            if (next.Available && !next.Overlap && overlapStart.HasValue)
            {
                overlapStart = null;
                Add(Event.Ended);
                Dismiss?.Invoke();
            }
            if (next.Available)
            {
                // Hosts are an optional, separate hint. They cannot invent a
                // controller, trigger a quit or start the real overlap timer.
                if (!next.Overlap && !HostCheck && (hostEpisode || Status == GuardStatus.Unavailable))
                    Dismiss?.Invoke();
                if (HostCheck && (!hostEpisode || resumeWarning)) update = update with { ShowPrompt = true };
                hostEpisode = HostPair;
            }
            if (next.Available && resumeWarning)
            {
                resumeWarning = false;
                if (next.Overlap && (update.Status == GuardStatus.Reminder ||
                    (Options.Mode == GuardMode.AutoQuit && NeedsAttention(update.Status))))
                    update = update with { ShowPrompt = true };
            }
            if (update.Request != null) Dismiss?.Invoke();
            Apply(update, different);
            if (update.Request is QuitRequest action)
            {
                bool accepted;
                try
                {
                    accepted = await Task.Run(() => Authorized() &&
                        request(action.Binding, action.Chat, action.Controller, Authorized));
                }
                catch (Exception e) when (e is not OutOfMemoryException) { accepted = false; }
                var result = engine.Complete(action, accepted, watch.Elapsed);
                if (!Authorized())
                {
                    resumeWarning = !stopped && result.ShowPrompt && Options.Mode == GuardMode.AutoQuit &&
                        Options.Binding == action.Binding;
                    return;
                }
                Apply(result, true, completedRequest: true);
            }
            if (next.Overlap) Changed?.Invoke(Change.Duration);
        }
        finally
        {
            busy = false;
            if (rescan)
            {
                rescan = false;
                if (timer.IsEnabled) Refresh();
            }
        }
    }

    private void Apply(GuardUpdate update, bool changed, bool completedRequest = false)
    {
        var before = Status;
        Status = update.Status;
        if (Status != before || changed)
        {
            if (Status != before)
            {
                switch (Status)
                {
                    case GuardStatus.Unavailable: Add(Event.ScanError); break;
                    // Recovery after a failed scan can redisplay the previous
                    // result without making another request.
                    case GuardStatus.Requested: if (completedRequest) Add(Event.Requested); break;
                    case GuardStatus.Rejected: if (completedRequest) Add(Event.Rejected); break;
                    case GuardStatus.Timeout: Add(Event.Timeout); break;
                    default: if (HasWarning) Add(Event.CheckManually); break;
                }
            }
            Changed?.Invoke(Change.Observation);
        }
        if (update.ShowPrompt)
        {
            Add(HostCheck ? Event.HostReminder : Event.Reminder);
            Prompt?.Invoke(false);
        }
    }

    public void Preview() => Prompt?.Invoke(true);

    public void Pause(bool pause, bool reminderVisible = false)
    {
        if (stopped || suspended == pause) return;
        suspended = pause;
        Interlocked.Increment(ref revision);
        if (pause)
        {
            // Only restore a real reminder that the user had not yet dismissed,
            // and only once a new scan has confirmed an applicable overlap.
            resumeWarning |= reminderVisible;
            ExpireReview();
            Add(Event.Paused);
            Dismiss?.Invoke();
        }
        else if (busy) rescan = true;
        else if (timer.IsEnabled) Refresh();
    }

    public void Mute(bool mute)
    {
        muteUntil = mute && Options.Chime ? watch.Elapsed + TimeSpan.FromMinutes(15) : null;
        Add(IsMuted ? Event.Muted : Event.Unmuted);
        Changed?.Invoke(Change.Audio);
    }

    public bool Save(Preferences next, bool reset = false)
    {
        if (stopped || !next.Valid) return false;
        if (Damaged && !reset)
        {
            ProtectNamesOnFailure(next);
            return false;
        }
        bool behavior = next.Mode != Options.Mode || next.Binding != Options.Binding;
        bool changeHosts = Options.HostReminders != next.HostReminders;
        // Invalidate ongoing signature verification before saving a user's opt-out.
        if (behavior) Interlocked.Increment(ref revision);
        try { LocalFiles.SaveSettings(directory, next); }
        catch (Exception e) when (DataError(e))
        {
            Add(Event.SaveError);
            ProtectNamesOnFailure(next);
            if (behavior && next.Mode != GuardMode.AutoQuit)
            {
                // Opting out must still work for the rest of this session.
                Options = Options with { Mode = next.Mode, Binding = null };
                Dismiss?.Invoke();
                Changed?.Invoke(Change.Options);
            }
            return false;
        }
        bool rules = next.Strict != Options.Strict || !next.Rules.SequenceEqual(Options.Rules);
        Options = next;
        MaskSessionOnly = false;
        Theme.Language(next.Language);
        Damaged = false;
        if (changeHosts || behavior)
        {
            if (hostEpisode && !Snapshot.Overlap) Dismiss?.Invoke();
            hostEpisode = false;
        }
        if (!next.Chime) muteUntil = null;
        if (behavior)
        {
            resumeWarning = false;
            Add(Event.Mode);
            Dismiss?.Invoke();
            Status = GuardStatus.Unavailable;
        }
        if (rules)
        {
            undo = null;
            ClearReview(ReviewPhase.None);
            Add(Event.Rules);
        }
        Changed?.Invoke(rules ? Change.Policy : Change.Options);
        if (behavior || changeHosts && Options.Mode == GuardMode.Remind)
        {
            if (busy) rescan = true;
            else if (timer.IsEnabled) Refresh();
        }
        return true;
    }

    private void ProtectNamesOnFailure(Preferences next)
    {
        if (Options.Mask || !next.Mask) return;
        Options = Options with { Mask = true };
        MaskSessionOnly = true;
        Changed?.Invoke(Change.Options);
    }

    public bool Restore(Preferences backup)
    {
        var previous = (Options.Rules, Options.Strict);
        if (!Save(Options with { Rules = backup.Rules, Strict = backup.Strict })) return false;
        undo = previous;
        Add(Event.Restored);
        Changed?.Invoke(Change.Policy);
        return true;
    }

    public bool UndoRestore()
    {
        if (undo is not { } old || !Save(Options with { Rules = old.Rules, Strict = old.Strict })) return false;
        undo = null;
        Add(Event.Undone);
        Changed?.Invoke(Change.Policy);
        return true;
    }

    public void ExpireReview()
    {
        if (Phase != ReviewPhase.Ready && Phase != ReviewPhase.Checking) return;
        ClearReview(ReviewPhase.Invalidated);
        Add(Event.Invalidated);
        Changed?.Invoke(Change.File);
    }

    private void ClearReview(ReviewPhase phase)
    {
        fileRevision++;
        var old = fileWatch;
        fileWatch = null;
        old?.Dispose();
        Phase = phase;
        Review = null;
    }

    public async Task ReviewFile(string path)
    {
        if (stopped || suspended || Options.Rules.Length == 0) return;
        ClearReview(ReviewPhase.Checking);
        int version = fileRevision;
        var policy = Options;
        Changed?.Invoke(Change.File);
        if (version != fileRevision || stopped) return;
        try
        {
            // Verify the chosen local file before touching its directory with a
            // watcher. Keep writes/deletes excluded from open through the read.
            using var input = await Task.Run(() => LocalDocument.Open(path, ".toml", WindowsPolicy.MaxBytes));
            if (version != fileRevision || stopped) return;
            if (input == null) throw new InvalidDataException();
            void Invalidate() => dispatcher.BeginInvoke(new Action(() =>
            {
                if (!stopped && version == fileRevision) ExpireReview();
            }));
            var observer = new FileSystemWatcher(Path.GetDirectoryName(input.Name)!, Path.GetFileName(input.Name))
            {
                NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.Size | NotifyFilters.FileName |
                               NotifyFilters.Attributes | NotifyFilters.Security
            };
            fileWatch = observer;
            observer.Error += (_, _) => Invalidate();
            observer.Changed += (_, _) => Invalidate();
            observer.Deleted += (_, _) => Invalidate();
            observer.Created += (_, _) => Invalidate();
            observer.Renamed += (_, _) => Invalidate();
            observer.EnableRaisingEvents = true;
            var result = await Task.Run(() =>
            {
                var bytes = LocalFiles.Read(input, WindowsPolicy.MaxBytes);
                try { return WindowsPolicy.Review(policy.Rules, policy.Strict, bytes); }
                finally { Array.Clear(bytes, 0, bytes.Length); }
            });
            if (version != fileRevision || stopped) return;
            if (result.Status is not (ReviewStatus.Match or ReviewStatus.Differences))
                throw new InvalidDataException();
            Review = result;
            reviewed = watch.Elapsed;
            reviewedWall = DateTimeOffset.Now;
            Phase = ReviewPhase.Ready;
            Add(Event.Review);
        }
        catch (Exception e) when (DataError(e) || e is InvalidOperationException)
        {
            if (version != fileRevision || stopped) return;
            ClearReview(ReviewPhase.Failed);
            Add(Event.FileError);
        }
        Changed?.Invoke(Change.File);
    }

    public void Dispose()
    {
        if (stopped) return;
        stopped = true;
        Interlocked.Increment(ref revision);
        timer.Stop();
        ClearReview(ReviewPhase.None);
        events.Clear();
    }
}
