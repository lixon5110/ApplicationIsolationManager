using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Automation;
using Microsoft.Win32;
using static Guard.Theme;
using static Guard.Ui;

namespace Guard;

internal sealed partial class ManagerWindow
{
    private bool Confirm(string heading, string detail, string action)
        => Sheet(heading, detail, action, false);

    private void Snippet(string text) => Sheet(T("配置片段", "Configuration snippet"), text, "", true);

    private bool Sheet(string heading, string detail, string action, bool snippet)
    {
        if (closed) return false;
        var dialog = new Window
        {
            Title = heading, Width = Math.Min(538, ActualWidth - 18), Owner = this,
            SizeToContent = SizeToContent.Height, MaxHeight = Math.Max(330, SystemParameters.WorkArea.Height - 42)
        };
        WindowDefaults(dialog);
        dialog.ResizeMode = ResizeMode.NoResize;
        dialog.WindowStartupLocation = WindowStartupLocation.CenterOwner;
        bool yes = false;
        var bar = TitleBar(heading, dialog.Close);
        FrameworkElement area;
        if (snippet)
        {
            var text = new TextBox
            {
                Text = detail, IsReadOnly = true, FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                FontSize = 13, TextWrapping = TextWrapping.NoWrap, AcceptsReturn = true,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                Height = Math.Min(290, SystemParameters.WorkArea.Height * .36)
            }.Id("Snippet");
            AutomationProperties.SetName(text, heading);
            area = Stack(text, Small(T("先备份，再手动合并到 config.toml。请避免重复的表头和冲突项。剪贴板可能跨设备同步。",
                "Back up config.toml first. Merge by hand. Avoid duplicate tables or conflicting decisions. Clipboard contents may sync to other devices.")).Space(10));
        }
        else
        {
            var s = Scroll(Text(detail, 14));
            s.MaxHeight = Math.Min(340, SystemParameters.WorkArea.Height * .48);
            area = s;
        }
        var actions = Inline();
        actions.HorizontalAlignment = HorizontalAlignment.Right;
        var cancel = Btn(snippet ? T("关闭", "Close") : T("取消", "Cancel"), dialog.Close).Id("Cancel");
        cancel.IsCancel = true;
        actions.Children.Add(cancel);
        if (snippet)
        {
            var copy = Btn(T("复制片段", "Copy snippet"), () =>
            {
                var ok = ToClipboard(detail);
                if (!ok) model.Add(Event.ClipboardError);
                dialog.Close();
                Notify(ok ? T("片段已复制。", "Snippet copied.") : T("剪贴板不可用。", "Clipboard unavailable."), !ok);
            }, "Primary").Id("CopySnippet");
            actions.Children.Add(copy.Space(left: 8));
        }
        else
        {
            var proceed = Btn(action, () => { yes = true; dialog.Close(); }, "Primary").Id("Proceed");
            actions.Children.Add(proceed.Space(left: 8));
        }
        dialog.Content = Surface(Stack(bar, area.Space(9, 16, 19, 19), actions.Space(0, 17, 19, 19)), color: "Canvas");
        dialog.Loaded += (_, _) => cancel.Focus();
        bool before = dialogOpen;
        dialogOpen = true;
        try { dialog.ShowDialog(); }
        finally
        {
            dialogOpen = before;
            if (!dialogOpen && pending) RefreshPage();
        }
        return yes;
    }

    private void ChangeMode(GuardMode mode)
    {
        if (dialogOpen || model.Options.Mode == mode) return;
        if (mode == GuardMode.AutoQuit) { BindApps(); return; }
        if (model.Options.Binding != null && !Confirm(T("关闭自动退出？", "Turn off Auto Quit?"),
            T("这会清除两款应用的绑定，不再发出新的退出请求。已发出的请求无法撤回。",
              "Both bindings will be removed. No new requests will be made. A previous quit request cannot be recalled."),
            T("关闭并解除绑定", "Remove binding")))
        {
            RefreshPage();
            return;
        }
        Save(model.Options with { Mode = mode, Binding = null });
    }

    private string BindingInfo(PairBinding pair)
    {
        static string Description(VerifiedFile app) => app.Product + "   ·   " + app.OriginalName +
            "\n" + app.Path + "\n" + app.Publisher;
        return T("微信", "WeChat") + "\n" + Description(pair.Chat) + "\n\nSkydive\n" + Description(pair.Controller);
    }

    private void ManageBinding()
    {
        if (model.Options.Binding is not { } pair || dialogOpen) return;
        if (Confirm(T("已绑定的应用", "Bound applications"), BindingInfo(pair) + "\n\n" +
            T("更改处理方式可解除绑定。应用更新后如验证失败，请重新选择。",
              "Change the overlap mode to remove this binding. Select again if an update changed either file."),
            T("重新选择", "Select again"))) BindApps();
    }

