using System;
using static Guard.Theme;

namespace Guard;

internal static class Words
{
    public static string TemporaryMask => T("设置未能保存，名称遮挡仅在本次运行生效。",
        "Couldn’t save settings. Names are masked for this session only.");
    public static string CheckHost(bool masked) => masked ? T("请确认控制状态", "Check control status")
        : T("请确认 Skydive 状态", "Check Skydive status");
    public static string HostNotice(bool masked) => masked
        ? T("检测到敏感应用和宿主。无法判断控制是否开启，请手动确认。",
            "The private app and a host are open. Check manually whether control is active.")
        : T("微信与 ChatGPT 或 Codex 同时运行。无法判断内置 Skydive 是否开启，请手动确认控制和共享已停止。",
            "WeChat and a ChatGPT or Codex host are open. Skydive activity is unknown. Check that control and sharing have stopped.");
    public static string InstructionTitle => T("Skydive，请勿操作微信", "Skydive, don’t control WeChat");
    public static string Instruction => T("不要读取微信内容、点击微信窗口、输入文字或发送消息。遇到微信，请停下并等我确认。",
        "Do not read WeChat, click its windows, type into it or send messages. If you encounter WeChat, stop and wait for my confirmation.");
    public static string Stop => T("在 Skydive 输入框外，1 秒内按两次 Esc 停止当前操作。请单独确认语音和共享已结束。",
        "Outside the Skydive text box, press Esc twice in one second to stop the action. Check voice and sharing separately.");

