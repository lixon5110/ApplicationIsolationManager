using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using static Guard.Tests.Check;

namespace Guard.Tests;

/// <summary>Render the guard's own visual tree with in-memory fixtures only. Never capture the desktop.</summary>
internal static class GuiTests
{
    private static readonly string Desktop = typeof(DesktopHost).Assembly.Location;

    public static void Shortcut()
    {
        string path = NewFolder();
        try
        {
            var shortcut = new LoginShortcut(Desktop, path);
            That(shortcut.State() == StartupState.Off, "no implicit login item");
            That(shortcut.Set(true) && shortcut.State() == StartupState.On, "create and inspect a private shell shortcut");
            That(Directory.GetFiles(path, "*.lnk").Length == 1, "one shortcut only");
            var alternate = new LoginShortcut(Assembly.GetExecutingAssembly().Location, path);
            That(alternate.State() == StartupState.Other && !alternate.Set(false), "another copy cannot remove it");
            That(shortcut.Set(false) && shortcut.State() == StartupState.Off, "toggle off removes the owned link");
            That(!Directory.EnumerateFiles(path).Any(), "no shortcut residue");
        }
        finally { Directory.Delete(path, true); }
    }

    private static string NewFolder() => Directory.CreateDirectory(
        Path.Combine(Path.GetTempPath(), "GuardViewTest-" + Guid.NewGuid().ToString("N"))).FullName;

