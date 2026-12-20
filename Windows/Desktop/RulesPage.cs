using System;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using Microsoft.Win32;
using static Guard.Theme;
using static Guard.Ui;

namespace Guard;

internal sealed partial class ManagerWindow : Window
{
    private string? packageDraft;
    private int draftStart, draftLength;
    private bool focusDraft, inspectingRule;
    private AppRule? signedDraft;
    private int ruleOffset;
    private const int RulesPerPage = 4;

    private FrameworkElement RulesPage()
    {
        var options = model.Options;
        var rules = options.Rules;
        bool empty = rules.Length == 0;
        var choose = Btn(inspectingRule ? T("正在核验…", "Verifying…") : T("选择 EXE…", "Choose EXE…"),
            SelectSignedRule, empty ? "Primary" : "").Id("AddExe");
        var store = Btn(T("输入商店应用 ID", "Enter AUMID"), () =>
        {
            packageDraft = "";
            draftStart = draftLength = 0;
            focusDraft = true;
            RefreshPage();
        }).Id("AddAumid");
        bool editing = packageDraft != null || signedDraft != null;
        choose.IsEnabled = store.IsEnabled = !editing && !inspectingRule && !model.Damaged &&
            rules.Length < WindowsPolicy.MaxRules;

        var count = Small(rules.Length + " / " + WindowsPolicy.MaxRules);
        AutomationProperties.SetName(count, T("已添加的规则数", "Number of rules") + " " + count.Text);
        var content = Stack(
            Text(T("访问规则", "Access rules"), 24, "Ink", true),
            Small(T("生成 Computer Use 规则后，请自行合并到 config.toml。Skydive 是否执行规则仍需验证。",
                "Merge these Computer Use rules into config.toml manually. Test Skydive separately.")).Space(5, 16),
            Row(Inline(choose.Space(right: 8), store), count).Space(bottom: 9));
        if (model.Damaged) content.Children.Add(Small(Words.Detail(model), "Warn").Space(bottom: 10));
        if (editing) content.Children.Add(RuleEditor().Space(bottom: 9));

        var list = Stack();
        if (empty && !editing)
        {
            list.Children.Add(Row(Glyph("rules", 22, "Muted").Space(right: 13),
                Copy(T("尚未添加应用", "No apps added"),
                    T("选择已签名的 WeChat.exe 或 Weixin.exe。商店版请使用注册的 AUMID。",
                      "Choose a signed WeChat.exe or Weixin.exe. For a Store app, use its registered AUMID.")),
                true).Space(15, 15, 15, 15));
        }
        if (!empty) AddRuleRows(list, rules);
        if (list.Children.Count > 0) list.Children.Add(Divider(14));
        var strict = Switch(T("严格模式", "Strict mode"),
            T("默认拒绝未列出的应用。至少保留一个允许项。",
              "Deny unlisted apps by default. Keep at least one allow rule."),
            options.Strict, ChangeStrictMode).Id("StrictMode");
        strict.IsEnabled = !model.Damaged;
        list.Children.Add(strict);
        content.Children.Add(Surface(list));
        content.Children.Add(FileActions(empty).Space(18));
        return content;
    }

