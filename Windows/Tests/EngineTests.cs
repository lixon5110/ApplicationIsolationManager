using System;
using static Guard.Tests.Check;
using static Guard.GuardMode;
using static Guard.GuardStatus;

namespace Guard.Tests;

internal static class EngineTests
{
    private static readonly AppInstance Chat = new(100, 800, "WeChat.exe", true);
    private static readonly AppInstance Sky = new(200, 900, "Skydive.exe", true);
    private static readonly AppInstance Helper = new(300, 1000, "SkydiveHelper.exe", true);
    private static readonly AppInstance[] Empty = Array.Empty<AppInstance>();
    private static readonly PairBinding Pair = new(
        new VerifiedFile(@"C:\Apps\WeChat.exe", "CN=Fixture", "Test chat", "WeChat.exe", new string('A', 64)),
        new VerifiedFile(@"C:\Apps\Skydive.exe", "CN=Fixture", "Test app", "Skydive.exe", new string('B', 64)));
    private static readonly MonitorSnapshot Both = Scan(Chat, Sky);
    private static MonitorSnapshot Scan(AppInstance? chat, params AppInstance[] apps) =>
        new(true, chat == null ? Empty : new[] { chat }, apps, false);
    private static TimeSpan At(double seconds) => TimeSpan.FromSeconds(seconds);

    public static void Run()
    {
        ReminderEdges();
        ObserveAndSettings();
        SelectSoleBoundPair();
        VerifyAndConfirm();
        ControllerHistory();
        RejectionAndRelaunch();
        StartupWindows();
        FailClosed();
        StaleResponses();
        HelperAndHost();
    }

    private static void ReminderEdges()
    {
        foreach (var first in new[] { Scan(Chat), Scan(null, Sky), Scan(null) })
        {
            var e = new GuardEngine();
            That(e.Step(first, Remind, null, At(0)) == new GuardUpdate(Idle, false, false, null),
                "a single app is idle");
            That(e.Step(Both, Remind, null, At(1)) == new GuardUpdate(Reminder, true, true, null),
                "overlap prompts in either order");
            That(e.Step(Both with { HostSeen = true }, Remind, Pair, At(2)) ==
                new GuardUpdate(Reminder, false, false, null), "host or stale binding never retriggers");
            That(e.Step(MonitorSnapshot.Unknown, Remind, null, At(4)).Status == Unavailable, "scan error visible");
            That(!e.Step(Both, Remind, null, At(5)).ShowPrompt, "scan failure does not count as exit");
            That(!e.Step(first, Remind, null, At(6)).OverlapStarted, "end of episode");
            That(e.Step(Both, Remind, null, At(7)).ShowPrompt, "second episode rearms reminder");
        }
        var helper = Scan(Chat with { Name = "WEIXIN" }, Helper with { Name = "sKyDive Helper.EXE" });
        That(new GuardEngine().Step(helper, Remind, null, At(0)).ShowPrompt, "supported name variants");
        That(new GuardEngine().Step(Both, (GuardMode)99, Pair, At(0)) ==
             new GuardUpdate(Reminder, true, true, null), "corrupt mode cannot opt in");
    }

    private static void ObserveAndSettings()
    {
        var e = new GuardEngine();
        That(e.Step(Both, Observe, Pair, At(0)) == new GuardUpdate(Observing, false, true, null),
             "sound edge independent of prompt");
        That(e.Step(Both, Remind, null, At(1)) == new GuardUpdate(Reminder, true, false, null),
             "mode change triggers one reminder without replaying the overlap");
        That(e.Step(Both, AutoQuit, null, At(2)) == new GuardUpdate(Unbound, true, false, null),
             "absent selection cannot quit");
        That(!e.Step(Both, AutoQuit, null, At(3)).ShowPrompt, "unbound warning persists silently");
        var action = e.Step(Both, AutoQuit, Pair, At(4));
        That(action.Request != null && !action.OverlapStarted, "opt-in during overlap reevaluates");
        That(e.Step(Both, Observe, null, At(5)).Status == Observing, "revert to observing");
        That(e.Complete(action.Request!, false, At(5)).Status == Observing, "ignore disabled callback");
        That(e.Step(Both, AutoQuit, Pair, At(6)).Status == Cooldown, "toggling cannot bypass rate limit");
    }

