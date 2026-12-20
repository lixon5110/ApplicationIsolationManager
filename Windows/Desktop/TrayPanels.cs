using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;
using Forms = System.Windows.Forms;
using static Guard.Theme;
using static Guard.Ui;

namespace Guard;

internal static class TrayPosition
{
    public static void Place(Window window)
    {
        var p = Forms.Cursor.Position;
        var working = Forms.Screen.FromPoint(p).WorkingArea;
        var handle = new WindowInteropHelper(window).Handle;
        if (handle == IntPtr.Zero) return;
        // Always use pixel coordinates for the native monitor and non-client bounds.
        if (!GetWindowRect(handle, out var frame)) return;
        var w = frame.Right - frame.Left;
        var h = frame.Bottom - frame.Top;
        int margin = (int)Math.Ceiling(12 * VisualTreeHelper.GetDpi(window).DpiScaleX);
        int x = Math.Max(working.Left + margin, working.Right - w - margin);
        int y = Math.Max(working.Top + margin, working.Bottom - h - margin);
        SetWindowPos(handle, IntPtr.Zero, x, y, 0, 0, 0x0015); // NOSIZE | NOZORDER | NOACTIVATE
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr hwnd, IntPtr after,
        int x, int y, int width, int height, int flags);
}

internal sealed class PresenceRow : Grid
{
    private readonly bool chat;
    private readonly TextBlock label = Text("", 14, "Ink", true);
    private readonly TextBlock status = Small("");
    private readonly Ellipse led = new() { Height = 7, Width = 7 };
    private readonly ContentControl icon = new() { Focusable = false };
    private bool? masked;

    public PresenceRow(bool chat)
    {
        this.chat = chat;
        var head = Row(icon.Space(right: 12), label, true);
        var line = Row(head, Inline(led.Space(right: 7), status));
        Children.Add(line);
        Margin = new Thickness(15, 10, 15, 10);
        MinHeight = 24;
    }

    public void Update(MonitorSnapshot scan, bool mask = false)
    {
        bool active = (chat ? scan.Chats : scan.Controllers).Length > 0;
        if (masked != mask)
        {
            masked = mask;
            icon.Content = Glyph(mask ? "lock" : chat ? "chat" : "pointer", 21, chat ? "Accent" : "Muted");
        }
        label.Text = AppName(chat, mask);
        status.Text = !scan.Available ? T("未知", "Unknown") : active ? T("运行中", "Running") :
            !chat && scan.HostSeen ? T("仅宿主", "Host only") : T("未发现", "Not seen");
        led.SetResourceReference(Shape.FillProperty, scan.Available && active ? "Accent" : "Muted");
        Tint(status, scan.Available && active ? "Accent" : "Muted");
    }
}

internal sealed class TrayPanel : Window
{
    private readonly GuardSession model;
    private readonly Action<int> open;
    private readonly Action quit;
    private readonly TextBlock headline = Text("", 19, "Ink", true);
    private readonly TextBlock detail = Small("");
    private readonly TextBlock policy = Small("");
    private readonly TextBlock mode = Small("");
    private readonly TextBlock time = Small("");
    private readonly TextBlock maskNotice = Small("", "Warn");
    private readonly PresenceRow chat = new(true);
    private readonly PresenceRow controller = new(false);
    private readonly Button privacy;
    public TrayPanel(GuardSession model, Action<int> open, Action quit)
    {
        this.model = model;
        this.open = open;
        this.quit = quit;
        WindowDefaults(this, true);
        Width = 370;
        SizeToContent = SizeToContent.Height;
        MaxHeight = Math.Max(290, SystemParameters.WorkArea.Height - 24);
        Topmost = true;
        Title = T("守护状态", "Guard status");
        privacy = Symbol("eye", "", ToggleMask).Id("Privacy");
        var settings = Symbol("settings", T("偏好设置", "Settings"), () => Go(3)).Id("Settings");
        var top = Row(Inline(new Image { Source = Logo(48), Width = 21, Height = 21 }.Space(right: 9),
            Text(Title, 13, "Ink", true)), Inline(privacy, settings));
        var panel = Stack(top, maskNotice.Space(5), headline.Space(8), detail.Space(5, 14),
            Surface(Stack(chat, Divider(15), controller)),
            Jump("home", T("同时运行时", "On overlap"), mode, 0).Space(8),
            Jump("rules", T("访问规则", "Access rules"), policy, 1),
            Divider().Space(8, 6),
            Row(Inline(Symbol("clock", T("事件记录", "Activity"), () => Go(2)), time.Space(left: 3)),
                Symbol("power", T("退出守护工具", "Quit guard"), quit).Id("Quit")));
        panel.Margin = new Thickness(17, 11, 12, 9);
        Content = Surface(Scroll(panel), color: "Canvas");
        Update();
        Deactivated += (_, _) => { if (IsVisible) Hide(); };
        PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) Hide(); };
        SizeChanged += (_, _) => { if (IsVisible) TrayPosition.Place(this); };
        Loaded += (_, _) => TrayPosition.Place(this);
    }

    private void Go(int page)
    {
        Hide();
        open(page);
    }

    private Button Jump(string glyph, string name, TextBlock value, int page)
    {
        var button = Btn(name, () => Go(page), "Flat");
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.Content = Row(Inline(Glyph(glyph, 17, "Muted").Space(right: 9), Text(name, 13)),
            Inline(value, Glyph("arrow", 14, "Muted").Space(left: 6)));
        button.MinHeight = 38;
        return button.Id("Jump" + page);
    }

    private void ToggleMask()
    {
        if (!model.Save(model.Options with { Mask = !model.Options.Mask }) && !model.MaskSessionOnly) Go(3);
    }

    public void Update()
    {
        var mask = model.Options.Mask;
        maskNotice.Text = Words.TemporaryMask;
        maskNotice.Visibility = model.MaskSessionOnly ? Visibility.Visible : Visibility.Collapsed;
        headline.Text = Words.Summary(model, mask);
        AutomationProperties.SetLiveSetting(headline, AutomationLiveSetting.Polite);
        Tint(headline, model.Snapshot.Overlap || model.HostCheck || model.HasWarning || model.Damaged ? "Warn" : "Ink");
        detail.Text = Words.Detail(model, mask);
        chat.Update(model.Snapshot, mask);
        controller.Update(model.Snapshot, mask);
        policy.Text = Words.Review(model);
        Tint(policy, model.Phase == ReviewPhase.Failed || model.Review?.Matches == false ? "Warn" : "Muted");
        mode.Text = model.HasWarning && model.Snapshot.Overlap ? T("退出需检查", "Check quit") :
            Words.Mode(model.Options.Mode, mask);
        Tint(mode, model.HasWarning && model.Snapshot.Overlap ? "Warn" : "Muted");
        privacy.Content = Glyph(mask ? "hidden" : "eye", 17, mask ? "Accent" : "Ink");
        string label = mask ? T("显示名称", "Show names") : T("遮挡名称", "Mask names");
        privacy.ToolTip = label;
        AutomationProperties.SetName(privacy, label);
        RefreshTime();
    }

    public void RefreshTime()
    {
        time.Text = model.Snapshot.Overlap ? WordsDuration(model.OverlapDuration) : T("事件记录", "Activity");
    }
    internal static string WordsDuration(TimeSpan elapsed) => T("已共存 ", "Overlap ") +
        ((int)elapsed.TotalHours).ToString("00") + elapsed.ToString(@"\:mm\:ss");

    public void Present()
    {
        Update();
        Show();
        TrayPosition.Place(this);
        Activate();
        privacy.Focus();
    }
}

