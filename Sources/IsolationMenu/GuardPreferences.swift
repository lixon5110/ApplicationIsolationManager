import AppKit
import IsolationCore
import SwiftUI
import UniformTypeIdentifiers

extension GuardMode {
    var label: String {
        switch self {
        case .observe: String(localized: "仅查看")
        case .remind: String(localized: "弹窗提醒")
        case .quit: String(localized: "自动退出 Skydive")
        }
    }
}

struct GuardStatus: View {
    @ObservedObject var guardModel: GuardModel
    let masked: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge").frame(width: 28).accessibilityHidden(true)
                Text("同时运行时")
                Spacer()
                Text(label).font(.callout)
                    .foregroundStyle(guardModel.attention == nil && !guardModel.needsRebind ? Color.secondary : Ink.warning).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 8).frame(minHeight: 34)
        }.buttonStyle(PanelRowStyle()).padding(.top, 4)
    }

    private var label: String {
        if guardModel.isPaused { return String(localized: "暂时停用") }
        if guardModel.verifying { return String(localized: "核实身份中") }
        if guardModel.needsRebind { return String(localized: "需要重新绑定") }
        if guardModel.attention == .hostOnly || guardModel.attention == .related {
            return String(localized: "请确认控制状态")
        }
        if guardModel.requested { return String(localized: "已请求退出") }
        if guardModel.attention != nil { return String(localized: "退出需检查") }
        if guardModel.mode == .quit && masked { return String(localized: "请求退出控制端") }
        return guardModel.mode.label
    }
}

private struct PendingPair: Identifiable {
    let id = UUID()
    let chat: SkydiveQuit.Selection
    let controller: SkydiveQuit.Selection
    let binding: ControllerBinding
}

