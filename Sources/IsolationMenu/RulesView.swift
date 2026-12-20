import SwiftUI
import IsolationCore

private struct RuleEditor: Identifiable {
    let id = UUID()
    let rule: Rule?
    let initialRole: Role
}

struct RulesView: View {
    @ObservedObject var model: DesktopModel
    @State private var query = ""
    @State private var role: Role?
    @State private var editor: RuleEditor?
    @State private var removing: Rule?

    private var rules: [Rule] {
        model.policy.rules.filter { rule in
            (role == nil || role == rule.role) &&
                (query.isEmpty || rule.id.localizedCaseInsensitiveContains(query) ||
                 name(rule)?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    private func name(_ rule: Rule) -> String? {
        let matched = model.snapshot.matches.first { $0.bundleID == rule.id }?.name
        if let matched, matched != rule.id { return matched }
        return rule.id == Policy.exampleID ? "微信" : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                PageTitle(title: "应用名单", caption: "管理共存提醒和 Computer Use 导出规则。")
                Button {
                    editor = RuleEditor(rule: nil, initialRole: role ?? .deny)
                } label: {
                    Label("添加应用", systemImage: "plus")
                }
                .modifier(ProminentAction())
                .keyboardShortcut("n", modifiers: .command)
            }
            HStack(spacing: 12) {
                SearchBox(label: "搜索名称或 Bundle ID", query: $query)
                Picker("按类别筛选", selection: $role) {
                    Text("全部类别").tag(nil as Role?)
                    ForEach(Role.allCases, id: \.self) { item in
                        Text(item.label).tag(Optional(item))
                    }
                }
                .labelsHidden().frame(width: 120)
                .accessibilityLabel("按规则类别筛选")
            }
            VStack(spacing: 0) {
                HStack {
                    Text("应用与标识符").frame(maxWidth: .infinity, alignment: .leading)
                    Text("类别").frame(width: 110, alignment: .leading)
                    Text("操作").frame(width: 64)
                }
                .font(.callout.weight(.medium)).foregroundStyle(Ink.subtle)
                .padding(.horizontal, 16).frame(height: 35)
                Separator()
                if rules.isEmpty {
                    EmptySection(symbol: "square.grid.2x2", title: model.policy.rules.isEmpty ? "还没有规则" : "没有匹配的规则",
                                 caption: model.policy.rules.isEmpty ? "点击“添加应用”设置第一个目标。" : "试试其他名称，或切换到全部类别。")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(rules) { rule in
                                row(rule)
                                Separator().padding(.leading, 15)
                            }
                        }
                    }
                }
            }
            .surface()
            if let warning = model.warning {
                PrivacyNote(message: warning, tint: Ink.amber, symbol: "exclamationmark.triangle")
            } else {
                PrivacyNote(message: "拒绝目标参与共存提醒。允许例外只在严格模式导出，观察控制端只用于监测。")
            }
        }
        .sheet(item: $editor) { editing in
            RuleSheet(model: model, original: editing.rule, role: editing.initialRole) {
                query = ""
                role = nil
            }
        }
        .alert(item: $removing) { rule in
            Alert(title: Text("移除这条本地规则？"), message: Text(rule.id),
                  primaryButton: .destructive(Text("移除")) { model.remove(rule.id) },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    private func row(_ rule: Rule) -> some View {
        let running = model.choices.contains(rule.id)
        return HStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "macwindow")
                    .foregroundStyle(running ? Ink.teal : Ink.subtle)
                    .font(.body.weight(.medium))
                    .frame(width: 32, height: 32)
                    .background(Ink.sidebar, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(verbatim: name(rule) ?? rule.id)
                            .font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        if running {
                            Text("运行中").font(.caption).foregroundStyle(Ink.teal).fixedSize()
                        }
                    }
                    if name(rule) != nil {
                        Text(verbatim: rule.id).font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Ink.subtle).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            .help(rule.id)
            .frame(maxWidth: .infinity, alignment: .leading)
            Label(rule.role.label, systemImage: rule.role.symbol)
                .font(.callout.weight(.medium))
                .foregroundStyle(rule.role.ink)
                .frame(width: 110, alignment: .leading)
            HStack(spacing: 4) {
                SmallAction(symbol: "pencil", name: "编辑 \(rule.id)") {
                    editor = RuleEditor(rule: rule, initialRole: rule.role)
                }
                SmallAction(symbol: "trash", name: "移除 \(rule.id)") { removing = rule }
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 59)
    }
}

struct RuleSheet: View {
    @ObservedObject var model: DesktopModel
    let original: Rule?
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var id: String
    @State private var role: Role
    @State private var error: String?
    @State private var selecting = false
    @State private var candidates: [RunningChoice] = []

