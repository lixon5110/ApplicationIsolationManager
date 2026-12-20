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
                    .foregroundStyle(guardModel.attention == nil ? Color.secondary : Ink.warning).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 8).frame(minHeight: 34)
        }.buttonStyle(PanelRowStyle()).padding(.top, 4)
    }

    private var label: String {
        if guardModel.requested { return String(localized: "已请求退出") }
        if guardModel.attention != nil { return String(localized: "退出需检查") }
        if guardModel.mode == .quit && masked { return String(localized: "请求退出控制端") }
        return guardModel.mode.label
    }
}

struct GuardPreferences: View {
    @ObservedObject var guardModel: GuardModel
    @State private var pending: SkydiveQuit.Selection?
    @State private var invalid = false
    @State private var confirming = false
    private let releaseURL = URL(string: "https://github.com/lixon5110/ApplicationIsolationManager/releases/latest")!

    private var explanation: String {
        switch guardModel.mode {
        case .observe: String(localized: "仅显示状态。声音提醒由下方的独立开关控制。")
        case .remind: String(localized: "微信与 Skydive 同时运行时显示一次提醒，先打开哪一个都可以。")
        case .quit: String(localized: "两者共存时请求已绑定的 Skydive 正常退出。无法确认时会弹窗，不会强制终止。")
        }
    }

    var body: some View {
        Section("微信与 Skydive") {
            Picker("同时运行时", selection: Binding(get: { guardModel.mode }, set: { mode in
                if mode == .quit { chooseController() }
                else { guardModel.configure(mode) }
            })) {
                ForEach(GuardMode.allCases.filter { $0 != .quit || guardModel.canQuit }, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }.pickerStyle(.menu)
            HStack(spacing: 12) {
                SupportingText(text: explanation)
                Button("预览提醒") { guardModel.preview() }
                    .disabled(guardModel.prompt != nil || guardModel.requested)
            }
            if let binding = guardModel.binding, guardModel.mode == .quit {
                if let warning = guardModel.attention?.explanation {
                    SupportingText(text: warning, warning: true)
                }
                LabeledContent {
                    Button("重新选择…") { chooseController() }
                } label: {
                    Text(verbatim: binding.identifier).textSelection(.enabled)
                    Text(verbatim: "Team ID · " + binding.team)
                }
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
        .alert("无法绑定此应用", isPresented: $invalid) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("请选择有有效签名的 Skydive 或 SkydiveHelper 应用包。不能绑定微信、Codex 或 ChatGPT。")
        }
        .alert("允许自动请求退出？", isPresented: $confirming, presenting: pending) { selection in
            Button("启用自动退出") { guardModel.configure(.quit, selected: selection.binding) }
            Button("取消", role: .cancel) {}
        } message: { selection in
            Text(verbatim: selection.signer + "\n" + selection.binding.executable + " · " +
                 selection.binding.identifier + "\nTeam ID · " + selection.binding.team + "\n\n" +
                 String(localized: "请核对发布者。微信与所选应用同时运行时会立即请求后者退出，可能中断任务。只保存标识符、可执行文件名和团队 ID。"))
        }
    }

    private func chooseController() {
        guard guardModel.canQuit else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "选择要退出的 Skydive 应用")
        panel.prompt = String(localized: "核对身份")
        panel.message = String(localized: "请选择独立的 Skydive 或 SkydiveHelper.app。请勿选择宿主应用。")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let selection = SkydiveQuit.inspect(url) else {
            guardModel.log?(.bindingRejected)
            invalid = true
            return
        }
        pending = selection
        confirming = true
    }
}
