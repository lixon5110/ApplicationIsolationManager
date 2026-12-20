using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;
using Drawing = System.Drawing;
using static Guard.Theme;

namespace Guard;

internal static class Program
{
    [STAThread]
    internal static int Main(string[] args)
    {
        const string instance = @"Local\SkydiveWeChatGuard.Desktop";
        bool background = args.Contains("--background", StringComparer.OrdinalIgnoreCase);
        using var single = new Mutex(true, instance, out bool first);
        using var wake = new EventWaitHandle(false, EventResetMode.AutoReset, instance + ".Open");
        if (!first)
        {
            if (!background) wake.Set();
            return 0;
        }

        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        try
        {
            Theme.Install();
            using var session = new GuardSession(Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SkydiveWeChatGuard"));
            using var desktop = new DesktopHost(session);
            var listen = ThreadPool.RegisterWaitForSingleObject(wake, (_, _) =>
            {
                if (!app.Dispatcher.HasShutdownStarted)
                    app.Dispatcher.BeginInvoke(new Action(() => desktop.Open(0)));
            }, null, Timeout.Infinite, false);
            try
            {
                app.Startup += (_, _) =>
                {
                    SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(app.Dispatcher));
                    desktop.Start(background);
                };
                return app.Run();
            }
            finally { listen.Unregister(null); }
        }
        catch (Exception error) when (error is not OutOfMemoryException)
        {
            MessageBox.Show(T("守护工具已停止。请先手动暂停控制与共享，再重新打开工具。",
                "The guard has stopped. Pause control and sharing manually before reopening it.") +
                Environment.NewLine + error.GetType().Name, Ui.Title, MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }
}

internal sealed class DesktopHost : IDisposable
{
    private readonly GuardSession model;
    private readonly Forms.NotifyIcon tray;
    private readonly Forms.ContextMenuStrip menu = new();
    private readonly Drawing.Icon normal;
    private readonly Drawing.Icon alert;
    private readonly LoginShortcut startup;
    private readonly Dispatcher ui = Dispatcher.CurrentDispatcher;
    private TrayPanel? panel;
    private Reminder? reminder;
    private ManagerWindow? manager;
    private bool disposed;
    private bool masked;
    private bool english;
    private bool locked;
    private bool sleeping;
    private bool? lastAlert;
    internal TrayPanel? Panel => panel;
    internal Reminder? CurrentReminder => reminder;
    internal ManagerWindow? Settings => manager;
    internal bool TrayVisible => tray.Visible;
    internal Forms.ContextMenuStrip TrayMenu => menu;

    public DesktopHost(GuardSession model, LoginShortcut? shortcut = null)
    {
        this.model = model;
        masked = model.Options.Mask;
        english = English;
        startup = shortcut ?? new LoginShortcut(typeof(Program).Assembly.Location);
        normal = ReadIcon("Guard.ico");
        alert = ReadIcon("Attention.ico");
        tray = new Forms.NotifyIcon { ContextMenuStrip = menu };
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) TogglePanel(); };
        menu.Opening += (_, e) =>
        {
            // WinForms pre-cancels Opening on an initially empty context menu.
            BuildMenu();
            e.Cancel = menu.Items.Count == 0;
        };
        model.Changed += Changed;
        model.Prompt += ShowReminder;
        model.Dismiss += CloseReminder;
        SystemEvents.UserPreferenceChanged += OnPreference;
        SystemEvents.PowerModeChanged += OnPower;
        SystemEvents.SessionSwitch += OnSession;
    }

    private static Drawing.Icon ReadIcon(string name)
    {
        using var content = Asset(name);
        using var icon = new Drawing.Icon(content, Forms.SystemInformation.SmallIconSize);
        return (Drawing.Icon)icon.Clone();
    }

    public void Start(bool background)
    {
        RefreshIcon();
        tray.Visible = true;
        model.Begin();
        if (!background || model.Damaged) Open(model.Damaged ? 3 : 0);
    }

    private void Later(Action action)
    {
        if (!ui.HasShutdownStarted)
            ui.BeginInvoke(new Action(() => { if (!disposed) action(); }));
    }
    private void OnPreference(object sender, UserPreferenceChangedEventArgs e) => Later(() =>
    {
        Palette();
        manager?.RefreshTheme();
    });
    private void OnPower(object sender, PowerModeChangedEventArgs e) => Later(() =>
    {
        if (e.Mode == PowerModes.StatusChange) return;
        sleeping = e.Mode == PowerModes.Suspend;
        SetPaused(locked || sleeping);
    });
    private void OnSession(object sender, SessionSwitchEventArgs e) => Later(() =>
    {
        switch (e.Reason)
        {
            case SessionSwitchReason.SessionLock:
            case SessionSwitchReason.RemoteDisconnect:
            case SessionSwitchReason.ConsoleDisconnect:
                locked = true;
                break;
            case SessionSwitchReason.SessionUnlock:
            case SessionSwitchReason.RemoteConnect:
            case SessionSwitchReason.ConsoleConnect:
                locked = false;
                break;
        }
        SetPaused(locked || sleeping);
    });