    private static void SelectSoleBoundPair()
    {
        var tray = Chat with { HasWindow = false };
        var child = Sky with { Pid = 210, HasWindow = false };
        var mixed = Scan(Chat, child, Helper, Sky) with { Chats = new[] { tray with { Pid = 110 }, Chat } };
        That(GuardEngine.Select(mixed, Pair, out var chat, out var controller) == Verifying &&
             chat == Chat && controller == Sky, "choose one GUI app in each group, never an unbound helper");
        That(GuardEngine.Select(Scan(tray, Sky), Pair, out chat, out controller) == Verifying &&
             chat == tray && controller == Sky, "a sole tray chat is eligible");
        That(GuardEngine.Select(Scan(Chat with { Name = "WeChat" }, Sky with { Name = "SKYDIVE.EXE" }),
             Pair, out _, out _) == Verifying, "case-insensitive name comparison");
        foreach (var scan in new[]
        {
            Scan(Chat, Sky, Sky with { Pid = 211 }),
            Both with { Chats = new[] { Chat, Chat with { Pid = 111 } } },
            Both with { Chats = new[] { tray, tray with { Pid = 123 } } },
            Scan(Chat with { Name = "Weixin.exe" }, Sky), Scan(Chat with { StartedUtcTicks = 0 }, Sky),
            Scan(Chat, Sky with { Pid = -1 }), Scan(Chat, Sky with { Pid = 0 }),
            Scan(Chat, Sky with { StartedUtcTicks = 0 }), Scan(Chat, Sky with { StartedUtcTicks = long.MaxValue }),
            Scan(Chat, Sky with { Pid = Chat.Pid }), Scan(Chat, Sky, child with { Pid = Sky.Pid }),
            Scan(Chat, Sky, Helper with { Pid = Chat.Pid })
        })
        {
            That(GuardEngine.Select(scan, Pair, out chat, out controller) == Ambiguous &&
                 chat == null && controller == null, "unsafe identity produces no pair");
        }
        var e = new GuardEngine();
        That(e.Step(Scan(Chat, Sky, Sky with { Pid = 211 }), AutoQuit, Pair, At(0)).ShowPrompt,
             "multiple GUIs prompt");
        That(e.Step(Both, AutoQuit, Pair, At(90)) == new GuardUpdate(Ambiguous, false, false, null),
             "no delayed close after warning");
    }

    private static void VerifyAndConfirm()
    {
        var e = new GuardEngine();
        var update = e.Step(Both, AutoQuit, Pair, At(0));
        That(update == new GuardUpdate(Verifying, false, true, new QuitRequest(Pair, Chat, Sky)),
             "request precise instances");
        That(e.Step(Both, AutoQuit, Pair with { }, At(0.1)) == new GuardUpdate(Verifying, false, false, null),
             "no duplicate while verifying");
        That(e.Complete(update.Request!, true, At(1)) == new GuardUpdate(Requested, false, false, null),
             "dispatch is not a claim of success");
        That(e.Complete(update.Request!, false, At(2)).Status == Requested, "ignore duplicate callback");
        var hidden = Scan(Chat, Sky with { HasWindow = false });
        That(e.Step(hidden, AutoQuit, Pair, At(5.999)).Status == Requested, "a hidden window is not an exit");
        That(e.Step(hidden, AutoQuit, Pair, At(6)) == new GuardUpdate(Timeout, true, false, null),
             "time limit measured from acceptance");
        That(e.Step(Both, AutoQuit, Pair, At(70)) == new GuardUpdate(Timeout, false, false, null),
             "timeout held even after showing window");
        That(e.Step(Scan(Chat), AutoQuit, Pair, At(71)).Status == Idle, "observed exit clears warning");
        var restarted = Scan(Chat, Sky with { StartedUtcTicks = 901 });
        That(e.Step(restarted, AutoQuit, Pair, At(72)).Request != null, "new controller launch reevaluates");

        e = new GuardEngine();
        var action = e.Step(Both, AutoQuit, Pair, At(0)).Request!;
        e.Complete(action, true, At(0));
        var uncertain = Scan(Chat, Sky with { StartedUtcTicks = 0, HasWindow = false });
        That(e.Step(uncertain, AutoQuit, Pair, At(1)).Status == Requested,
             "missing launch time does not establish exit");
        That(e.Step(Both, AutoQuit, Pair, At(40)) == new GuardUpdate(Timeout, true, false, null),
             "recovery cannot dispatch a second request");
    }