    init(model: DesktopModel, original: Rule?, role: Role, saved: @escaping () -> Void) {
        self.model = model
        self.original = original
        self.saved = saved
        _id = State(initialValue: original?.id ?? "")
        _role = State(initialValue: role)
    }

    private var explanation: String {
        switch role {
        case .deny: "与控制端共存时提醒，导出策略时将此 ID 标为拒绝。"
        case .allow: "严格模式下允许继续审批。普通模式不导出此项。"
        case .observer: "检测该控制端与目标是否共存，不会将此 ID 写到导出文件。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? "添加应用" : "编辑规则").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Text("规则类别").font(.headline)
                Picker("规则类别", selection: $role) {
                    ForEach(Role.allCases, id: \.self) { item in Text(item.label).tag(item) }
                }
                .labelsHidden().pickerStyle(.segmented)
                Text(explanation).font(.callout).foregroundStyle(Ink.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("Bundle ID").font(.headline)
                TextField("例如 com.example.App", text: $id)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .accessibilityLabel("应用标识符")
                    .onChange(of: id) { _, _ in error = nil }
                HStack {
                    Button("选择应用…") {
                        model.notice = nil
                        if let result = model.chooseApp() { id = result }
                        else if let message = model.notice { error = message }
                    }
                    .modifier(SecondaryAction())
                    Button("从运行列表选取") {
                        candidates = model.runningOptions()
                        selecting = true
                    }
                    .modifier(SecondaryAction())
                    .popover(isPresented: $selecting) {
                        RunningList(candidates: candidates) { result in
                            id = result
                            candidates = []
                            selecting = false
                        }
                    }
                }
                if let error {
                    PrivacyNote(message: error, tint: Ink.red, symbol: "exclamationmark.circle.fill")
                }
            }
            Separator()
            HStack {
                Spacer()
                Button("取消") { dismiss() }.modifier(SecondaryAction()).keyboardShortcut(.cancelAction)
                Button("保存") {
                    if model.addRule(id, role: role, replacing: original?.id) {
                        saved()
                        dismiss()
                    } else {
                        error = model.notice ?? "未保存，请检查输入。"
                    }
                }
                .modifier(ProminentAction())
                .disabled(id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 450).foregroundStyle(Ink.title)
        .background { FloatingBackdrop() }
        .modifier(AIMAppearance(preferred: model.preferGlass))
    }
}

private struct RunningList: View {
    let candidates: [RunningChoice]
    let choose: (String) -> Void
    @State private var query = ""

    var body: some View {
        let filtered = candidates.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) ||
                $0.id.localizedCaseInsensitiveContains(query)
        }
        VStack(spacing: 8) {
            SearchBox(label: "搜索运行中的应用", query: $query)
            if filtered.isEmpty {
                EmptySection(symbol: "magnifyingglass", title: "没有可选应用", caption: "请检查名称或手动输入标识符。")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { app in
                            Button { choose(app.id) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: app.name).font(.body.weight(.medium))
                                    Text(verbatim: app.id).font(.caption).foregroundStyle(Ink.subtle)
                                }
                                .lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(7).contentShape(Rectangle())
                            }
                            .buttonStyle(UtilityStyle(tint: Ink.title))
                        }
                    }
                }
            }
        }
        .frame(width: 340, height: 310).padding(13).background { FloatingBackdrop() }
    }
}
