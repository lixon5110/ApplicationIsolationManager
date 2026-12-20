using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using Microsoft.Win32;
using static Guard.Theme;
using static Guard.Ui;

namespace Guard;

internal sealed partial class ManagerWindow
{
    private FrameworkElement OptionsPage()
    {
        var p = model.Options;
        var start = startup.State();
        var root = Stack(Text(T("偏好设置", "Settings"), 24, "Ink", true));
        if (model.MaskSessionOnly) root.Children.Add(Small(Words.TemporaryMask, "Warn").Space(10));
        if (model.Damaged)
        {
            var repair = Btn(T("重置", "Reset"), () =>
            {
                if (Confirm(T("重置本机设置？", "Reset local settings?"),
                    T("损坏的设置文件会被替换。请先在本地备份原文件。自动退出将关闭。",
                      "The damaged settings file will be replaced. Back it up first. Auto Quit will stay off."),
                    T("确认重置", "Reset")) && !model.Save(Preferences.Default, reset: true)) Failure();
            });
            root.Children.Add(Surface(Row(Small(Words.Detail(model), "Warn"), repair), 13, "WarnWash").Space(10));
        }
        string startupDescription = start switch
        {
            StartupState.Other => T("存在另一份同名快捷方式。请先在原副本中关闭该选项。",
                "An existing shortcut belongs to another copy. Turn it off in that copy first."),
            StartupState.Unavailable => T("无法访问当前用户的启动文件夹。", "The user Startup folder is unavailable."),
            _ => T("登录后仅在托盘运行。仍受系统的启动应用设置影响。",
                   "Start in the tray. Windows Startup Apps settings still apply.")
        };
        var login = Switch(T("登录时启动", "Open at sign-in"), startupDescription, start == StartupState.On, yes =>
        {
            if (!startup.Set(yes)) Notify(T("无法更新启动快捷方式。", "Cannot update the startup shortcut."), true);
            else model.Add(Event.Startup);
            RefreshPage();
        }).Id("Login");
        login.IsEnabled = start == StartupState.On || start == StartupState.Off;
        var sound = Switch(T("同时运行时播放提示音", "Play a sound on overlap"),
            T("每轮一次，和弹窗开关相互独立。", "Once per overlap, independent of reminders."), p.Chime,
            yes => Save(model.Options with { Chime = yes })).Id("Sound");
        var mask = Switch(T("遮挡托盘与提醒中的名称", "Mask names in tray and reminders"),
            T("同时隐藏复制入口。管理窗口和配置片段仍会显示应用信息。",
                "Also hides the copy action. This window and snippets still show application identities."),
            p.Mask, yes => Save(model.Options with { Mask = yes })).Id("Mask");
        var switches = Stack(login, Divider(14), sound);
        if (p.Chime)
        {
            var mute = Btn(model.IsMuted ? T("恢复提示音", "Resume sound") : T("静音 15 分钟", "Mute for 15 minutes"),
                () => model.Mute(!model.IsMuted), "Link").Id("Mute");
            mute.HorizontalAlignment = HorizontalAlignment.Right;
            switches.Children.Add(mute.Space(0, 5, 0, 7));
        }
        switches.Children.Add(Divider(14));
        switches.Children.Add(Switch(T("微信与 ChatGPT 或 Codex 同时运行时也提醒",
            "Include ChatGPT and Codex in reminders"),
            T("仅弹窗模式生效。无法判断内置 Skydive 是否开启，可能误报。不会关闭宿主。",
                "Only in reminder mode. Built-in Skydive may be inactive. Hosts are never closed."),
            p.HostReminders, yes => Save(model.Options with { HostReminders = yes })).Id("HostReminders"));
        switches.Children.Add(Divider(14));
        switches.Children.Add(mask);
        root.Children.Add(Surface(switches).Space(15));
        root.Children.Add(H2(T("语言", "Language")));
        var language = new Grid();
        string[] names = { T("跟随系统", "System"), "简体中文", "English" };
        string[] ids = { "system", "zh", "en" };
        for (int i = 0; i < names.Length; i++)
        {
            language.ColumnDefinitions.Add(new ColumnDefinition());
            string lang = ids[i];
            var choice = Choice("language", names[i], "", p.Language == lang, () =>
            {
                if (model.Options.Language != lang) Save(model.Options with { Language = lang });
            }).Id("Language" + lang);
            Grid.SetColumn(choice, i);
            language.Children.Add(choice);
        }
        root.Children.Add(Surface(language));
        root.Children.Add(H2(T("规则备份", "Rule backups")));
        var buttons = new WrapPanel();
        buttons.Children.Add(Btn(T("备份…", "Back up…"), Backup).Id("Backup").Space(0, 4, 0, 8));
        buttons.Children.Add(Btn(T("恢复…", "Restore…"), Restore).Id("Restore").Space(0, 4, 0, 8));
        if (model.CanUndo)
            buttons.Children.Add(Btn(T("撤销恢复", "Undo restore"), () => { if (!model.UndoRestore()) Failure(); },
                "Link").Id("UndoRestore"));
        root.Children.Add(Surface(Stack(Small(T("仅保存名单和严格模式。备份文件不包含路径、退出授权、日志或启动设置。",
            "Back up rules and strict mode. Excludes paths, quit consent, activity and startup settings.")).Space(0, 10), buttons), 14));
        return root;
    }

