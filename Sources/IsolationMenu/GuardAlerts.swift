import AppKit
import Combine
import IsolationCore
import SwiftUI

extension GuardPair.Fallback {
    var explanation: String? {
        switch self {
        case .instruction: nil
        case .preview: String(localized: "预览提醒，不会执行退出操作。")
        case .unverifiedChat: String(localized: "未核实微信的拒绝规则，请手动停止控制。")
        case .unbound, .ambiguous: String(localized: "无法唯一确认绑定的控制端，请手动停止控制。")
        case .rejected: String(localized: "身份核验或退出请求失败，请手动停止控制。")
        case .notConfirmed: String(localized: "已发出退出请求，仍能看到控制端，请手动检查。")
        case .cooldown: String(localized: "控制端短时间内再次出现，已暂停重复请求。请手动检查。")
        }
    }
}

struct GuardPrompt: View {
    @ObservedObject var model: DesktopModel
    let reason: GuardPair.Fallback
    let settings: () -> Void
    @State private var copied = false
    @State private var copyFailed = false
    @Environment(\.aimGlass) private var glass

    static var title: String { String(localized: "Skydive，请勿操作微信") }
    static var instruction: String {
        String(localized: "不要读取微信内容、点击窗口、输入文字或发送消息。遇到微信，请停下并等我确认。")
    }

    private func copy() {
        guard !model.maskNames else { return }
        let board = NSPasteboard.general
        board.clearContents()
        copied = board.setString(Self.title + "\n" + Self.instruction, forType: .string)
        copyFailed = !copied
        if copyFailed { model.weChatGuard.log?(.clipboardFailed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Ink.warning).accessibilityHidden(true)
                Text(model.maskNames ? String(localized: "请勿操作敏感应用") : Self.title)
                    .font(.system(size: 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                SymbolButton(symbol: "xmark", name: String(localized: "关闭提醒"), size: 24) {
                    model.weChatGuard.dismiss()
                }
            }
            if let explanation = reason.explanation {
                SupportingText(text: explanation, warning: true)
            }
            if model.maskNames {
                Text("请先停止控制操作，确认屏幕共享已结束。")
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(Self.instruction).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                SupportingText(text: copyFailed ? String(localized: "复制失败，请手动输入指令。")
                    : (copied ? String(localized: "已复制，请自行发送给 Skydive。")
                        : String(localized: "仅本机提醒，未向 Skydive 发送指令。")), warning: copyFailed)
            }
            Divider()
            HStack(spacing: 10) {
                Button("设置…", action: settings).buttonStyle(.link)
                Spacer()
                if !model.maskNames {
                    Button(copied ? String(localized: "已复制") : String(localized: "复制指令")) { copy() }
                        .modifier(SecondaryAction())
                        .help("复制到系统剪贴板，可能同步到其他设备")
                }
                Button("知道了") { model.weChatGuard.dismiss() }.modifier(ProminentAction())
            }
        }
        .padding(18)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            if glass.enabled {
                Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
            } else {
                RoundedRectangle(cornerRadius: 20).fill(Ink.canvas)
            }
        }
    }
}

/// A nonactivating local panel. It never steals keyboard focus from either
/// app, redirects events, activates an external app or sends the instruction.
@MainActor
final class GuardAlerts {
    private(set) var panel: NSPanel?
    private var subscription: AnyCancellable?
    private let model: DesktopModel
    private let showSettings: () -> Void

    init(model: DesktopModel, showSettings: @escaping () -> Void) {
        self.model = model
        self.showSettings = showSettings
        subscription = model.weChatGuard.$prompt.combineLatest(model.$maskNames)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.render() }
    }

    private func render() {
        panel?.orderOut(nil)
        panel = nil
        guard let reason = model.weChatGuard.prompt, let screen = NSScreen.main else { return }
        let content = GuardPrompt(model: model, reason: reason) { [weak self] in
            self?.model.weChatGuard.dismiss()
            self?.showSettings()
        }.modifier(AIMAppearance(model: model))
        let host = NSHostingController(rootView: content)
        let size = host.view.fittingSize
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentViewController = host
        window.title = model.maskNames ? String(localized: "共存提醒") : GuardPrompt.title
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.isMovableByWindowBackground = true
        let frame = screen.visibleFrame
        window.setFrameTopLeftPoint(NSPoint(x: max(frame.minX, frame.maxX - size.width - 18),
                                            y: frame.maxY - 12))
        panel = window
        window.orderFrontRegardless()
    }

    func stop() {
        subscription?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }
}