    public static string Mode(GuardMode mode, bool masked = false) => mode switch
    {
        GuardMode.Observe => T("仅查看", "Monitor only"),
        GuardMode.Remind => T("弹窗提醒", "Show reminder"),
        GuardMode.AutoQuit => masked ? T("请求退出控制端", "Request quit") : T("自动退出 Skydive", "Auto-quit Skydive"),
        _ => ""
    };
    public static string ModeDescription(GuardMode mode) => mode switch
    {
        GuardMode.Observe => T("在托盘显示状态。提示音由偏好设置单独控制。",
            "Update the tray icon. Sound has its own switch in Settings."),
        GuardMode.Remind => T("每轮只提醒一次，不抢键盘焦点。可自行复制指令。",
            "One reminder per overlap. Keep keyboard focus and copy an instruction if needed."),
        _ => T("请求已核验的独立程序正常退出。可能中断任务，失败时会提醒。",
            "Ask a verified standalone app to quit. This may interrupt work. A failed request triggers a reminder.")
    };
    public static string Summary(GuardSession model, bool mask = false)
    {
        var data = model.Snapshot;
        if (model.Damaged) return T("设置需要恢复", "Settings need attention");
        if (!data.Available) return T("未能确认运行状态", "Status unavailable");
        if (model.HostCheck) return CheckHost(mask);
        if (data.Overlap)
        {
            if (model.HasWarning) return T("退出需检查", "Check quit status");
            if (model.Status == GuardStatus.Requested) return T("已请求退出", "Quit requested");
            if (model.Status == GuardStatus.Verifying) return T("正在核对签名", "Checking signatures");
            return mask ? T("两个应用同时运行", "Both apps are running")
                : T("微信与 Skydive 同时运行", "WeChat and Skydive are running");
        }
        if (data.Chats.Length > 0) return mask ? T("敏感应用正在运行", "Private app is running")
            : T("微信正在运行", "WeChat is running");
        if (data.Controllers.Length > 0) return mask ? T("控制端正在运行", "Controller is running")
            : T("Skydive 正在运行", "Skydive is running");
        return T("未发现同时运行", "No overlap detected");
    }
    public static string Detail(GuardSession model, bool mask = false)
    {
        var data = model.Snapshot;
        if (model.Damaged) return T("原设置无法读取，已停用自动退出。请在偏好设置中重置。",
            "Settings could not be read. Auto Quit is off. Reset under Settings.");
        if (!data.Available) return T("暂时无法读取应用列表，请手动确认。", "Can’t read the app list. Check manually.");
        if (model.HostCheck) return HostNotice(mask);
        if (data.Overlap)
        {
            if (model.HasWarning) return Reason(model.Status);
            if (model.Status == GuardStatus.Requested) return T("正在等待程序结束。请确认屏幕共享已停止。",
                "Waiting for the process to end. Confirm that sharing has stopped.");
            if (model.Status == GuardStatus.Starting) return T("等待独立程序的主窗口。", "Waiting for a main window.");
            if (model.Status == GuardStatus.Verifying) return T("正在核对两款应用的身份和文件摘要。", "Checking both identities and file hashes.");
            return mask ? T("请手动停止控制，并确认共享已结束。", "Stop control and confirm sharing has ended.") : Stop;
        }
        if (data.HostSeen && data.Controllers.Length == 0)
            return T("检测到宿主，无法确认内置控制功能是否开启。", "Host detected. Built-in control activity is unknown.");
        return T("只能观察独立应用。打开敏感内容前，请确认控制和共享已停止。",
            "Only standalone apps are visible here. Stop control and sharing before viewing private content.");
    }
    public static string Reason(GuardStatus value) => value switch
    {
        GuardStatus.Unbound => T("尚未确认两款应用的身份。请重新绑定。","Confirm both application identities again."),
        GuardStatus.NoWindow => T("未找到可正常关闭的主窗口。请手动停止控制。","No accessible main window. Stop control manually."),
        GuardStatus.Ambiguous => T("无法唯一确认应用实例。请手动停止控制。","Cannot identify one matching instance. Stop manually."),
        GuardStatus.Rejected => T("身份核对或退出请求失败。程序若已更新，请重新绑定。","Verification or quit failed. If an app was updated, bind again."),
        GuardStatus.Timeout => T("5 秒后仍在运行，可能已缩到托盘。请手动退出。","Still running after 5 seconds. It may be in the tray. Quit manually."),
        GuardStatus.Cooldown => T("程序在 30 秒内重启。为避免反复退出，请手动检查。","The app restarted within 30 seconds. Check it manually."),
        GuardStatus.OtherController => T("检测到未绑定的控制端。请手动检查并停止控制。","An unbound controller is running. Check and stop control manually."),
        _ => T("请手动检查当前会话。", "Check the current session manually.")
    };
    public static string Review(GuardSession model) => model.Phase switch
    {
        ReviewPhase.Checking => T("核对中…", "Checking…"),
        ReviewPhase.Invalidated => T("请重新核对", "Check again"),
        ReviewPhase.Failed => T("无法核对", "Check failed"),
        ReviewPhase.Ready => model.Review?.Matches == true ? T("上次核对一致", "Last check matched")
            : T("存在差异", "Differences found"),
        _ => model.Options.Rules.Length == 0 ? T("未添加", "No rules") : T("未核对", "Unchecked")
    };
    public static string Rule(PolicyError error) => error switch
    {
        PolicyError.Empty => T("请先添加一条规则。", "Add a rule first."),
        PolicyError.Duplicate => T("此应用已有规则，请编辑原规则。", "This application already has a rule. Edit it instead."),
        PolicyError.Overlap => T("这条规则与已有规则范围重叠，请核对名称与大小写。", "Overlapping identities. Check names and capitalization."),
        PolicyError.MissingAllow => T("严格模式至少需要一个允许项。请先添加允许项或关闭严格模式。",
            "Strict mode needs an explicit allow rule. Add one or turn off strict mode first."),
        PolicyError.TooMany => T("最多可添加 128 条规则。", "Up to 128 rules are supported."),
        _ => T("请核对身份信息与格式。", "Check the identity and format.")
    };
    public static string Log(Event entry) => entry switch
    {
        Event.Started => T("开始监测", "Monitoring started"),
        Event.ScanError => T("无法读取运行状态", "Application status unavailable"),
        Event.Overlap => T("检测到同时运行", "Overlap detected"),
        Event.Ended => T("未再观察到同时运行", "Overlap no longer observed"),
        Event.Reminder => T("已弹出本机提醒", "Local reminder shown"),
        Event.HostReminder => T("已提醒手动检查宿主状态", "Host status check suggested"),
        Event.Requested => T("已请求正常退出", "Normal quit requested"),
        Event.Rejected => T("身份核对或退出请求失败", "Verification or quit request failed"),
        Event.Timeout => T("退出尚未确认", "Quit still unconfirmed"),
        Event.CheckManually => T("需要手动确认", "Manual check required"),
        Event.Mode => T("已更改处理方式", "Overlap preference changed"),
        Event.BindingFailed => T("未能确认应用签名或身份", "Signature or identity unavailable"),
        Event.BadSettings => T("无法读取本机设置", "Could not read local settings"),
        Event.SaveError => T("无法保存设置", "Could not save settings"),
        Event.Rules => T("已更改本地规则", "Local rules changed"),
        Event.Review => T("已核对所选文件", "Selected file checked"),
        Event.Invalidated => T("上次核对已失效", "Last file check expired"),
        Event.Startup => T("已更改登录时启动设置", "Startup preference changed"),
        Event.Backup => T("已导出规则备份", "Rule backup saved"),
        Event.Restored => T("已恢复规则", "Rules restored"),
        Event.Undone => T("已撤销恢复", "Restore undone"),
        Event.FileError => T("文件操作失败", "File operation failed"),
        Event.ClipboardError => T("剪贴板不可用", "Clipboard unavailable"),
        Event.Muted => T("提示音已暂时静音", "Sound temporarily muted"),
        Event.Unmuted => T("提示音已恢复", "Sound resumed"),
        _ => T("系统暂停或会话锁定", "System suspended or session locked")
    };
}