    private static void Layout()
    {
        var dispatcher = Dispatcher.CurrentDispatcher;
        var frame = new DispatcherFrame();
        dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, new Action(() => frame.Continue = false));
        Dispatcher.PushFrame(frame);
    }
    private static IEnumerable<DependencyObject> Below(DependencyObject node)
    {
        yield return node;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(node); ++i)
            foreach (var child in Below(VisualTreeHelper.GetChild(node, i))) yield return child;
    }

    private static FrameworkElement? Find(Window window, string id)
    {
        window.UpdateLayout();
        return Below(window).OfType<FrameworkElement>().FirstOrDefault(x => AutomationProperties.GetAutomationId(x) == id);
    }
    private static void Click(Window w, string id)
    {
        var button = Find(w, id) as ButtonBase;
        That(button != null && button.IsEnabled && button.IsVisible, "ready " + id);
        if (button is ToggleButton toggle)
            toggle.IsChecked = toggle is RadioButton || toggle.IsChecked != true;
        button!.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, button));
        Layout();
    }

    private static void Capture(Window window, string name, double scale = 1.5)
    {
        Layout();
        window.UpdateLayout();
        var surface = (FrameworkElement)window.Content;
        int w = (int)Math.Ceiling(surface.ActualWidth * scale);
        int h = (int)Math.Ceiling(surface.ActualHeight * scale);
        That(window.IsVisible && !window.ShowInTaskbar && w >= 300 && h > 100 && w <= 2300 && h < 2300,
            name + " has usable client bounds without a taskbar button");
        var text = Below(surface).OfType<TextBlock>().Where(t => t.IsVisible && t.Text.Length != 0).ToList();
        That(text.Count >= 3, name + " visible labels");
        var clipped = text.Where(t => t.ActualWidth < 1 || t.ActualHeight + 1 < t.FontSize).Select(t => t.Text).ToArray();
        That(clipped.Length == 0, name + " readable labels: " + string.Join(", ", clipped));
        var bitmap = new RenderTargetBitmap(w, h, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        // DWM paints Mica outside the WPF tree. Render the same opaque rail that
        // the app uses with transparency disabled, without touching the desktop.
        if (window is ManagerWindow)
        {
            var backing = new DrawingVisual();
            using (var context = backing.RenderOpen())
                context.DrawRectangle((Brush)surface.FindResource("Rail"), null,
                    new Rect(0, 0, w / scale, h / scale));
            bitmap.Render(backing);
        }
        bitmap.Render(surface);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        var directory = Path.GetFullPath(Path.Combine("Windows", "out", "Views"));
        Directory.CreateDirectory(directory);
        using var file = File.Create(Path.Combine(directory, name + ".png"));
        encoder.Save(file);
        That(file.Length > 1000, name + " nonempty image");
        Console.WriteLine("Rendered {0} {1}x{2}", name, w, h);
    }

    private static void Wait(Func<bool> ready)
    {
        var until = DateTime.UtcNow.AddSeconds(6);
        do
        {
            Layout();
            if (ready()) return;
            Thread.Sleep(10);
        } while (DateTime.UtcNow < until);
        throw new TimeoutException("Guard fixture timed out");
    }

    [DllImport("user32.dll")] private static extern int GetWindowLongW(IntPtr handle, int index);

    public static void Views()
    {
        // Hosted Windows installations may lack a Chinese fallback font. A local font
        // may be supplied to the renderer only. It is never bundled with the guard.
        var fontDir = Environment.GetEnvironmentVariable("GUARD_FIXTURE_FONT");
        if (!string.IsNullOrWhiteSpace(fontDir) && Directory.Exists(fontDir))
        {
            var uri = new Uri(Path.GetFullPath(fontDir).TrimEnd('\\') + "\\");
            Theme.Typeface = new FontFamily(uri, "Segoe UI, ./#Noto Sans CJK SC, Microsoft YaHei UI");
        }
        foreach (string lang in new[] { "zh", "en" })
        {
            Theme.Palette(false, false);
            bool en = lang == "en";
            string folder = NewFolder();
            try
            {
                var scenario = new MonitorSnapshot(true, Array.Empty<AppInstance>(), Array.Empty<AppInstance>(), false);
                var model = new GuardSession(folder, () => scenario,
                    (_, _, _, _) => false, () => { });
                That(model.Save(model.Options with { Language = lang }), "save locale");
                var shortcut = new LoginShortcut(Desktop, folder);
                SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext());
                using var host = new DesktopHost(model, shortcut);
                host.Start(true);
                Wait(() => model.Snapshot.Available);
                That(host.TrayVisible && host.Settings == null, "background opens only a tray icon");
                var menu = host.TrayMenu;
                for (int i = 0; i < 2; ++i)
                {
                    menu.Show(new System.Drawing.Point(40, 40));
                    Layout();
                    That(menu.Visible && menu.Items.Count == 9, "context menu opens and refreshes");
                    That(menu.Items[8].Text == (en ? "Quit guard" : "退出守护工具"), "localized quit menu");
                    menu.Close();
                }
                host.TogglePanel();
                var panel = host.Panel!;
                Capture(panel, lang + "-tray-idle");
                That(panel.Title == (en ? "Guard status" : "守护状态"), "localized tray title");
                host.Open(0);
                var main = host.Settings!;
                That(main.Title == (en ? "Skydive Guard for WeChat" : "Skydive 微信守护"), "localized name");
                Capture(main, lang + "-overview-idle");
                Click(main, "Preview");
                That(host.CurrentReminder?.PreviewOnly == true, "preview is local");
                var preview = host.CurrentReminder!;
                Capture(preview, lang + "-preview");
                Click(preview, "Dismiss");
                That(host.CurrentReminder == null, "close preview");
                var chat = new AppInstance(123, 500, "Weixin.exe", true);
                var controller = new AppInstance(124, 900, "Skydive.exe", true);
                scenario = scenario with { Chats = new[] { chat }, HostSeen = true };
                Wait(() => model.Snapshot.Chats.Length == 1);
                That(host.CurrentReminder == null, "generic host cannot trigger Skydive action");
                scenario = scenario with { Controllers = new[] { controller } };
                Wait(() => host.CurrentReminder != null);
                var prompt = host.CurrentReminder!;
                That(!prompt.ShowActivated && !prompt.IsActive && !prompt.ShowInTaskbar &&
                    (GetWindowLongW(new WindowInteropHelper(prompt).Handle, -20) & 0x08000000) != 0,
                    "native WS_EX_NOACTIVATE reminder");
                Capture(prompt, lang + "-reminder");
                Capture(main, lang + "-overview");
                Click(prompt, "Dismiss");
                host.TogglePanel();
                Capture(panel, lang + "-tray");
                Click(panel, "Privacy");
                That(model.Options.Mask, "mask in tray");
                Capture(panel, lang + "-masked");
                host.Open(0);
                Click(main, "Preview");
                var masked = host.CurrentReminder!;
                Capture(masked, lang + "-masked-reminder");
                That(Find(masked, "CopyInstruction") == null && !masked.Title.Contains("Skydive"),
                     "masked reminder hides names and copy action");
                Click(masked, "Dismiss");
                Click(main, "ModeObserve");
                That(model.Options.Mode == GuardMode.Observe, "observe");
                host.Open(3);
                Click(main, "Mask");
                Click(main, "Sound");
                Click(main, "Mute");
                That(!model.Options.Mask && model.Options.Chime && model.IsMuted, "preference actions");
                Capture(main, lang + "-settings");
                Click(main, "Login");
                That(shortcut.State() == StartupState.On, "turn on shortcut in test folder");
                Click(main, "Login");
                That(shortcut.State() == StartupState.Off, "turn off shortcut in test folder");
                host.Open(1);
                Capture(main, lang + "-empty-rules");
                var rule = AppRule.Executable("CN=Example Publisher, O=Example", "Example Chat", "Weixin.exe");
                That(model.Save(model.Options with { Rules = new[] { rule } }), "add synthetic policy");
                string path = Path.Combine(folder, "config.toml");
                File.WriteAllText(path, WindowsPolicy.Generate(new[] { rule with { Deny = false } }, false));
                var check = model.ReviewFile(path);
                Wait(() => check.IsCompleted);
                check.GetAwaiter().GetResult();
                That(model.Review?.Matches == false, "conflict detected");
                Capture(main, lang + "-rules");
                host.Open(2);
                Capture(main, lang + "-activity");
                host.Open(0);
                var pair = new PairBinding(new(@"C:\Test\Weixin.exe", "CN=Example", "Chat", chat.Name, new string('A', 64)),
                    new(@"C:\Test\Skydive.exe", "CN=Example", "App", controller.Name, new string('B', 64)));
                That(model.Save(model.Options with { Mode = GuardMode.AutoQuit, Binding = pair }), "synthetic opt-in");
                Wait(() => model.Status == GuardStatus.Rejected);
                host.CurrentReminder?.Close();
                That(model.HasWarning, "unresolved quit remains on screen");
                Theme.Palette(true, false);
                Capture(main, lang + "-auto-dark");
                main.Width = main.MinWidth;
                main.Height = main.MinHeight;
                Capture(main, lang + "-compact", 2.0);
                Theme.Palette(false, true);
                Capture(main, lang + "-contrast");
                main.Close();
                That(!main.IsVisible && host.TrayVisible, "closing settings keeps tray");
                host.Open(0);
                That(host.Settings == main && main.IsVisible, "reopen uses same window");
                host.Dispose();
                That(!main.IsVisible, "shutdown closes owned windows");
            }
            finally { Directory.Delete(folder, true); }
        }
    }
}