    private static void ControllerHistory()
    {
        var reopened = Chat with { Pid = 110, StartedUtcTicks = 1100 };
        var sameController = Scan(reopened, Sky);
        foreach (bool accepted in new[] { false, true })
        {
            var e = new GuardEngine();
            var action = e.Step(Both, AutoQuit, Pair, At(0)).Request!;
            e.Complete(action, accepted, At(1));
            var reason = accepted ? Timeout : Rejected;
            That(e.Step(Scan(null, Sky), AutoQuit, Pair, At(2)).Status == Idle,
                 "chat exit clears overlap without clearing controller history");
            That(e.Step(Scan(null, Sky with { StartedUtcTicks = 0 }), AutoQuit, Pair, At(40)).Status == Idle,
                 "missing start time while chat is closed is not a new instance");
            That(e.Step(sameController, AutoQuit, Pair, At(45)) == new GuardUpdate(reason, true, true, null),
                 "reopening chat after cooldown warns without a second quit");
            That(e.Step(sameController, AutoQuit, Pair, At(46)) == new GuardUpdate(reason, false, false, null),
                 "persistent controller warns once in the new overlap");
            e.Step(Scan(reopened), AutoQuit, Pair, At(47));
            e.Step(MonitorSnapshot.Unknown, AutoQuit, Pair, At(48));
            That(e.Step(sameController, AutoQuit, Pair, At(49)) == new GuardUpdate(reason, true, true, null),
                 "one missed controller scan and a failed scan cannot rearm a previous instance");
            var replacement = Sky with { StartedUtcTicks = 1200 };
            That(e.Step(Scan(reopened, replacement), AutoQuit, Pair, At(50)).Request?.Controller == replacement,
                 "a confirmed new launch with the same PID is eligible after cooldown");
        }

        var waiting = new GuardEngine();
        var request = waiting.Step(Both, AutoQuit, Pair, At(0)).Request!;
        waiting.Complete(request, true, At(1));
        waiting.Step(Scan(Chat), AutoQuit, Pair, At(2));
        That(waiting.Step(Both, AutoQuit, Pair, At(3)) == new GuardUpdate(Requested, false, true, null),
             "one missed controller scan preserves the original confirmation window");
        That(waiting.Step(Both, AutoQuit, Pair, At(6)) == new GuardUpdate(Timeout, true, false, null),
             "a missed scan cannot restart the confirmation clock");
        waiting.Step(Scan(null, Sky), AutoQuit, Pair, At(7));
        That(waiting.Step(sameController, AutoQuit, Pair, At(60)) == new GuardUpdate(Timeout, true, true, null),
             "timed out request stays held if only chat restarts");

        var hidden = Sky with { HasWindow = false };
        var noWindow = new GuardEngine();
        noWindow.Step(Scan(Chat, hidden), AutoQuit, Pair, At(0));
        noWindow.Step(Scan(Chat, hidden), AutoQuit, Pair, At(2));
        noWindow.Step(Scan(null, hidden), AutoQuit, Pair, At(3));
        That(noWindow.Step(sameController, AutoQuit, Pair, At(40)) == new GuardUpdate(NoWindow, true, true, null),
             "a late window cannot turn a prior fallback into a quit after a chat restart");
    }