    internal void SetPaused(bool value)
    {
        if (value) panel?.Hide();
        model.Pause(value, reminder is { PreviewOnly: false, IsVisible: true });
    }

    private void BuildMenu()
    {
        foreach (var item in menu.Items.Cast<Forms.ToolStripItem>().ToArray()) item.Dispose();
        menu.Items.Clear();
        void Add(string text, Action action, bool isChecked = false)
        {
            var item = new Forms.ToolStripMenuItem(text) { Checked = isChecked };
            item.Click += (_, _) => Later(action);
            menu.Items.Add(item);
        }
        Add(T("打开守护面板", "Open guard"), () => Open(0));
        Add(T("访问规则", "Access rules"), () => Open(1));
        Add(T("事件记录", "Activity"), () => Open(2));
        Add(T("偏好设置", "Settings"), () => Open(3));
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add(model.MaskSessionOnly ? T("仅本次遮挡名称", "Mask names this session only") :
            T("遮挡托盘与提醒中的名称", "Mask names in tray and alerts"), () =>
        {
            if (!model.Save(model.Options with { Mask = !model.Options.Mask }) && !model.MaskSessionOnly) Open(3);
        }, model.Options.Mask);
        if (model.Options.Chime)
            Add(model.IsMuted ? T("恢复提示音", "Resume sound") : T("静音 15 分钟", "Mute for 15 minutes"),
                () => model.Mute(!model.IsMuted));
        Add(T("预览提醒", "Preview reminder"), model.Preview);
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add(T("退出守护工具", "Quit guard"), Quit);
    }

    private void RefreshIcon()
    {
        if (lastAlert != model.Attention)
        {
            lastAlert = model.Attention;
            tray.Icon = model.Attention ? alert : normal;
        }
        string name = Words.Summary(model, model.Options.Mask);
        string mode = Words.Mode(model.Options.Mode, model.Options.Mask);
        var label = name + " · " + mode;
        // .NET Framework's NotifyIcon limit is 63 UTF-16 units.
        if (label.Length > 63) label = name;
        if (tray.Text != label) tray.Text = label;
    }
    private void Changed(Change kind)
    {
        if (disposed || kind == Change.Journal) return;
        if (kind == Change.Duration) { if (panel?.IsVisible == true) panel.RefreshTime(); return; }
        if (english != English)
        {
            english = English;
            panel?.Close();
            panel = null;
        }
        if (masked != model.Options.Mask || reminder != null && kind == Change.Options)
        {
            masked = model.Options.Mask;
            if (reminder != null) ShowReminder(reminder.PreviewOnly);
        }
        RefreshIcon();
        panel?.Update();
    }

    public void TogglePanel()
    {
        if (disposed) return;
        if (panel?.IsVisible == true) { panel.Hide(); return; }
        if (manager?.IsVisible == true && !manager.IsEnabled) return;
        if (panel == null)
        {
            var created = new TrayPanel(model, Open, Quit);
            created.Closed += (_, _) => { if (panel == created) panel = null; };
            panel = created;
        }
        panel.Present();
    }
    public void Open(int page)
    {
        if (disposed) return;
        panel?.Hide();
        manager ??= new ManagerWindow(model, startup);
        manager.Present(page);
    }
    private void CloseReminder()
    {
        reminder?.Close();
        reminder = null;
    }
    private void ShowReminder(bool preview)
    {
        if (disposed || preview && reminder?.PreviewOnly == false) return;
        CloseReminder();
        panel?.Hide();
        var current = new Reminder(model, preview, () => Open(0));
        reminder = current;
        current.Closed += (_, _) => { if (reminder == current) reminder = null; };
        current.Show();
    }

    private void Quit()
    {
        Dispose();
        Application.Current.Shutdown();
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        model.Changed -= Changed;
        model.Prompt -= ShowReminder;
        model.Dismiss -= CloseReminder;
        SystemEvents.UserPreferenceChanged -= OnPreference;
        SystemEvents.PowerModeChanged -= OnPower;
        SystemEvents.SessionSwitch -= OnSession;
        model.Dispose();
        tray.Visible = false;
        tray.Dispose();
        menu.Dispose();
        normal.Dispose();
        alert.Dispose();
        CloseReminder();
        panel?.Close();
        manager?.Finish();
    }
}
