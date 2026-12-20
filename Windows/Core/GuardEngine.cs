using System;
using System.Collections.Generic;
using System.Linq;

namespace Guard
{
    public enum GuardStatus
    {
        Unavailable, Idle, Observing, Reminder, Unbound, Starting, NoWindow, Ambiguous,
        Verifying, Requested, Rejected, Timeout, Cooldown, OtherController
    }

    public sealed record QuitRequest(PairBinding Binding, AppInstance Chat, AppInstance Controller);
    public sealed record GuardUpdate(GuardStatus Status, bool ShowPrompt, bool OverlapStarted, QuitRequest? Request);

    /// <summary>
    /// Call Step and Complete serially, using a single monotonic time source.
    /// ShowPrompt and Request are one-shot events. Status remains available to the tray.
    /// The platform adapter must recheck identities before requesting an ordinary close.
    /// </summary>
    public sealed class GuardEngine
    {
        private static readonly TimeSpan LaunchGrace = TimeSpan.FromSeconds(2);
        private static readonly TimeSpan ConfirmWithin = TimeSpan.FromSeconds(5);
        private static readonly TimeSpan RelaunchCooldown = TimeSpan.FromSeconds(30);

        private GuardMode mode = GuardMode.Remind;
        private PairBinding? binding;
        private bool overlap;
        private bool warned;
        private GuardStatus status = GuardStatus.Idle;
        private TimeSpan clock;
        private AppInstance? launching;
        private TimeSpan launchSeen;
        private TimeSpan? lastAttempt;
        private QuitRequest? pending;

        // A request or fallback belongs to a controller instance. Closing and
        // reopening the chat ends the alert episode, but cannot rearm that instance.
        private sealed record HoldState(long Started, GuardStatus Reason, TimeSpan Since, bool Missing = false);
        private readonly Dictionary<int, HoldState> held = new();

        private static bool SameFile(AppInstance app, VerifiedFile file) =>
            string.Equals(app.Name, file.FileName, StringComparison.OrdinalIgnoreCase) ||
            string.Equals(app.Name + ".exe", file.FileName, StringComparison.OrdinalIgnoreCase);

        private static bool Usable(AppInstance app) =>
            app.Pid > 0 && app.StartedUtcTicks > 0 && app.StartedUtcTicks <= DateTime.MaxValue.Ticks;

        // Failure to obtain a start time is not evidence that a previous process
        // has exited. This is only for retaining state, never for selecting a target.
        private static bool MayStillBeRunning(MonitorSnapshot snapshot, int pid, long started) =>
            snapshot.Controllers.Any(a => a.Pid == pid && (started <= 0 || a.StartedUtcTicks <= 0 ||
                                                            started == a.StartedUtcTicks));

        private void RetireDeparted(MonitorSnapshot snapshot)
        {
            // A different known launch time establishes PID reuse immediately.
            // Otherwise require two successful scans without this PID, even if
            // WeChat is absent. Never mistake one incomplete list for an exit.
            foreach (var item in held.ToArray())
            {
                var hold = item.Value;
                if (MayStillBeRunning(snapshot, item.Key, hold.Started))
                {
                    if (hold.Missing) held[item.Key] = hold with { Missing = false };
                }
                else if (hold.Missing || snapshot.Controllers.Any(a => a.Pid == item.Key))
                    held.Remove(item.Key);
                else held[item.Key] = hold with { Missing = true };
            }
        }

        private static GuardStatus Presence(MonitorSnapshot scan)
        {
            if (!scan.Available || scan.Chats == null || scan.Controllers == null ||
                scan.Chats.Any(a => a == null) || scan.Controllers.Any(a => a == null))
                return GuardStatus.Unavailable;
            return scan.Chats.Any(a => Names.Matches(a.Name, AppRole.Chat)) &&
                   scan.Controllers.Any(a => Names.Matches(a.Name, AppRole.Controller))
                ? GuardStatus.Observing : GuardStatus.Idle;
        }

        /// <summary>
        /// Shared with the platform adapter for a fresh scan before dispatch.
        /// Only Verifying returns a candidate pair. Names alone never establish trust.
        /// </summary>
        public static GuardStatus Select(MonitorSnapshot snapshot, PairBinding binding,
                                         out AppInstance? chat, out AppInstance? controller)
        {
            chat = controller = null;
            var presence = Presence(snapshot);
            if (presence != GuardStatus.Observing) return presence;
            if (binding == null || !binding.Valid) return GuardStatus.Unbound;

            var chats = snapshot.Chats.Where(a => SameFile(a, binding.Chat)).ToArray();
            var targets = snapshot.Controllers.Where(a => SameFile(a, binding.Controller)).ToArray();
            if (targets.Length == 0) return GuardStatus.OtherController;
            var visibleChats = chats.Where(a => a.HasWindow).ToArray();
            var windows = targets.Where(a => a.HasWindow).ToArray();
            // WeChat can stay in the tray. The controller needs a GUI window
            // for CloseMainWindow. Ignore same-name background children.
            if (visibleChats.Length > 1 || (visibleChats.Length == 0 && chats.Length != 1) ||
                windows.Length > 1) return GuardStatus.Ambiguous;
            var candidate = visibleChats.Length == 1 ? visibleChats[0] : chats[0];
            if (!Usable(candidate)) return GuardStatus.Ambiguous;
            if (windows.Length == 0) return GuardStatus.NoWindow;
            if (!Usable(windows[0]) || windows[0].Pid == candidate.Pid ||
                snapshot.Chats.Count(a => a.Pid == candidate.Pid || a.Pid == windows[0].Pid) != 1 ||
                snapshot.Controllers.Count(a => a.Pid == windows[0].Pid || a.Pid == candidate.Pid) != 1)
                return GuardStatus.Ambiguous;
            chat = candidate;
            controller = windows[0];
            return GuardStatus.Verifying;
        }

