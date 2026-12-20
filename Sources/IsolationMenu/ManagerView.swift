import SwiftUI
import Combine
import AppKit
import IsolationCore
import ServiceManagement

enum ManagerPage: String, CaseIterable, Identifiable {
    case rules, export, preferences, journal

    var id: String { rawValue }
    var title: String {
        switch self {
        case .rules: "应用名单"
        case .export: "Computer Use 规则"
        case .preferences: "偏好设置"
        case .journal: "事件日志"
        }
    }
}

struct ManagerView: View {
    @ObservedObject var model: DesktopModel
    @State var page: ManagerPage = .rules
    @State private var showReset = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Label(model.snapshot.state.title, systemImage: model.menuSymbol)
                    .font(.headline)
                Spacer()
                Text("监测模式 · 未强制隔离").foregroundStyle(.secondary)
            }
            .padding()
            if model.damagedPreferences {
                HStack {
                    Text("无法读取规则。当前仅使用示例监测，编辑和导出已停用。")
                    Spacer()
                    Button("重置…") { showReset = true }
                }
                .foregroundStyle(.orange)
                .padding(.horizontal)
                .confirmationDialog("用示例配置覆盖无法读取的本地规则？", isPresented: $showReset) {
                    Button("重置本地规则", role: .destructive) { model.resetPreferences() }
                    Button("取消", role: .cancel) {}
                }
            }
            Picker("管理页面", selection: $page) {
                ForEach(ManagerPage.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal)
            Group {
                switch page {
                case .rules:
                    RulesView(model: model).disabled(model.damagedPreferences)
                case .export:
                    ExportView(model: model).disabled(model.damagedPreferences)
                case .preferences:
                    OptionsView(model: model)
                case .journal:
                    JournalView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal)
            Divider()
            HStack(spacing: 12) {
                Text(model.notice ?? "列表只在本机保存。管理器不检查或修改其他应用的授权。")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("刷新") { model.notice = nil; model.refresh() }
            }
            .padding()
        }
        .frame(minWidth: 610, minHeight: 520)
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }
}

extension Role {
    var label: String {
        switch self {
        case .deny: "拒绝目标"
        case .allow: "允许例外"
        case .observer: "观察控制端"
        }
    }

    var symbol: String {
        switch self {
        case .deny: "minus.circle"
        case .allow: "checkmark.circle"
        case .observer: "eye"
        }
    }
}