    private static string HostReminderHelp => T(
        "如果只有 ChatGPT 或 Codex，请选择“弹窗提醒”，再到“偏好设置”开启“微信与 ChatGPT 或 Codex 同时运行时也提醒”。",
        "If you only have ChatGPT or Codex, select Show reminder, then turn on Settings → Include ChatGPT and Codex in reminders.");

    private async Task<VerifiedFile?> Choose(AppRole role)
    {
        bool chat = role == AppRole.Chat;
        var choices = chat ? model.Snapshot.Chats : model.Snapshot.Controllers;
        var visible = choices.Where(i => i.HasWindow).ToArray();
        var one = visible.Length == 1 ? visible[0] : choices.Length == 1 ? choices[0] : null;
        string? suggestion = one != null ? WindowsApps.SuggestPath(one) : null;
        var picker = new OpenFileDialog
        {
            Title = chat ? T("第 1 步 · 选择已安装的微信", "Step 1 · Choose the installed WeChat executable")
                         : T("第 2 步 · 选择独立 Skydive 程序", "Step 2 · Choose a standalone Skydive executable"),
            Filter = chat ? "WeChat.exe, Weixin.exe|WeChat.exe;Weixin.exe|EXE|*.exe" :
                "Skydive.exe, SkydiveHelper.exe|Skydive.exe;SkydiveHelper.exe;Skydive Helper.exe|EXE|*.exe",
            RestoreDirectory = true, CheckFileExists = true, Multiselect = false, DereferenceLinks = false
        };
        if (!string.IsNullOrEmpty(suggestion))
        {
            picker.InitialDirectory = Path.GetDirectoryName(suggestion)!;
            picker.FileName = Path.GetFileName(suggestion);
        }
        if (picker.ShowDialog(this) != true) return null;
        string selected = picker.FileName;
        Notify(T("正在核对本地签名和文件摘要…", "Checking the local signature and file hash…"));
        frame.IsEnabled = false;
        VerifiedFile? identity;
        try { identity = await Task.Run(() => WindowsApps.Inspect(selected, role)); }
        finally { frame.IsEnabled = true; }
        if (closed) return null;
        clear.Stop();
        notice.Visibility = Visibility.Collapsed;
        if (identity != null) return identity;
        model.Add(Event.BindingFailed);
        Notify(chat ? T("无法核验。请选择具有可信签名的本地 WeChat.exe 或 Weixin.exe。",
                        "Select a trusted signed local WeChat.exe or Weixin.exe.")
            : T("请选择具有可信签名的独立 Skydive 或 SkydiveHelper 程序。",
                "Choose a trusted, signed Skydive or SkydiveHelper executable. ") + HostReminderHelp, true);
        return null;
    }

    private async void BindApps()
    {
        if (dialogOpen || closed) return;
        // Revert the visual selection until confirmation is complete.
        RefreshPage();
        if (!Confirm(T("选择两款独立程序", "Select two standalone apps"),
            T("先选择微信，再选择 Skydive.exe 或 SkydiveHelper.exe。请核对签名发布者。工具不会关闭 ChatGPT、Codex 或微信。",
              "Choose WeChat first, then Skydive.exe or SkydiveHelper.exe. Verify both publishers. The guard never closes ChatGPT, Codex or WeChat.") +
              "\n\n" + HostReminderHelp,
            T("选择微信", "Choose WeChat"))) return;
        dialogOpen = true;
        try
        {
            var chatFile = await Choose(AppRole.Chat);
            if (chatFile == null || closed) return;
            var controlFile = await Choose(AppRole.Controller);
            if (controlFile == null || closed) return;
            var pair = new PairBinding(chatFile, controlFile);
            if (!pair.Valid) { Failure(); return; }
            string noticeText = T("确认后，两者同时运行时会立即向所选 Skydive 请求正常退出，可能中断任务。程序可以拒绝或缩到托盘。以下路径、签名信息和文件摘要将保存在本机。",
                "When both apps run together, confirmation can immediately request a normal quit of the selected Skydive. This may interrupt work. It can decline or minimize. Paths, signing identities and file hashes will be stored locally.");
            if (!Confirm(T("允许自动请求退出？", "Enable automatic quit requests?"),
                noticeText + "\n\n" + BindingInfo(pair), T("启用自动退出", "Enable Auto Quit"))) return;
            if (Save(model.Options with { Mode = GuardMode.AutoQuit, Binding = pair }))
                Notify(T("已绑定。应用升级后可能需要重新选择。", "Bound. An app update may require a new selection."));
        }
        catch (Exception e) when (GuardSession.DataError(e)) { Failure(); }
        finally
        {
            dialogOpen = false;
            RefreshPage();
        }
    }
}