    private void Export(string title, string name, byte[] bytes, string filter)
    {
        if (dialogOpen) return;
        var save = new SaveFileDialog
        {
            Title = title, FileName = name, Filter = filter,
            CheckPathExists = true, OverwritePrompt = false, RestoreDirectory = true,
            AddExtension = true, DereferenceLinks = false, CreatePrompt = false
        };
        dialogOpen = true;
        try
        {
            if (save.ShowDialog(this) != true) return;
            if (!Names.IsLocalPath(save.FileName)) throw new InvalidDataException();
            LocalFiles.Create(save.FileName, bytes);
            if (name.EndsWith(".xml", StringComparison.Ordinal)) model.Add(Event.Backup);
            Notify(T("已保存到所选位置。", "Saved to the selected location."));
        }
        catch (Exception e) when (GuardSession.DataError(e)) { Failure(); }
        finally { dialogOpen = false; if (pending) RefreshPage(); }
    }

    private void Backup()
    {
        try
        {
            Export(T("备份规则", "Back up rules"), "GuardRules-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + ".xml",
                PreferenceCodec.Encode(model.Options, true), "XML|*.xml");
        }
        catch (Exception e) when (GuardSession.DataError(e)) { Failure(); }
    }

    private void Restore()
    {
        if (dialogOpen) return;
        var select = new OpenFileDialog
        {
            Title = T("打开规则备份", "Open rule backup"), RestoreDirectory = true,
            DereferenceLinks = false, CheckFileExists = true, Filter = "XML|*.xml"
        };
        dialogOpen = true;
        try
        {
            if (select.ShowDialog(this) != true) return;
            var prior = model.Options;
            Preferences next;
            using (var input = LocalDocument.Open(select.FileName, ".xml", PreferenceCodec.Limit)
                ?? throw new InvalidDataException())
                next = PreferenceCodec.Decode(LocalFiles.Read(input, PreferenceCodec.Limit), true);
            var removed = prior.Rules.Except(next.Rules).ToArray();
            var added = next.Rules.Except(prior.Rules).ToArray();
            if (removed.Length == 0 && added.Length == 0 && prior.Strict == next.Strict)
            {
                Notify(T("这份备份与当前规则相同。", "This backup matches the current rules."));
                return;
            }
            string Label(AppRule r) => (r.Deny ? "deny  " : "allow  ") +
                (r.IsPackaged ? r.Aumid : r.Product + "  " + r.Binary + "\n    " + r.Publisher);
            var changes = string.Join("\n", removed.Select(r => "−  " + Label(r))
                .Concat(added.Select(r => "+  " + Label(r))));
            var scope = T("未列出的应用", "Unlisted apps") + "   " +
                (prior.Strict ? "deny" : T("沿用原设置", "inherit")) + "  →  " +
                (next.Strict ? "deny" : T("沿用原设置", "inherit"));
            var warning = T("恢复会替换本地规则。请检查移除的拒绝项和新增的允许项。不会修改客户端配置或自动退出授权。",
                "This replaces local rules. Check removed denials and new approvals. Client configuration and Auto Quit consent stay unchanged.");
            if (!Confirm(T("核对备份差异", "Review changes"), warning + "\n\n" + scope + "\n\n" + changes,
                        T("替换规则", "Replace rules"))) return;
            if (!model.Restore(next)) Failure();
            else Notify(T("规则已恢复。下次编辑或退出前可撤销。", "Rules restored. Undo before editing rules or quitting."));
        }
        catch (Exception e) when (GuardSession.DataError(e))
        {
            model.Add(Event.FileError);
            Notify(T("无法读取备份。原有规则已保留。", "Invalid backup. Existing rules kept."), true);
        }
        finally { dialogOpen = false; if (pending) RefreshPage(); }
    }

    private FrameworkElement JournalPage()
    {
        var save = Btn(T("导出…", "Export…"), () =>
        {
            var lines = model.Entries.Select(entry =>
                entry.At.UtcDateTime.ToString("O", CultureInfo.InvariantCulture) + "," + entry.Kind);
            var data = Encoding.UTF8.GetBytes("UTC,Event\r\n" + string.Join("\r\n", lines) + "\r\n");
            Export(T("导出事件", "Export events"), "GuardEvents-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + ".csv",
                data, "CSV|*.csv");
        }).Id("Export");
        var remove = Btn(T("清空", "Clear"), () =>
        {
            if (Confirm(T("清空事件记录？", "Clear activity?"),
                T("只会删除本次运行的记录，应用规则不会改变。", "This clears this session’s events and preserves your rules."),
                T("清空", "Clear"))) model.ClearLog();
        }, "Flat").Id("Clear");
        save.IsEnabled = remove.IsEnabled = model.Entries.Count > 0;
        var root = Stack(Row(Text(T("事件记录", "Activity"), 24, "Ink", true), Inline(save, remove.Space(left: 5))),
            Small(T("仅保留最近 100 条记录。退出后清空。导出文件中只有 UTC 时间和事件类型。",
                "The last 100 events clear on quit. Exports include UTC time and event type only.")).Space(4, 16));
        if (model.Entries.Count == 0)
            root.Children.Add(Surface(Small(T("本次运行暂无记录。", "No events in this session.")), 16));
        else
        {
            var list = new StackPanel();
            foreach (var entry in model.Entries)
            {
                if (list.Children.Count != 0) list.Children.Add(Divider(14));
                var text = Text(Words.Log(entry.Kind), 13.5,
                    entry.Kind is Event.Timeout or Event.Rejected or Event.FileError or Event.ScanError or
                    Event.CheckManually or Event.BindingFailed or Event.BadSettings or Event.SaveError ? "Warn" : "Ink");
                var time = Small(entry.At.ToLocalTime().ToString("HH:mm:ss", CultureInfo.InvariantCulture));
                time.Width = 83;
                time.ToolTip = entry.At.ToLocalTime().ToString("G");
                list.Children.Add(Row(time, text, true).Space(10, 10, 14, 14));
            }
            root.Children.Add(Surface(list));
        }
        return root;
    }
}