private struct RulesView: View {
    @ObservedObject var model: DesktopModel
    @State private var role = Role.deny
    @State private var id = ""
    @State private var removing: Rule?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("拒绝目标触发共存告警。允许例外仅在严格模式导出。控制端只用于本地观察。")
                .foregroundStyle(.secondary)
            if model.snapshot.unverifiedTargetCount > 0 {
                Text("检测到疑似微信，但没有精确匹配。请从运行列表核对实际 ID。")
                    .foregroundStyle(.orange)
            }
            Picker("类别", selection: $role) {
                ForEach(Role.allCases, id: \.self) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack {
                TextField("精确 Bundle ID", text: $id)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                    .autocorrectionDisabled()
                Button("选择应用…") {
                    if let value = model.chooseApp() { id = value }
                }
                Menu("运行列表") {
                    ForEach(model.choices, id: \.self) { key in
                        Button(key) { id = key }
                    }
                }
                .fixedSize()
                Button("添加") { add() }
                    .disabled(id.isEmpty)
            }

            List(model.policy.rules) { rule in
                HStack(spacing: 10) {
                    Label(rule.role.label, systemImage: rule.role.symbol)
                        .frame(width: 110, alignment: .leading)
                    Text(rule.id).font(.system(.body, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle).help(rule.id)
                    Spacer()
                    if model.choices.contains(rule.id) {
                        Text("运行中").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { removing = rule } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("移除此规则")
                    .accessibilityLabel("移除 \(rule.id)")
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
            .overlay {
                if model.policy.rules.isEmpty {
                    Text("尚未添加规则").foregroundStyle(.secondary)
                }
            }
            Text("助手也会按微信、Skydive、SkydiveHelper、Codex 和 ChatGPT 等名称提示。请核对实际应用身份。")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding()
        .alert(item: $removing) { rule in
            Alert(title: Text("移除本地规则？"), message: Text(rule.id),
                  primaryButton: .destructive(Text("移除")) { model.remove(rule.id) },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    private func add() {
        if model.addRule(id, role: role) { id = "" }
    }
}

private struct ExportView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("严格模式，默认拒绝未列入允许名单的应用",
                   isOn: Binding(get: { model.policy.restrictOthers }, set: { model.setStrict($0) }))
            Text(model.policy.restrictOthers
                 ? "可能影响其他应用。允许例外仍须通过产品审批和管理员策略。"
                 : "仅导出精确拒绝项，保留其他应用原有的审批流程。")
                .foregroundStyle(.secondary)
            if let text = try? model.policy.fragment() {
                ScrollView([.vertical, .horizontal]) {
                    Text(verbatim: text)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled).padding()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                Button("导出 TOML 片段…") { model.exportPolicy() }
                    .buttonStyle(.borderedProminent)
            } else {
                Text("请至少添加一个拒绝目标。严格模式还需要一个允许例外。")
                    .foregroundStyle(.orange)
                Spacer()
            }
            Text("只适用于支持该策略的 Computer Use 版本。合并到个人 config.toml 前请备份，并检查重复表。尚无证据说明 Skydive 实时画面受此规则约束。")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding()
    }
}

private struct OptionsView: View {
    @ObservedObject var model: DesktopModel

    private var loginText: String {
        switch model.login {
        case .enabled: "已登记，下次登录时启动。"
        case .notRegistered: "当前未登记登录项。"
        case .requiresApproval: "需要在系统设置中批准。"
        case .notFound: "系统找不到服务，请确认使用完整的应用包。"
        @unknown default: "无法确认登录项状态。"
        }
    }

    var body: some View {
        Form {
            Section("登录与提示") {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { model.login == .enabled || model.login == .requiresApproval },
                    set: { model.setLogin($0) }
                ))
                HStack {
                    Text(loginText).foregroundStyle(.secondary)
                    Spacer()
                    Button("登录项设置…") { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle("发现共存或目标切到前台时播放提示音", isOn: Binding(
                    get: { model.policy.audibleAlert }, set: { model.setSound($0) }
                ))
                .disabled(model.damagedPreferences)
            }
            Section("遇到敏感内容时") {
                Text("先停止 Skydive 的动作和语音会话，确认已停止共享。若需要硬性保密，请在系统设置的“隐私与安全性”中核查屏幕录制、辅助功能等授权。关闭授权会影响相应控制端操作其他应用。")
                    .fixedSize(horizontal: false, vertical: true)
                Button("打开系统设置…") {
                    let workspace = NSWorkspace.shared
                    if let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.systempreferences"),
                       workspace.open(url) { return }
                    model.notice = "请从苹果菜单打开系统设置。"
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct JournalView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("仅本次运行 · 最多 100 条 · 无窗口标题、按键或聊天内容")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("清空") { model.clearJournal() }
                    .disabled(model.journal.entries.isEmpty)
            }
            List(model.journal.entries) { entry in
                HStack(spacing: 14) {
                    Text(entry.time, format: .dateTime.hour().minute().second())
                        .monospacedDigit().foregroundStyle(.secondary)
                    Text(entry.event.summary)
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
        }
        .padding()
    }
}

extension IsolationCore.Event {
    var summary: String {
        switch self {
        case .state(let state): state.title
        case .possibleTarget: "发现未匹配精确 ID 的疑似目标"
        case .restoredDefaults: "已重置本地配置"
        case .badArchive: "本地配置无法读取，已停用导出"
        case .policyChanged: "已保存本地设置"
        case .invalidBundle: "所选应用缺少可用的标识符"
        case .rejectedRule: "标识符格式错误或与现有规则冲突"
        case .saveFailed: "本地配置保存失败"
        case .exported: "已导出规则片段，未自动应用"
        case .exportFailed: "文件名不合适、已存在或不可写"
        case .loginChanged: "登录项登记已更改"
        case .approvalNeeded: "登录项等待系统批准"
        case .loginFailed: "登录项更改失败"
        }
    }
}
