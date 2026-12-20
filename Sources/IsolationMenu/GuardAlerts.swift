import AppKit
import Combine
import IsolationCore
import SwiftUI

extension GuardPair.Fallback {
    /// Shared with settings. No app names here, even for an unverified rule.
    var explanation: String? {
        switch self {
        case .instruction: nil
        case .preview: String(localized: "预览提醒，不会执行退出操作。")
        case .hostOnly: String(localized: "仅发现宿主，无法确认控制端是否在操作。")
        case .related: String(localized: "敏感应用与观察对象同时运行，无法确认是否发生了操作。")
        case .changed: String(localized: "应用身份已变化，请手动停止控制并重新核实绑定。")
        case .inactive: String(localized: "暂时无法获取应用状态，请手动检查。")
        case .unverifiedChat: String(localized: "未核实本地拒绝规则，请手动停止控制。")
        case .unbound, .ambiguous: String(localized: "无法唯一确认绑定的控制端，请手动停止控制。")
        case .rejected: String(localized: "身份核验或退出请求失败，请手动停止控制。")
        case .notConfirmed: String(localized: "已发出退出请求，仍能看到控制端，请手动检查。")
        case .cooldown: String(localized: "控制端短时间内再次出现，已暂停重复请求。请手动检查。")
        }
    }
}

/// Derive the panel title, readable text and optional clipboard payload together.
/// A generic observation must never suggest that a specific app is controlling another.
struct AlertMessage {
    let heading: String
    let windowTitle: String
    let explanation: String?
    let action: String
    let followUp: String?
    let instruction: String?

    var clipboardText: String? { instruction.map { heading + "\n" + $0 } }

    init(reason: GuardPair.Fallback, masked: Bool) {
        let anonymous = masked || reason == .related || reason == .changed || reason == .inactive
        if anonymous {
            heading = switch reason {
            case .inactive: String(localized: "请检查控制状态")
            case .hostOnly: String(localized: "请确认是否开启了控制")
            default: String(localized: "请勿操作敏感应用")
            }
            windowTitle = String(localized: "共存提醒")
        } else {
            heading = reason == .hostOnly
                ? String(localized: "请确认 Skydive 是否在运行")
                : String(localized: "Skydive，请勿操作微信")
            windowTitle = heading
        }
        explanation = reason == .unverifiedChat && !anonymous
            ? String(localized: "未核实微信的拒绝规则，请手动停止控制。")
            : reason.explanation
        if anonymous {
            action = String(localized: "请先停止控制操作，确认屏幕共享已结束。")
            followUp = nil
        } else {
            action = String(localized: "点 Stop 或在 1 秒内连按两次 Esc，停止当前操作。")
            followUp = String(localized: "点波形结束语音，再确认屏幕共享已停止。")
        }
        instruction = anonymous || reason == .hostOnly ? nil
            : String(localized: "不要读取微信内容、点击窗口、输入文字或发送消息。遇到微信，请停下并等我确认。")
    }
}

struct GuardPrompt: View {
    @ObservedObject var model: DesktopModel
    let reason: GuardPair.Fallback
    let available: CGSize
    let settings: () -> Void
    @State private var copied = false
    @State private var copyFailed = false
    @Environment(\.aimGlass) private var glass

    private var message: AlertMessage { AlertMessage(reason: reason, masked: model.maskNames) }

    private func copy() {
        // The model may have changed since the button was drawn.
        guard !model.weChatGuard.isPaused, model.weChatGuard.prompt == reason,
              let text = message.clipboardText else { return }
        let board = NSPasteboard.general
        board.clearContents()
        copied = board.setString(text, forType: .string)
        copyFailed = !copied
        if copyFailed { model.weChatGuard.log?(.clipboardFailed) }
    }