    private static void RejectionAndRelaunch()
    {
        var e = new GuardEngine();
        var request = e.Step(Both, AutoQuit, Pair, At(5)).Request!;
        That(e.Complete(request, false, At(5)) == new GuardUpdate(Rejected, true, false, null),
             "failed dispatch prompts once");
        That(!e.Step(MonitorSnapshot.Unknown, AutoQuit, Pair, At(100)).ShowPrompt, "failed scan quiet");
        That(e.Step(Both, AutoQuit, Pair, At(101)) == new GuardUpdate(Rejected, false, false, null),
             "rejection retained after scan error");
        e = new GuardEngine();
        request = e.Step(Both, AutoQuit, Pair, At(5)).Request!;
        e.Complete(request, true, At(5));
        e.Step(Scan(Chat), AutoQuit, Pair, At(6));
        var again = Scan(Chat, Sky with { StartedUtcTicks = 901 });
        That(e.Step(again, AutoQuit, Pair, At(34.999)) == new GuardUpdate(Cooldown, true, true, null),
             "rapid restart with reused PID is not the same process");
        That(e.Step(again, AutoQuit, Pair, At(35)) == new GuardUpdate(Cooldown, false, false, null),
             "no delayed close at cooldown boundary");
        var replacement = e.Step(Scan(Chat, Sky with { StartedUtcTicks = 902 }), AutoQuit, Pair, At(35));
        That(replacement.Request?.Controller.StartedUtcTicks == 902, "new process after exactly 30 seconds");
        e.Complete(replacement.Request!, false, At(36));
        That(e.Step(Scan(Chat, Sky with { Pid = 201 }), AutoQuit, Pair, At(1)).Status == Cooldown,
             "clock rollback cannot reset cooldown");
    }

    private static void StartupWindows()
    {
        var launching = Scan(Chat, Sky with { HasWindow = false });
        var e = new GuardEngine();
        That(e.Step(launching, AutoQuit, Pair, At(0)) == new GuardUpdate(Starting, false, true, null),
             "give a newly launched controller time to create its window");
        That(e.Step(launching, AutoQuit, Pair, At(1.999)).Status == Starting, "launch grace");
        That(e.Step(Both, AutoQuit, Pair, At(2)).Request != null, "new visible window becomes eligible");
        e = new GuardEngine();
        e.Step(launching, AutoQuit, Pair, At(0));
        That(e.Step(launching, AutoQuit, Pair, At(2)) == new GuardUpdate(NoWindow, true, false, null),
             "controller without window falls back to reminder");
        That(e.Step(Both, AutoQuit, Pair, At(3)) == new GuardUpdate(NoWindow, false, false, null),
             "do not reverse the fallback when window appears late");
        That(e.Step(Scan(Chat, Sky with { Pid = 215 }), AutoQuit, Pair, At(4)).Request != null,
             "different controller process can be evaluated");

        e = new GuardEngine();
        e.Step(launching, AutoQuit, Pair, At(0));
        var replacement = Sky with { Pid = 216 };
        That(e.Step(Scan(Chat, replacement with { HasWindow = false }), AutoQuit, Pair, At(2)).Status == Starting,
             "the grace period belongs to the launching process");
        That(e.Step(Scan(Chat, replacement), AutoQuit, Pair, At(3)).Request?.Controller == replacement,
             "only the new window is considered");
    }

    private static void FailClosed()
    {
        foreach (var invalid in new[]
        {
            MonitorSnapshot.Unknown, Both with { Available = false }, Both with { Chats = null! },
            Both with { Controllers = new AppInstance[] { null! } }
        })
            That(new GuardEngine().Step(invalid, AutoQuit, Pair, At(0)) ==
                 new GuardUpdate(Unavailable, false, false, null), "malformed or unavailable scan");
        foreach (var invalid in new[]
        {
            Pair with { Controller = Pair.Chat }, Pair with { Chat = Pair.Controller },
            Pair with { Chat = Pair.Chat with { Digest = "invalid" } },
            Pair with { Controller = Pair.Controller with { OriginalName = "Codex.exe" } },
            Pair with { Controller = Pair.Controller with { Path = @"C:\Apps\ChatGPT.exe" } },
            Pair with { Controller = null! }
        })
            That(new GuardEngine().Step(Both, AutoQuit, invalid, At(0)) ==
                 new GuardUpdate(Unbound, true, true, null), "invalid binding cannot close an app");
    }