    private void AddRuleRows(StackPanel list, AppRule[] rules)
    {
        // Keep file differences easy to find, while edits target the original index.
        var rows = rules.Select((rule, index) => new
        {
            Rule = rule, Index = index, Result = model.Review?.Findings[index].Status
        }).OrderBy(x => x.Result switch
        {
            RuleStatus.Opposite => 0, RuleStatus.Ambiguous => 1, RuleStatus.Missing => 2, _ => 3
        }).ToArray();
        ruleOffset = Math.Min(ruleOffset, (rows.Length - 1) / RulesPerPage * RulesPerPage);
        foreach (var item in rows.Skip(ruleOffset).Take(RulesPerPage))
        {
            if (list.Children.Count > 0) list.Children.Add(Divider(14));
            var rule = item.Rule;
            string title = rule.IsPackaged ? rule.Aumid : rule.Product;
            string detail = rule.IsPackaged ? T("商店应用 · AUMID", "Store app · AUMID") :
                (rule.Binary.Length == 0 ? T("所有程序文件", "All binaries") : rule.Binary) + "  ·  " + rule.Publisher;
            var name = Text(title, 14, "Ink", true);
            var identity = Small(detail).Space(2);
            foreach (var text in new[] { name, identity })
            {
                text.TextWrapping = TextWrapping.NoWrap;
                text.TextTrimming = TextTrimming.CharacterEllipsis;
                text.ToolTip = text.Text;
            }
            var label = Stack(name, identity);
            if (item.Result is RuleStatus status)
            {
                string finding = status switch
                {
                    RuleStatus.Match => T("文件一致", "File matches"),
                    RuleStatus.Missing => T("文件缺少此项", "Missing from file"),
                    RuleStatus.Opposite => rule.Deny ? T("文件中为允许", "File says allow") : T("文件中为拒绝", "File says deny"),
                    _ => T("请核对身份、规则范围或已保存的审批", "Check identity, scope or saved approvals")
                };
                label.Children.Add(Small(finding, status == RuleStatus.Match ? "Accent" : "Warn").Space(2));
            }
            var edit = Symbol("edit", T("更改访问决定", "Change decision") + " · " + title,
                () => ModifyRule(rule, false)).Id("EditRule" + item.Index);
            string decision = rule.Deny ? T("拒绝", "Deny") : T("允许", "Allow");
            edit.Content = Inline(Text(decision, 13, "Ink", true).Space(right: 7), Glyph("edit", 15, "Muted"));
            AutomationProperties.SetName(edit, title + " · " + decision + " · " + T("更改", "Change"));
            AutomationProperties.SetHelpText(edit, detail);
            var remove = Symbol("trash", T("移除规则", "Remove rule") + " · " + title,
                () => ModifyRule(rule, true)).Id("RemoveRule" + item.Index);
            list.Children.Add(Row(label.Space(right: 10), Inline(edit, remove)).Space(10, 10, 14, 7));
        }
        if (rows.Length <= RulesPerPage) return;
        list.Children.Add(Divider(14));
        var previous = Btn(T("上一页", "Previous"), () => TurnRules(-1), "Link").Id("PrevRules");
        var next = Btn(T("下一页", "Next"), () => TurnRules(1), "Link").Id("NextRules");
        previous.IsEnabled = ruleOffset > 0;
        next.IsEnabled = ruleOffset + RulesPerPage < rows.Length;
        var range = Small((ruleOffset + 1) + "–" + Math.Min(ruleOffset + RulesPerPage, rows.Length) + " / " + rows.Length);
        list.Children.Add(Row(range, Inline(previous, next)).Space(2, 2, 14, 7));
    }

    private void TurnRules(int direction)
    {
        ruleOffset = Math.Max(0, ruleOffset + direction * RulesPerPage);
        RefreshPage();
    }

