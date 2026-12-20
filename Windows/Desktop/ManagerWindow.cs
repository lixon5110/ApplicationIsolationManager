using System;
using System.ComponentModel;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using static Guard.Theme;
using static Guard.Ui;

namespace Guard;

internal sealed partial class ManagerWindow : Window
{
    private readonly GuardSession model;
    private readonly LoginShortcut startup;
    private readonly Grid frame = new();
    private readonly StackPanel rail = new();
    private readonly RadioButton[] tabs = new RadioButton[4];
    private readonly ScrollViewer scroll = Scroll(new Grid());
    private readonly TextBlock notice = Small("");
    private readonly DockPanel body = new();
    private readonly TextBlock headline = Text("", 23, "Ink", true);
    private readonly TextBlock detail = Text("", 13, "Muted");
    private readonly TextBlock duration = Small("");
    private readonly PresenceRow chat = new(true);
    private readonly PresenceRow controller = new(false);
    private readonly DispatcherTimer clear = new() { Interval = TimeSpan.FromSeconds(7) };
    private bool closed;
    private bool dialogOpen;
    private bool english;
    private int page;
    private int redraw;
    private bool pending;
    internal int CurrentPage => page;
    internal bool InDialog => dialogOpen || OwnedWindows.Count > 0;

    public ManagerWindow(GuardSession session, LoginShortcut shortcut)
    {
        model = session;
        startup = shortcut;
        WindowDefaults(this);
        Width = Math.Min(758, SystemParameters.WorkArea.Width - 24);
        Height = Math.Min(615, SystemParameters.WorkArea.Height - 24);
        MinHeight = Math.Min(440, Height);
        MinWidth = Math.Min(642, Width);
        MaxHeight = SystemParameters.WorkArea.Height;
        AutomationProperties.SetLiveSetting(notice, AutomationLiveSetting.Polite);
        AutomationProperties.SetLiveSetting(headline, AutomationLiveSetting.Polite);
        frame.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        frame.RowDefinitions.Add(new RowDefinition());
        frame.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        frame.ColumnDefinitions.Add(new ColumnDefinition());
        frame.SetResourceReference(Panel.BackgroundProperty, "Rail");
        rail.Margin = new Thickness(11, 12, 11, 0);
        var bottom = new DockPanel();
        var identity = Inline(Glyph("lock", 15, "Muted"), Small("v0.4.0").Space(left: 8)).Space(8, 18, 24);
        DockPanel.SetDock(identity, Dock.Bottom);
        bottom.Children.Add(identity);
        bottom.Children.Add(rail);
        Grid.SetRow(bottom, 1);
        frame.Children.Add(bottom);
        notice.Visibility = Visibility.Collapsed;
        notice.Margin = new Thickness(23, 10, 23, 10);
        DockPanel.SetDock(notice, Dock.Bottom);
        body.Children.Add(notice);
        body.Children.Add(scroll);
        var inset = Surface(body, color: "Canvas");
        inset.CornerRadius = new CornerRadius(12, 0, 0, 0);
        inset.BorderThickness = new Thickness(1, 1, 0, 0);
        Grid.SetRow(inset, 1);
        Grid.SetColumn(inset, 1);
        frame.Children.Add(inset);
        Content = frame;
        clear.Tick += (_, _) => { clear.Stop(); notice.Visibility = Visibility.Collapsed; };
        BuildNavigation();
        model.Changed += OnChange;
        SourceInitialized += (_, _) => RefreshTheme();
        PreviewKeyDown += KeyPress;
        Closing += ClosingWindow;
        Closed += (_, _) => { clear.Stop(); model.Changed -= OnChange; };
    }