    @ViewBuilder private func details(_ message: AlertMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let explanation = message.explanation {
                SupportingText(text: explanation, warning: reason != .preview)
            }
            Text(message.action).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            if let followUp = message.followUp {
                Text(followUp).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            }
            if let instruction = message.instruction {
                if copyFailed { SupportingText(text: instruction) }
                SupportingText(text: copyFailed ? String(localized: "复制失败，请手动输入指令。")
                    : (copied ? String(localized: "已复制，请自行发送给 Skydive。")
                        : String(localized: "仅本机提醒，未向 Skydive 发送指令。")), warning: copyFailed)
            }
        }
    }

    private var settingsButton: some View {
        Button("设置…", action: settings).buttonStyle(.link)
    }

    @ViewBuilder private func actions(_ message: AlertMessage) -> some View {
        if message.instruction != nil {
            Button(copied ? String(localized: "已复制") : String(localized: "复制指令")) { copy() }
                .modifier(SecondaryAction())
                .help("复制到系统剪贴板，可能同步到其他设备")
        }
        Button("知道了") { model.weChatGuard.dismiss() }.modifier(ProminentAction())
    }

    var body: some View {
        let text = message
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: reason == .hostOnly ? "questionmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(Ink.warning).accessibilityHidden(true)
                Text(text.heading)
                    .font(.system(size: 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                SymbolButton(symbol: "xmark", name: String(localized: "关闭提醒"), size: 24) {
                    model.weChatGuard.dismiss()
                }
            }
            // A freely sizing scroll view can report a zero-height body
            // when AppKit asks for the panel's minimum fitting size.
            if available.height < 370 || available.width < 300 {
                ScrollView { details(text) }
                    .frame(height: min(165, max(44, available.height - 160)))
            } else {
                details(text).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    settingsButton
                    Spacer(minLength: 0)
                    actions(text)
                }
                VStack(alignment: .trailing, spacing: 8) {
                    settingsButton
                    actions(text)
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(18)
        .frame(width: min(available.width, 380))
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

/// A nonactivating local panel. It never redirects input to an external app.
@MainActor
final class GuardAlerts {
    private(set) var panel: NSPanel?
    private var subscriptions = Set<AnyCancellable>()
    private let model: DesktopModel
    private let showSettings: () -> Void
    private let visibleFrame: @MainActor () -> NSRect?
    private var awake = true
    private var sessionActive = true
    private var stopped = false
    private var scheduled = false

    init(model: DesktopModel,
         visibleFrame: @escaping @MainActor () -> NSRect? = { NSScreen.main?.visibleFrame },
         system: NotificationCenter = .default,
         workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         showSettings: @escaping () -> Void) {
        self.model = model
        self.showSettings = showSettings
        self.visibleFrame = visibleFrame
        model.weChatGuard.$prompt.combineLatest(model.$maskNames, model.weChatGuard.$isPaused)
            .sink { [weak self] _ in
                // Hide the old content immediately when privacy settings change.
                // @Published sends before assignment, so read the new state next turn.
                self?.hide()
                self?.scheduleRender()
            }.store(in: &subscriptions)
        system.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshAndRender() }
            .store(in: &subscriptions)
        let events = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.didWakeNotification,
                      NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.screensDidWakeNotification]
        for name in events {
            workspace.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.desktopChanged(name) }
                .store(in: &subscriptions)
        }
    }

    private func desktopChanged(_ event: Notification.Name) {
        switch event {
        case NSWorkspace.sessionDidResignActiveNotification: sessionActive = false
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionActive = true
        case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification: awake = false
        case NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification: awake = true
        default: break
        }
        refreshAndRender()
    }

    private func refreshAndRender() {
        guard !stopped, awake, sessionActive, !model.weChatGuard.isPaused else { hide(); return }
        model.refresh()
        scheduleRender()
    }

    private func scheduleRender() {
        guard !scheduled, !stopped else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduled = false
            self.render()
        }
    }

    private func hide() {
        panel?.orderOut(nil)
        panel?.title = ""
        panel = nil
    }

    private func render() {
        // Never replay a saved reason. The user might have dismissed it, or the
        // overlap might have ended while the display/session was unavailable.
        guard !stopped, awake, sessionActive, !model.weChatGuard.isPaused,
              let reason = model.weChatGuard.prompt,
              let frame = visibleFrame(), frame.width > 0, frame.height > 0 else { hide(); return }
        if let panel, panel.isVisible, panel.isOnActiveSpace, frame.contains(panel.frame) { return }
        hide()
        let area = frame.insetBy(dx: frame.width >= 416 ? 18 : 0, dy: frame.height >= 264 ? 12 : 0)
        let content = GuardPrompt(model: model, reason: reason, available: area.size) { [weak self] in
            self?.model.weChatGuard.dismiss()
            self?.showSettings()
        }.modifier(AIMAppearance(model: model))
        let host = NSHostingController(rootView: content)
        let size = host.view.fittingSize
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentViewController = host
        window.title = AlertMessage(reason: reason, masked: model.maskNames).windowTitle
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
        window.setFrameTopLeftPoint(NSPoint(x: max(area.minX, area.maxX - size.width), y: area.maxY))
        panel = window
        window.orderFrontRegardless()
    }

    func stop() {
        stopped = true
        subscriptions.removeAll()
        hide()
    }
}