    private FrameworkElement RuleEditor()
    {
        var form = Stack();
        if (packageDraft != null)
        {
            var input = new TextBox { Text = packageDraft, MaxLength = 1024 }.Id("AumidInput");
            input.Select(draftStart, draftLength);
            var heading = T("应用用户模型 ID (AUMID)", "Application User Model ID (AUMID)");
            AutomationProperties.SetName(input, heading);
            var hint = Small(T("输入完整的“包系列名称!应用 ID”，保留大小写。", "Enter PackageFamilyName!AppId with exact capitalization."));
            AutomationProperties.SetHelpText(input, hint.Text);
            form.Children.Add(Text(heading, 14, "Ink", true));
            form.Children.Add(input.Space(7, 4));
            form.Children.Add(hint);
            input.TextChanged += (_, _) => packageDraft = input.Text;
            input.SelectionChanged += (_, _) =>
            {
                if (!input.IsKeyboardFocusWithin) return;
                draftStart = input.SelectionStart;
                draftLength = input.SelectionLength;
            };
            input.KeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter) return;
                e.Handled = true;
                AddDraft(true);
            };
            if (focusDraft)
            {
                focusDraft = false;
                input.Loaded += (_, _) => { if (IsActive && input.IsVisible) input.Focus(); };
            }
        }
        else if (signedDraft is AppRule signed)
        {
            form.Children.Add(Copy(signed.Product, signed.Binary.Length == 0
                ? signed.Publisher : signed.Binary + "\n" + signed.Publisher));
            if (signed.Binary == "") form.Children.Add(Small(BroadRuleWarning, "Warn").Space(6));
        }
        var deny = Btn(T("拒绝访问", "Deny"), () => AddDraft(true), "Primary")
            .Id(packageDraft == null ? "SaveExe" : "SaveAumid");
        var allow = Btn(T("允许访问…", "Allow…"), () => AddDraft(false)).Id("SetAllow");
        var cancel = Btn(T("取消", "Cancel"), () => { ResetRuleDraft(); RefreshPage(); }, "Flat").Id("CancelRule");
        form.Children.Add(Row(Inline(deny.Space(right: 8), allow), cancel).Space(10));
        return Surface(form, 14);
    }

    private void ResetRuleDraft()
    {
        packageDraft = null;
        signedDraft = null;
        focusDraft = false;
    }

    private string? ChooseRuleFile(bool exe)
    {
        if (InDialog || closed) return null;
        dialogOpen = true;
        try
        {
            var picker = new OpenFileDialog
            {
                Title = exe ? T("选择已签名的桌面应用", "Choose a signed desktop app")
                    : T("选择客户端使用的配置文件", "Select the configuration file used by the client"),
                Filter = exe ? T("程序文件 (*.exe)|*.exe", "Applications (*.exe)|*.exe") : "TOML (*.toml)|*.toml",
                CheckFileExists = true, DereferenceLinks = false, RestoreDirectory = true
            };
            if (!exe) picker.FileName = "config.toml";
            // Suggest the existing chat binding only. Read and verify the actual
            // selection afresh before using any identity fields in a new rule.
            if (exe && model.Options.Rules.Length == 0 && model.Options.Binding?.Chat is VerifiedFile chatFile)
            {
                picker.InitialDirectory = System.IO.Path.GetDirectoryName(chatFile.Path);
                picker.FileName = chatFile.FileName;
            }
            return picker.ShowDialog(this) == true ? picker.FileName : null;
        }
        catch (Exception e) when (GuardSession.DataError(e) || e is InvalidOperationException)
        {
            Failure();
            return null;
        }
        finally { dialogOpen = false; if (pending) RefreshPage(); }
    }

    private async void SelectSignedRule()
    {
        if (inspectingRule || ChooseRuleFile(true) is not string path) return;
        inspectingRule = true;
        RefreshPage();
        VerifiedFile? verified;
        try { verified = await Task.Run(() => WindowsApps.InspectForRule(path)); }
        catch (Exception e) when (GuardSession.DataError(e) || e is InvalidOperationException) { verified = null; }
        finally { inspectingRule = false; }
        if (closed || !IsVisible || CurrentPage != 1) return;
        var candidate = verified == null ? null : AppRule.FromFile(verified);
        if (candidate is not { Valid: true })
        {
            model.Add(Event.BindingFailed);
            Notify(T("无法确认签名或版本信息。商店应用请改用 AUMID。",
                     "Signature or version information unavailable. For a Store app, use its AUMID."), true);
        }
        else signedDraft = candidate;
        RefreshPage();
    }

    private static string BroadRuleWarning => T("签名中没有原始文件名。这条规则会覆盖同一发布者和产品名下的所有程序文件。",
        "No signed OriginalFilename. This rule covers all binaries with this publisher and product name.");

    private static string RuleIdentity(AppRule rule) => rule.IsPackaged ? rule.Aumid
        : rule.Product + "\n" + (rule.Binary == "" ? T("所有程序文件", "All binaries") : rule.Binary) +
          "\n" + rule.Publisher;

    private bool ValidateChange(AppRule[] rules, bool strict)
    {
        if (rules.Length == 0 && !strict) return true;
        var error = WindowsPolicy.Validate(rules, strict);
        if (error == PolicyError.None) return true;
        Notify(Words.Rule(error), true);
        return false;
    }

    private bool ConfirmAllow(AppRule rule) => Confirm(T("将此应用列为允许项？", "Allow this app?"),
        RuleIdentity(rule) + "\n\n" + T("合并配置后，此应用可继续进入审批流程。其他限制仍然有效。",
            "Once merged, this app can proceed to normal approval. Other restrictions still apply."),
        T("添加允许项", "Allow"));

    private bool SaveRules(Preferences original, AppRule[] rules, bool strict)
    {
        // A modal confirmation pumps the dispatcher. Do not overwrite a newer
        // policy or restore stale monitoring settings after confirmation.
        var current = model.Options;
        if (current.Strict != original.Strict || !current.Rules.SequenceEqual(original.Rules))
        {
            RefreshPage();
            Notify(T("规则已变更，请核对后重试。", "Rules changed. Review and try again."), true);
            return false;
        }
        return Save(current with { Rules = rules, Strict = strict });
    }

    private void AddDraft(bool deny)
    {
        var candidate = packageDraft == null ? signedDraft : AppRule.Packaged(packageDraft.Trim());
        if (candidate == null) return;
        var rule = candidate with { Deny = deny };
        if (!rule.Valid)
        {
            Notify(T("请输入完整的 AUMID，包含一个 !，不超过 128 个字符。",
                     "Enter a full AUMID with one ! and no more than 128 characters."), true);
            return;
        }
        var options = model.Options;
        var next = new[] { rule }.Concat(options.Rules).ToArray();
        if (!ValidateChange(next, options.Strict) || (!deny && !ConfirmAllow(rule))) return;
        if (deny && !rule.IsPackaged && rule.Binary == "" &&
            !Confirm(T("拒绝整个产品？", "Deny the entire product?"), RuleIdentity(rule) + "\n\n" +
                BroadRuleWarning, T("拒绝访问", "Deny"))) return;
        if (!SaveRules(options, next, options.Strict)) return;
        ruleOffset = 0;
        ResetRuleDraft();
        Notify(T("已添加本地规则。配置文件没有改动。", "Local rule added. The configuration file is unchanged."));
    }

    private void ModifyRule(AppRule rule, bool remove)
    {
        var options = model.Options;
        if (!options.Rules.Contains(rule)) return;
        var next = remove ? options.Rules.Where(r => r != rule).ToArray()
            : options.Rules.Select(r => r == rule ? r with { Deny = !r.Deny } : r).ToArray();
        if (!ValidateChange(next, options.Strict)) return;
        string removal = rule.Deny && !options.Strict
            ? T("今后的片段不再拒绝此应用，它可能重新进入审批流程。已有文件不会改动。",
                "Future snippets will drop this denial. The app may proceed to approval. Existing files are unchanged.")
            : T("新的配置片段将不再包含这条规则。已有文件不会改动。",
                "Future snippets will omit this rule. Existing files will remain unchanged.");
        bool confirmed = remove ? Confirm(T("移除此规则？", "Remove this rule?"),
            RuleIdentity(rule) + "\n\n" + removal, T("移除", "Remove"))
            : rule.Deny ? ConfirmAllow(rule)
            : Confirm(T("改为拒绝访问？", "Change to deny?"), RuleIdentity(rule), T("拒绝访问", "Deny"));
        if (confirmed && SaveRules(options, next, options.Strict))
            Notify(T("本地规则已更新。请重新核对配置。", "Local rules updated. Check your configuration again."));
    }

    private void ChangeStrictMode(bool strict)
    {
        var options = model.Options;
        if (!ValidateChange(options.Rules, strict) || !Confirm(
            strict ? T("开启严格模式？", "Turn on strict mode?") : T("关闭严格模式？", "Turn off strict mode?"),
            strict ? T("合并后，Computer Use 默认拒绝所有未列出的原生应用，也会影响其他平台。",
                       "Once merged, Computer Use denies unlisted native apps by default across platforms.")
                : T("新片段不再设置默认拒绝。请单独检查已有配置中的 default_app_access。",
                    "The new snippet omits the default deny setting. Check default_app_access in the existing file."),
            strict ? T("开启", "Turn on") : T("关闭", "Turn off")))
        {
            RefreshPage();
            return;
        }
        SaveRules(options, options.Rules, strict);
    }

    private FrameworkElement FileActions(bool empty)
    {
        var check = Btn(T("核对文件…", "Check file…"), async () =>
        {
            if (ChooseRuleFile(false) is not string path) return;
            ruleOffset = 0;
            await model.ReviewFile(path);
        }, empty ? "" : "Primary").Id("ReviewFile");
        var preview = Btn(T("查看片段", "View snippet"), () => Snippet(LocalSnippet())).Id("ShowSnippet");
        var copy = Btn(T("复制片段", "Copy snippet"), CopyRules).Id("CopySnippet");
        check.IsEnabled = !empty && model.Phase != ReviewPhase.Checking;
        preview.IsEnabled = copy.IsEnabled = !empty;
        var problem = model.Phase is ReviewPhase.Failed or ReviewPhase.Invalidated || model.Review is { Matches: false };
        var status = Small(Words.Review(model), problem ? "Warn" : "Muted").Id("ReviewStatus");
        AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
        var section = Stack(Row(Text("config.toml", 15, "Ink", true), status),
            Inline(check.Space(right: 8), preview.Space(right: 8), copy).Space(9, 7));
        if (model.Review is PolicyReview report)
        {
            if (report.DefaultMismatch)
                section.Children.Add(Small(T("默认访问范围不同，请检查 default_app_access。",
                    "Check default_app_access. The default access differs."), "Warn"));
            if (report.ExtraAllows > 0)
                section.Children.Add(Small(T($"文件中另有 {report.ExtraAllows} 个允许项。",
                    $"The file contains {report.ExtraAllows} additional allow entries."), "Warn"));
        }
        string note = model.Phase switch
        {
            ReviewPhase.Failed => T("请检查文件格式与权限。仅支持 1 MiB 以内的本机 UTF-8 TOML 文件。",
                "Check format and permissions. Choose a local UTF-8 TOML file up to 1 MiB."),
            ReviewPhase.Invalidated => T("文件已变更或上次结果已到期，请重新选择。",
                "The file changed or the previous check expired. Select it again."),
            ReviewPhase.Ready => T("只核对所选文件的内容，无法确认客户端是否已加载。",
                "This check cannot confirm that the client loaded the selected file."),
            _ => T("只读核对。文件变更或 10 分钟后，结果失效。",
                "Read-only check. Results expire after a file change or 10 minutes.")
        };
        section.Children.Add(Small(note, model.Phase == ReviewPhase.Failed ? "Warn" : "Muted"));
        return section;
    }

    private string LocalSnippet() => WindowsPolicy.Generate(model.Options.Rules, model.Options.Strict);

    private void CopyRules()
    {
        if (ToClipboard(LocalSnippet()))
            Notify(T("已复制本地规则，剪贴板可能同步到其他设备。",
                     "Local rules copied. Your clipboard may sync across devices."));
        else
        {
            model.Add(Event.ClipboardError);
            Notify(T("无法复制，请稍后重试。", "Clipboard unavailable. Try again."), true);
        }
    }
}