    private Grid? titleRow;
    private void BuildNavigation()
    {
        english = English;
        Title = Ui.Title;
        if (titleRow != null) frame.Children.Remove(titleRow);
        titleRow = TitleBar(Title, Close);
        Grid.SetColumnSpan(titleRow, 2);
        frame.Children.Add(titleRow);
        rail.Children.Clear();
        rail.Width = English ? 153 : 139;
        string[] labels = { T("守护", "Guard"), T("访问规则", "Access rules"), T("事件记录", "Activity"), T("偏好设置", "Settings") };
        string[] graphics = { "home", "rules", "clock", "settings" };
        for (int i = 0; i < labels.Length; i++)
        {
            int index = i;
            var b = new RadioButton
            {
                Content = Inline(Glyph(graphics[i], 19), Text(labels[i], 14).Space(left: 11)),
                IsChecked = page == index, GroupName = "navigation", ToolTip = labels[i] + "  Ctrl+" + (i + 1)
            }.Id("Tab" + i);
            b.SetResourceReference(StyleProperty, "Navigation");
            AutomationProperties.SetName(b, labels[i]);
            b.Checked += (_, _) => { if (page != index) Navigate(index); };
            tabs[i] = b;
            rail.Children.Add(b);
        }
    }

    public void RefreshTheme() => Theme.Backdrop(this, frame);
    private void ClosingWindow(object sender, CancelEventArgs e)
    {
        if (closed) return;
        e.Cancel = true;
        if (!InDialog) Hide();
    }
    private void KeyPress(object sender, KeyEventArgs e)
    {
        if (InDialog) return;
        if (e.Key == Key.Escape)
        {
            e.Handled = true;
            Hide();
        }
        else if (Keyboard.Modifiers == ModifierKeys.Control && e.Key >= Key.D1 && e.Key <= Key.D4)
        {
            e.Handled = true;
            int i = e.Key - Key.D1;
            Navigate(i);
            tabs[i].Focus();
        }
    }

    public void Finish()
    {
        if (closed) return;
        closed = true;
        foreach (Window child in OwnedWindows.Cast<Window>().ToArray()) child.Close();
        Close();
    }

    public void Present(int index)
    {
        if (closed) return;
        if (InDialog)
        {
            OwnedWindows.Cast<Window>().FirstOrDefault()?.Activate();
            return;
        }
        if (!IsVisible) Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        Navigate(index);
    }

    private void Navigate(int index)
    {
        if (InDialog || closed || index < 0 || index >= tabs.Length) return;
        page = index;
        tabs[index].IsChecked = true;
        clear.Stop();
        notice.Visibility = Visibility.Collapsed;
        RefreshPage(true);
    }

    private void OnChange(Change kind)
    {
        if (closed) return;
        if (page == 0 && kind == Change.Duration) { RefreshDuration(); return; }
        if (page == 0 && kind == Change.Observation) { UpdatePresence(); return; }
        if (kind == Change.Duration || kind == Change.Observation) return;
        if (kind == Change.Journal && page != 2 || kind == Change.File && page != 1 ||
            kind == Change.Audio && page != 3) return;
        pending = true;
        if (redraw != 0 || dialogOpen) return;
        redraw++;
        Dispatcher.BeginInvoke(new Action(() =>
        {
            redraw = 0;
            if (closed || InDialog || !pending) return;
            RefreshPage();
        }), DispatcherPriority.Loaded);
    }

    private void RefreshPage(bool top = false)
    {
        if (closed) return;
        if (dialogOpen) { pending = true; return; }
        pending = false;
        if (english != English) BuildNavigation();
        double offset = top ? 0 : scroll.VerticalOffset;
        string? focus = Keyboard.FocusedElement is FrameworkElement element && element.IsDescendantOf(scroll)
            ? AutomationProperties.GetAutomationId(element) : null;
        var content = page switch
        {
            1 => RulesPage(), 2 => JournalPage(), 3 => OptionsPage(), _ => Overview()
        };
        content.Margin = new Thickness(25, 18, 25, 24);
        scroll.Content = content;
        scroll.ScrollToVerticalOffset(offset);
        if (!top && !string.IsNullOrEmpty(focus))
        {
            Dispatcher.BeginInvoke(new Action(() =>
            {
                if (!closed && IsActive && ReferenceEquals(scroll.Content, content))
                    RestoreFocus(content, focus!);
            }), DispatcherPriority.Input);
        }
    }