internal sealed class Reminder : Window
{
    public bool PreviewOnly { get; }
    public bool Masked { get; }
    public bool HostOnly { get; }
    public Reminder(GuardSession model, bool preview, Action<int> open)
    {
        PreviewOnly = preview;
        Masked = model.Options.Mask;
        HostOnly = !preview && model.HostCheck;
        WindowDefaults(this, true);
        ShowActivated = false;
        Topmost = true;
        Focusable = false;
        Width = 404;
        MaxHeight = Math.Max(240, SystemParameters.WorkArea.Height - 24);
        SizeToContent = SizeToContent.Height;
        Title = HostOnly ? Words.CheckHost(Masked) :
            Masked ? T("请勿操作敏感应用", "Don’t control sensitive apps") : Words.InstructionTitle;
        var head = Row(Row(Glyph("alert", 21, "Warn").Space(right: 10), Text(Title, 17, "Ink", true), true),
            Symbol("close", T("关闭提醒", "Dismiss reminder"), Close));
        var content = Stack(head);
        if (preview) content.Children.Add(Small(T("预览提醒，不会请求退出。", "Preview only. No quit request.")).Space(4));
        else if (model.HasWarning) content.Children.Add(Text(Words.Reason(model.Status), 13, "Warn", true).Space(5));
        var note = Text(HostOnly ? Words.HostNotice(Masked) :
            Masked ? T("请停止控制，并确认语音和共享已结束。", "Stop control. Check that voice and sharing have ended.")
            : Words.Instruction, 14);
        content.Children.Add(note.Space(10, 9));
        var local = Small(T("本机提醒，未发送给 Skydive。", "Local reminder. Nothing was sent to Skydive."));
        if (!Masked) content.Children.Add(local);
        content.Children.Add(Divider().Space(15, 11));
        var actions = Inline();
        if (!Masked)
        {
            var copy = Btn(T("复制指令", "Copy instruction"), () =>
            {
                var copied = ToClipboard(Words.InstructionTitle + Environment.NewLine + Words.Instruction);
                local.Text = copied ? T("已复制。请自行粘贴到自定义指令。", "Copied. Paste it into Custom instructions.")
                    : T("剪贴板不可用，请稍后再试。", "Clipboard unavailable. Try again.");
                if (!copied) model.Add(Event.ClipboardError);
            }).Id("CopyInstruction");
            actions.Children.Add(copy.Space(right: 8));
        }
        actions.Children.Add(Btn(T("知道了", "OK"), Close, "Primary").Id("Dismiss"));
        var link = Btn(T("设置", "Settings"), () => { Close(); open(HostOnly ? 3 : 0); }, "Link")
            .Id("ReminderSettings");
        link.HorizontalAlignment = HorizontalAlignment.Left;
        content.Children.Add(Row(link, actions));
        content.Margin = new Thickness(18, 13, 17, 16);
        Content = Surface(Scroll(content));
        SourceInitialized += (_, _) =>
        {
            var helper = new WindowInteropHelper(this);
            const int style = -20, noActivate = 0x08000000, toolWindow = 0x80;
            SetWindowLongW(helper.Handle, style, GetWindowLongW(helper.Handle, style) | noActivate | toolWindow);
        };
        Loaded += (_, _) => TrayPosition.Place(this);
        SizeChanged += (_, _) => { if (IsVisible) TrayPosition.Place(this); };
    }

    [DllImport("user32.dll")] private static extern int GetWindowLongW(IntPtr window, int index);
    [DllImport("user32.dll")] private static extern int SetWindowLongW(IntPtr window, int index, int value);
}