struct GuardPreferences: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var guardModel: GuardModel
    @State private var pending: PendingPair?
    @State private var checking = false
    @State private var issue: String?
    @State private var selectionTask: Task<Void, Never>?
    private let releaseURL = URL(string: "https://github.com/lixon5110/ApplicationIsolationManager/releases/latest")!

    private var explanation: String {
        switch guardModel.mode {
        case .observe: String(localized: "仅显示状态。声音提醒由下方的独立开关控制。")
        case .remind: String(localized: "先打开哪一个都可以。发现两者同时运行时提醒，控制端重启后会再次提醒。")
        case .quit: String(localized: "核实两端身份后，仅请求独立的 Skydive 正常退出。未能确认时请手动停止。")
        }
    }

    var body: some View {
        Section("微信与 Skydive") {
            Picker("同时运行时", selection: Binding(get: { guardModel.mode }, set: { mode in
                issue = nil
                if mode == .quit { choosePair() }
                else { guardModel.configure(mode) }
            })) {
                ForEach(GuardMode.allCases.filter { $0 != .quit || guardModel.canQuit }, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(checking || guardModel.isPaused)
            HStack(spacing: 12) {
                SupportingText(text: explanation)
                Button("预览提醒") { guardModel.preview() }
                    .disabled(guardModel.prompt != nil || guardModel.requested || guardModel.verifying || guardModel.isPaused)
            }
            if let warning = guardModel.attention?.explanation {
                SupportingText(text: warning, warning: true)
            }
            if let issue {
                SupportingText(text: issue, warning: true)
            }
            if checking {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在核实签名和安装位置…")
                    Spacer()
                    Button("取消", role: .cancel) { selectionTask?.cancel() }
                }
            } else if let pair = guardModel.binding {
                LabeledContent {
                    Button("重新选择…") { choosePair() }
                } label: {
                    Text(verbatim: pair.chat.identifier + "  ·  " + pair.identifier)
                        .textSelection(.enabled).lineLimit(2)
                    Text(verbatim: "Team ID  " + pair.chat.team + "  /  " + pair.team)
                }
            } else if guardModel.needsRebind {
                HStack {
                    SupportingText(text: String(localized: "已改为提醒。请重新核实微信、控制端和拒绝规则。"), warning: true)
                    Button("重新绑定…") { choosePair() }
                }
            } else if !guardModel.canQuit && SkydiveQuit.available {
                SupportingText(text: String(localized: "无法确认当前只有一个自动退出版在运行，本次只提供提醒。请退出其他副本后重新启动。"), warning: true)
            } else if !guardModel.canQuit {
                LabeledContent {
                    Link("获取自动退出版…", destination: releaseURL)
                } label: {
                    Text("沙盒标准版")
                    Text("macOS 限制沙盒应用退出其他应用。")
                }
            } else {
                SupportingText(text: String(localized: "自动退出版未启用应用沙盒。只有选定并确认独立应用后才会请求退出。"))
            }
        }
        .sheet(item: $pending) { pair in
            BindingReview(pair: pair) {
                pending = nil
                if !model.enableAutoQuit(pair.binding) {
                    reject(String(localized: "未能保存绑定。请检查本地拒绝规则和存储空间。"))
                }
            }
        }
        .onDisappear { selectionTask?.cancel() }

        Section("防止误操作") {
            Toggle(isOn: Binding(get: { guardModel.hostReminders }, set: { guardModel.setHostReminders($0) })) {
                Text("仅发现宿主时也提醒")
                Text("微信与 ChatGPT 或 Codex 共存时提醒。不会退出宿主。")
            }.disabled(guardModel.mode == .observe)
            Toggle(isOn: Binding(get: { guardModel.frontReminders }, set: { guardModel.setFrontReminders($0) })) {
                Text("微信回到前台时再次提醒")
                Text("仅在共存时生效。两次前台提醒至少间隔 15 秒。")
            }.disabled(guardModel.mode == .observe)
            LabeledContent {
                Button("打开微信前检查") { model.navigate(.preflight) }
            } label: {
                Text("检查控制与共享")
                Text("点 Stop 或在 1 秒内连按两次 Esc，停止当前操作。")
            }
        }
    }

    private func reject(_ reason: String) {
        guardModel.log?(.bindingRejected)
        issue = reason
    }

    private func choosePair() {
        guard guardModel.canQuit, !checking, !guardModel.isPaused else { return }
        issue = nil
        guard !model.damagedPreferences, !model.policy.identifiers(.deny).isEmpty else {
            reject(String(localized: "请先在应用名单中核实微信并添加拒绝规则。"))
            return
        }
        checking = true
        selectionTask = Task { @MainActor in
            defer { checking = false }
            guard let chat = await choose(asChat: true) else { return }
            guard model.policy.identifiers(.deny).contains(chat.identity.identifier) else {
                reject(String(localized: "请先在应用名单中核实微信并添加拒绝规则。"))
                return
            }
            guard let controller = await choose(asChat: false) else { return }
            guard let binding = ControllerBinding(chat: chat.identity, controller: controller.identity) else {
                reject(String(localized: "两端身份无法区分，请检查所选应用。"))
                return
            }
            pending = PendingPair(chat: chat, controller: controller, binding: binding)
        }
    }

    private func choose(asChat: Bool) async -> SkydiveQuit.Selection? {
        guard !Task.isCancelled, !guardModel.isPaused else { return nil }
        let panel = NSOpenPanel()
        panel.title = asChat ? String(localized: "第一步 · 选择要保护的微信")
                             : String(localized: "第二步 · 选择要退出的 Skydive")
        panel.prompt = String(localized: "核对身份")
        panel.message = asChat ? String(localized: "选择本机已安装的微信。工具不会退出或操作微信。")
            : String(localized: "请选择独立的 Skydive 或 SkydiveHelper.app。请勿选择宿主应用。")
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.resolvesAliases = false
        guard await panel.begin() == .OK, let url = panel.url, !Task.isCancelled else { return nil }
        let selection = await Task.detached(priority: .userInitiated) {
            SkydiveQuit.inspect(url, asChat: asChat)
        }.value
        guard !Task.isCancelled, !guardModel.isPaused else { return nil }
        if selection == nil {
            reject(asChat ? String(localized: "无法验证微信的签名和安装位置，请选择本机的微信应用包。")
                : String(localized: "只支持有有效签名的独立 Skydive 或 SkydiveHelper 应用。内嵌组件请使用提醒模式。"))
        }
        return selection
    }
}

private struct BindingReview: View {
    let pair: PendingPair
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("确认自动退出设置").font(.title2.weight(.semibold))
            SupportingText(text: String(localized: "请核对两端发布者和路径。商店版可能由 Apple 签名，务必核实团队 ID。开启后可能立即中断控制端任务。"))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    identity(pair.chat, title: String(localized: "保护微信，不会退出"), symbol: "bubble.left.and.bubble.right")
                    Divider()
                    identity(pair.controller, title: String(localized: "只请求此应用退出"), symbol: "power")
                }
                .padding(.trailing, 12)
            }
            .frame(height: 245)
            SupportingText(text: String(localized: "标识符、团队 ID、可执行文件名和路径只保存在本机偏好设置中。切换到其他模式会清除绑定。"))
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("启用自动退出", action: confirm).modifier(ProminentAction())
            }
        }
        .padding(24)
        .frame(width: 516)
    }

    private func identity(_ selection: SkydiveQuit.Selection, title: String, symbol: String) -> some View {
        let app = selection.identity
        return VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.headline)
            Group {
                Text(verbatim: selection.signer)
                Text(verbatim: app.identifier + "  ·  " + app.executable)
                Text(verbatim: "Team ID  " + app.team)
                Text(verbatim: app.path).foregroundStyle(.secondary)
            }
            .font(.callout).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