    private static bool RestoreFocus(DependencyObject view, string id)
    {
        if (view is FrameworkElement e && AutomationProperties.GetAutomationId(e) == id && e.Focus()) return true;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(view); i++)
            if (RestoreFocus(VisualTreeHelper.GetChild(view, i), id)) return true;
        return false;
    }

    private void RefreshDuration()
    {
        duration.Text = model.Snapshot.Overlap ? TrayPanel.WordsDuration(model.OverlapDuration) : "";
    }
    private void UpdatePresence()
    {
        headline.Text = Words.Summary(model);
        Tint(headline, model.HasWarning || model.HostCheck || model.Damaged ? "Warn" : "Ink");
        detail.Text = Words.Detail(model);
        Tint(detail, model.HasWarning && model.Snapshot.Overlap ? "Warn" : "Muted");
        chat.Update(model.Snapshot);
        controller.Update(model.Snapshot);
        RefreshDuration();
    }

    private FrameworkElement Overview()
    {
        // Reparent the small live views without rebuilding them on each running-process tick.
        foreach (FrameworkElement element in new FrameworkElement[] { headline, detail, duration, chat, controller })
            if (element.Parent is Panel panel) panel.Children.Remove(element);
        UpdatePresence();
        var status = Stack(Row(headline.Id("Summary"), duration), detail.Space(3, 13),
            Surface(Stack(chat, Divider(15), controller)));
        var preview = Btn(T("预览提醒", "Preview reminder"), model.Preview, "Link").Id("Preview");
        var modes = new StackPanel();
        foreach (var mode in new[] { GuardMode.Observe, GuardMode.Remind, GuardMode.AutoQuit })
        {
            if (modes.Children.Count > 0) modes.Children.Add(Divider(15));
            var radio = Choice("overlap", Words.Mode(mode), Words.ModeDescription(mode),
                mode == model.Options.Mode, () => ChangeMode(mode)).Id("Mode" + mode);
            modes.Children.Add(radio);
        }
        status.Children.Add(Row(Text(T("同时运行时", "On overlap"), 14, "Ink", true), preview).Space(12, 4));
        status.Children.Add(Surface(modes));
        if (model.Options.Binding is PairBinding pair)
        {
            var summary = Small(pair.Chat.FileName + "   →   " + pair.Controller.FileName);
            status.Children.Add(Row(summary,
                Btn(T("查看绑定", "View binding"), ManageBinding, "Link").Id("Binding")).Space(9));
        }
        var privacy = Small(T("此工具无法拦截读屏或输入。请单独设置并测试访问规则。",
            "Screen access and input are not blocked. Configure and test access rules separately."));
        status.Children.Add(Row(privacy.Space(right: 9),
            Btn(T("访问规则", "Access rules"), () => Navigate(1), "Link")).Space(10));
        return status;
    }

    private void Notify(string text, bool warning = false)
    {
        notice.Text = text;
        Tint(notice, warning ? "Warn" : "Accent");
        notice.Visibility = Visibility.Visible;
        clear.Stop();
        clear.Start();
    }
    private void Failure()
    {
        model.Add(Event.FileError);
        Notify(T("操作未完成。请选择可用的本地文件，导出时请使用新文件名。",
                 "Could not complete the operation. Choose an accessible local file or a new export name."), true);
    }
    private bool Save(Preferences next)
    {
        if (model.Save(next)) return true;
        RefreshPage();
        if (model.MaskSessionOnly && next == model.Options) { Notify(Words.TemporaryMask, true); return false; }
        Notify(model.Damaged ? T("设置损坏，请先在偏好设置中重置。", "Reset damaged preferences in Settings first.")
            : T("未能保存。请检查本地文件权限。若关闭了自动退出，请在下次启动时重新确认。",
                "Save failed. Check file permissions. Verify your Auto Quit choice again at the next launch."), true);
        return false;
    }
}