    private static void StaleResponses()
    {
        var e = new GuardEngine();
        var old = e.Step(Both, AutoQuit, Pair, At(0)).Request!;
        e.Step(Scan(Chat), AutoQuit, Pair, At(1));
        var current = e.Step(Both, AutoQuit, Pair, At(35)).Request!;
        That(old == current && !ReferenceEquals(old, current), "distinct attempts can have identical data");
        That(e.Complete(old, false, At(36)) == new GuardUpdate(Verifying, false, false, null),
             "an obsolete callback cannot reject a later attempt");
        That(e.Complete(current, true, At(37)).Status == Requested, "latest callback accepted");
        That(e.Step(MonitorSnapshot.Unknown, AutoQuit, Pair, At(40)).Status == Unavailable, "scan interrupted");
        That(e.Step(Both, AutoQuit, Pair, At(44)).Status == Timeout, "resume checks pending timeout");
        var changed = Pair with { Controller = Pair.Controller with { Digest = new string('C', 64) } };
        var replacement = e.Step(Both, AutoQuit, changed, At(70));
        That(replacement.Request?.Binding == changed, "explicitly changed binding re-evaluates selection");
        e.Step(Both, Remind, null, At(71));
        That(e.Complete(replacement.Request!, true, At(72)) ==
             new GuardUpdate(Reminder, false, false, null), "old completion cannot override new mode");
    }

    private static void HelperAndHost()
    {
        foreach (var host in new[] { "ChatGPT.exe", "Codex", "SkydiveNotes", "SkydiveWeChatGuard.exe" })
        {
            var scan = Scan(Chat, Sky with { Name = host }) with { HostSeen = true };
            That(new GuardEngine().Step(scan, AutoQuit, Pair, At(0)) == new GuardUpdate(Idle, false, false, null),
                 "a host cannot trigger an action");
        }
        var e = new GuardEngine();
        var both = Scan(Chat, Helper, Sky);
        var request = e.Step(both, AutoQuit, Pair, At(0)).Request!;
        That(request.Controller == Sky, "never redirect request to an unbound helper");
        e.Complete(request, true, At(1));
        That(e.Step(Scan(Chat, Helper), AutoQuit, Pair, At(2)) ==
             new GuardUpdate(OtherController, true, false, null), "unbound helper remains after quit");
        That(!e.Step(Scan(Chat, Helper), AutoQuit, Pair, At(10)).ShowPrompt, "helper warning deduplicated");
        var helperBinding = Pair with { Controller = Pair.Controller with
            { Path = @"C:\Apps\SkydiveHelper.exe", OriginalName = Helper.Name } };
        That(e.Step(both, AutoQuit, helperBinding, At(32)).Request?.Controller == Helper,
             "helper is eligible only after its own explicit selection");
        foreach (bool accepted in new[] { false, true })
        {
            var early = new GuardEngine();
            That(early.Step(Scan(Chat, Helper), AutoQuit, Pair, At(0)) ==
                new GuardUpdate(OtherController, true, true, null), "helper arrives before main app");
            var action = early.Step(both, AutoQuit, Pair, At(1)).Request!;
            That(action.Controller == Sky, "later verified main controller selected once");
            var result = early.Complete(action, accepted, At(2));
            if (accepted) result = early.Step(both, AutoQuit, Pair, At(7));
            That(result == new GuardUpdate(accepted ? Timeout : Rejected, true, false, null),
                "earlier helper warning does not hide a failed request or timeout");
            That(early.Step(both, AutoQuit, Pair, At(90)) == result with { ShowPrompt = false },
                "this main instance is warned once without retry");
        }
    }
}