        public GuardUpdate Step(MonitorSnapshot snapshot, GuardMode mode, PairBinding? binding, TimeSpan now)
        {
            if (now > clock) clock = now;
            // Unknown or corrupt settings never opt the user into closing anything.
            if (mode != GuardMode.AutoQuit && mode != GuardMode.Observe) mode = GuardMode.Remind;
            if (mode != GuardMode.AutoQuit) binding = null;
            if (this.mode != mode || this.binding != binding)
            {
                ResetEpisode();
                held.Clear();
                this.mode = mode;
                this.binding = binding;
            }

            var presence = Presence(snapshot);
            // A failed scan cannot prove either app exited. Retain the episode
            // so recovery cannot cause duplicate prompts or repeated attempts.
            if (presence == GuardStatus.Unavailable) return Emit(presence);
            if (held.Count != 0) RetireDeparted(snapshot);
            if (presence == GuardStatus.Idle)
            {
                if (overlap) ResetEpisode();
                overlap = false;
                return Emit(presence);
            }
            var started = !overlap;
            overlap = true;
            if (mode == GuardMode.Observe) return Emit(GuardStatus.Observing, started);
            if (mode == GuardMode.Remind) return Emit(GuardStatus.Reminder, started, warn: true);
            if (binding == null || !binding.Valid) return Emit(GuardStatus.Unbound, started, warn: true);

            if (pending != null)
            {
                var previous = pending.Controller;
                if (MayStillBeRunning(snapshot, previous.Pid, previous.StartedUtcTicks))
                    return Emit(GuardStatus.Verifying, started);
                pending = null;
            }

            // A minimized/hidden window can mean "close to tray". Keep the
            // original acceptance time, including across a gap in the overlap.
            var waiting = held.FirstOrDefault(item => !item.Value.Missing &&
                item.Value.Reason == GuardStatus.Requested);
            if (waiting.Value != null)
            {
                if (clock - waiting.Value.Since < ConfirmWithin) return Emit(GuardStatus.Requested, started);
                held[waiting.Key] = waiting.Value with { Reason = GuardStatus.Timeout };
                return Emit(GuardStatus.Timeout, started, warn: true);
            }

            var selection = Select(snapshot, binding, out var chat, out var controller);
            if (selection != GuardStatus.NoWindow) launching = null;
            if (selection != GuardStatus.Verifying)
            {
                if (selection == GuardStatus.NoWindow || selection == GuardStatus.Ambiguous)
                {
                    var candidates = snapshot.Controllers.Where(a => SameFile(a, binding.Controller)).ToArray();
                    if (selection == GuardStatus.NoWindow)
                    {
                        foreach (var app in candidates)
                            if (held.TryGetValue(app.Pid, out var prior))
                                return Emit(prior.Reason, started, warn: true);
                        if (launching == null || !candidates.Contains(launching))
                        {
                            launching = candidates[0];
                            launchSeen = clock;
                        }
                        if (clock - launchSeen < LaunchGrace)
                            return Emit(GuardStatus.Starting, started);
                    }
                    foreach (var app in candidates)
                        if (!held.ContainsKey(app.Pid)) held.Add(app.Pid, new(app.StartedUtcTicks, selection, clock));
                }
                return Emit(selection, started, warn: true);
            }

            if (held.TryGetValue(controller!.Pid, out var failure))
                return Emit(failure.Reason, started, warn: true);
            if (lastAttempt.HasValue && clock - lastAttempt.Value < RelaunchCooldown)
                return Hold(controller, GuardStatus.Cooldown, started);

            lastAttempt = clock;
            // An earlier warning about a different helper must not suppress the
            // outcome of this newly authorized request. Repeated scans of the
            // same held instance still do not request or warn a second time.
            warned = false;
            pending = new QuitRequest(binding, chat!, controller);
            return Emit(GuardStatus.Verifying, started, request: pending);
        }

        /// <summary>Report whether the OS accepted this specific request. Acceptance does not prove exit.</summary>
        public GuardUpdate Complete(QuitRequest request, bool accepted, TimeSpan now)
        {
            if (pending == null || !ReferenceEquals(pending, request))
                return Emit(status);
            if (now > clock) clock = now;
            lastAttempt = clock;
            pending = null;
            return Hold(request.Controller, accepted ? GuardStatus.Requested : GuardStatus.Rejected);
        }

        private GuardUpdate Hold(AppInstance app, GuardStatus reason, bool started = false)
        {
            held[app.Pid] = new(app.StartedUtcTicks, reason, clock);
            return Emit(reason, started, warn: reason != GuardStatus.Requested);
        }

        private GuardUpdate Emit(GuardStatus next, bool started = false, bool warn = false, QuitRequest? request = null)
        {
            status = next;
            bool show = warn && !warned;
            warned |= warn;
            return new GuardUpdate(next, show, started, request);
        }

        private void ResetEpisode()
        {
            warned = false;
            launching = null;
            pending = null;
            // Keep lastAttempt across launches and settings changes to prevent loops.
        }
    }
}
