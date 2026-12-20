import AppKit
import IsolationCore
import XCTest
@testable import IsolationMenu

/// Only the alert presenter sees these notifications. No simulated events are
/// sent to NSWorkspace, the user's desktop or other applications.
@MainActor
private final class AlertDisplay {
    let system = NotificationCenter()
    let workspace = NotificationCenter()
    var frame: NSRect?

    func attach(_ model: DesktopModel) -> GuardAlerts {
        GuardAlerts(model: model, visibleFrame: { [weak self] in self?.frame },
                    system: system, workspace: workspace, showSettings: {})
    }

    func changeScreen(_ frame: NSRect?) {
        self.frame = frame
        system.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
}

final class AlertSafetyTests: XCTestCase {
    private let reasons: [GuardPair.Fallback] = [
        .instruction, .preview, .unverifiedChat, .unbound, .ambiguous, .rejected,
        .notConfirmed, .cooldown, .hostOnly, .related, .changed, .inactive
    ]

    private func assertAnonymous(_ text: AlertMessage) {
        XCTAssertNil(text.instruction)
        XCTAssertNil(text.clipboardText)
        let fields = [text.heading, text.windowTitle, text.explanation ?? "",
                      text.action, text.followUp ?? ""].joined(separator: " ")
        for name in ["微信", "WeChat", "Weixin", "Skydive", "ChatGPT", "Codex"] {
            XCTAssertFalse(fields.localizedCaseInsensitiveContains(name), fields)
        }
    }

    func testNoIdentityInMaskedTitleExplanationOrClipboardForAnyReason() {
        for reason in reasons {
            assertAnonymous(AlertMessage(reason: reason, masked: true))
        }
    }

    func testGenericAndUnknownStatesCannotOfferAWeChatCommand() {
        for reason in [GuardPair.Fallback.related, .changed, .inactive] {
            let message = AlertMessage(reason: reason, masked: false)
            assertAnonymous(message)
            XCTAssertNotNil(message.explanation)
        }
    }

    func testHostAsksForConfirmationAndCannotCopyACommand() {
        let host = AlertMessage(reason: .hostOnly, masked: false)
        XCTAssertTrue(host.heading.contains("Skydive"))
        XCTAssertTrue(host.heading.contains("确认") || host.heading.localizedCaseInsensitiveContains("check"))
        XCTAssertNotNil(host.explanation)
        XCTAssertNil(host.clipboardText)
        XCTAssertNotEqual(host.windowTitle, AlertMessage(reason: .instruction, masked: false).windowTitle)
    }

    func testStopAndVoiceGuidanceStayOutOfCopiedInstructions() throws {
        let text = AlertMessage(reason: .instruction, masked: false)
        XCTAssertTrue(text.action.contains("Stop"))
        XCTAssertTrue(text.action.contains("Esc"))
        XCTAssertTrue(text.action.contains("1 秒") || text.action.contains("one second"))
        let voice = try XCTUnwrap(text.followUp)
        XCTAssertTrue(voice.contains("波形") || voice.contains("waveform"))
        XCTAssertTrue(voice.contains("共享") || voice.contains("sharing"))
        let payload = try XCTUnwrap(text.clipboardText)
        XCTAssertTrue(payload.contains("微信") || payload.contains("WeChat"))
        XCTAssertFalse(payload.contains("Esc"))
        XCTAssertFalse(payload.contains(voice))
    }

    @MainActor
    private func setupAlerts(_ desktop: TestDesktop) throws -> DesktopModel {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1")
        _ = NSApplication.shared
        AppDelegate.useAccessoryPolicy()
        let suite = "local.aim.AlertSafety." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let model = desktop.model(try XCTUnwrap(UserDefaults(suiteName: suite)))
        desktop.apps += [
            AppInfo(bundleID: Policy.exampleID, name: "微信"),
            AppInfo(bundleID: "example.Skydive", name: "Skydive",
                    executable: "Skydive", processID: 901, launchDate: desktop.date)
        ]
        model.refresh()
        XCTAssertEqual(model.weChatGuard.prompt, .instruction)
        return model
    }

    @MainActor
    func testPendingReminderSurvivesMissingDisplayAndSpaceChangeUntilDismissed() async throws {
        let desktop = TestDesktop()
        let model = try setupAlerts(desktop)
        let display = AlertDisplay()
        let alerts = display.attach(model)
        defer { alerts.stop() }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(alerts.panel)
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let compact = NSRect(x: screen.minX + 20, y: screen.minY + 20, width: 324, height: 340)
        display.changeScreen(compact)
        try await Task.sleep(for: .milliseconds(250))
        let first = try XCTUnwrap(alerts.panel)
        XCTAssertTrue(first.isVisible)
        XCTAssertFalse(first.isKeyWindow)
        XCTAssertGreaterThan(first.frame.height, 175, "The stop instructions must have space to render")
        XCTAssertLessThanOrEqual(first.frame.width, compact.width + 1)
        XCTAssertLessThanOrEqual(first.frame.height, compact.height + 1)

        first.orderOut(nil)
        display.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(alerts.panel?.isVisible, true)
        XCTAssertGreaterThan(try XCTUnwrap(alerts.panel).frame.height, 165)
        XCTAssertFalse(alerts.panel === first)
        model.weChatGuard.dismiss()
        display.changeScreen(screen)
        display.workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.weChatGuard.prompt)
        XCTAssertNil(alerts.panel)
    }

    @MainActor
    func testWakeAndSessionActivationRefreshBeforeRestoringThePanel() async throws {
        let desktop = TestDesktop()
        let model = try setupAlerts(desktop)
        let display = AlertDisplay()
        display.frame = try XCTUnwrap(NSScreen.main).visibleFrame
        let alerts = display.attach(model)
        defer { alerts.stop() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(alerts.panel?.isVisible, true)
        display.workspace.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(alerts.panel)
        display.workspace.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(alerts.panel?.isVisible, true)

        display.workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(alerts.panel)
        // No model.refresh() here. The wake handler must discover the end of the overlap.
        desktop.apps.removeLast()
        display.workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.weChatGuard.prompt)
        XCTAssertNil(alerts.panel)
    }

    @MainActor
    func testPausedAndStoppedPresentersStayHiddenDuringDisplayChanges() async throws {
        let desktop = TestDesktop()
        let model = try setupAlerts(desktop)
        let display = AlertDisplay()
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        display.frame = screen
        let alerts = display.attach(model)
        defer { alerts.stop() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(alerts.panel?.isVisible, true)
        model.weChatGuard.setPaused(true)
        display.changeScreen(screen)
        display.workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(alerts.panel)
        model.weChatGuard.setPaused(false)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(alerts.panel?.isVisible, true)
        model.weChatGuard.dismiss()
        model.weChatGuard.setPaused(true)
        model.weChatGuard.setPaused(false)
        display.changeScreen(screen)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(alerts.panel)
        XCTAssertNil(model.weChatGuard.prompt)
        alerts.stop()
        model.weChatGuard.preview()
        XCTAssertEqual(model.weChatGuard.prompt, .preview)
        display.changeScreen(screen)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(alerts.panel)
    }
}
