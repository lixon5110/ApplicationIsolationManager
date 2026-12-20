import AppKit
import IsolationCore
import XCTest
@testable import IsolationMenu

@MainActor
private final class GuardDesktop {
    let start = Date(timeIntervalSince1970: 55)
    let chat = AppInfo(bundleID: Policy.exampleID, name: "微信")
    let host = AppInfo(bundleID: "example.Host", name: "Codex")
    let selected = ControllerBinding(identifier: "example.Skydive", executable: "Skydive", team: "ABCDE12345")!
    var attempts = [Int32]()
    var log = [IsolationCore.Event]()
    var accepts = true

    func controller(_ pid: Int32 = 832) -> AppInfo {
        AppInfo(bundleID: selected.identifier, name: "Skydive", executable: "Skydive",
                processID: pid, launchDate: start)
    }

    func makeGuard(_ settings: UserDefaults, canQuit: Bool = true, timeout: TimeInterval = 5) -> GuardModel {
        let guardModel = GuardModel(settings: settings, canQuit: canQuit, timeoutInterval: timeout) {
            [weak self] binding, instance in
            guard let self, binding == self.selected else { return false }
            self.attempts.append(instance.processID)
            return self.accepts
        }
        guardModel.log = { [weak self] in self?.log.append($0) }
        return guardModel
    }
}

final class GuardTests: XCTestCase {
    @MainActor
    private func preferences() throws -> UserDefaults {
        let suite = "local.aim.GuardTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    @MainActor
    func testDefaultPromptAppearsOnceAndRearmsWhenEitherAppCloses() async throws {
        let d = GuardDesktop()
        let guardModel = d.makeGuard(try preferences())
        XCTAssertEqual(guardModel.mode, .remind)
        let overlap = [d.chat, d.controller()]
        guardModel.update([d.chat, d.host], policy: Policy(), now: d.start)
        XCTAssertNil(guardModel.prompt)
        guardModel.update(overlap, policy: Policy(), now: d.start)
        XCTAssertEqual(guardModel.prompt, .instruction)
        guardModel.dismiss()
        for seconds in 1...12 {
            guardModel.update(overlap, policy: Policy(), now: d.start + Double(seconds))
        }
        XCTAssertNil(guardModel.prompt)
        XCTAssertEqual(d.log, [.guardPrompt])
        for app in [d.controller(), d.chat] {
            guardModel.update([app], policy: Policy(), now: d.start)
            XCTAssertNil(guardModel.prompt)
            guardModel.update(overlap, policy: Policy(), now: d.start)
            XCTAssertEqual(guardModel.prompt, .instruction)
        }
        XCTAssertEqual(d.log, [.guardPrompt, .guardPrompt, .guardPrompt])
        XCTAssertTrue(d.attempts.isEmpty)
    }

    @MainActor
    func testObserveModeAndSandboxNeverDispatchQuit() async throws {
        let d = GuardDesktop()
        let settings = try preferences()
        let active = d.makeGuard(settings)
        active.configure(.quit, selected: d.selected)
        XCTAssertEqual(d.makeGuard(settings).binding, d.selected)
        let standard = d.makeGuard(settings, canQuit: false)
        XCTAssertNil(standard.binding)
        XCTAssertEqual(standard.mode, .remind)
        standard.configure(.quit, selected: d.selected)
        XCTAssertEqual(standard.mode, .remind)
        standard.update([d.chat, d.controller()], policy: Policy(), now: d.start)
        XCTAssertEqual(standard.prompt, .instruction)
        standard.configure(.observe)
        standard.update([d.chat, d.controller()], policy: Policy(), now: d.start)
        XCTAssertNil(standard.prompt)
        standard.preview()
        XCTAssertEqual(standard.prompt, .preview)
        standard.dismiss()
        XCTAssertTrue(d.attempts.isEmpty)
        XCTAssertNil(d.makeGuard(settings).binding)
        XCTAssertEqual(d.makeGuard(settings).mode, .observe)
        settings.set("quit", forKey: "guard.mode.v1")
        settings.set(Data("bad".utf8), forKey: "guard.selected-app.v1")
        XCTAssertEqual(d.makeGuard(settings).mode, .remind)
    }

    @MainActor
    func testAcceptedRequestWaitsForDisappearanceAndNeverQuitsAHost() async throws {
        let d = GuardDesktop()
        let guardModel = d.makeGuard(try preferences())
        guardModel.configure(.quit, selected: d.selected)
        guardModel.update([d.chat, d.host], policy: Policy(), now: d.start)
        XCTAssertTrue(d.attempts.isEmpty)
        let all = [d.chat, d.controller(), d.host]
        guardModel.update(all, policy: Policy(), now: d.start)
        XCTAssertTrue(guardModel.requested)
        XCTAssertNil(guardModel.prompt)
        XCTAssertEqual(d.log.last, .quitRequested)
        guardModel.update(all, policy: Policy(), now: d.start + 1)
        XCTAssertEqual(d.attempts, [832])
        guardModel.update([d.chat, d.host], policy: Policy(), now: d.start + 2)
        XCTAssertFalse(guardModel.requested)
        XCTAssertEqual(d.log.last, .controllerNoLongerListed)
        XCTAssertFalse(guardModel.overlap)
        guardModel.update([d.chat, d.controller(849)], policy: Policy(), now: d.start + 3)
        XCTAssertEqual(guardModel.prompt, .cooldown)
        XCTAssertEqual(d.attempts, [832])
        guardModel.update([d.chat, d.controller(850)], policy: Policy(), now: d.start + 31)
        XCTAssertEqual(d.attempts, [832, 850])
        guardModel.configure(.observe)
        XCTAssertFalse(guardModel.requested)
        guardModel.update([d.chat, d.controller(851)], policy: Policy(), now: d.start + 62)
        XCTAssertEqual(d.attempts, [832, 850])
    }

    @MainActor
    func testRejectedTimeoutAndDelayedCallbackNeverLoopOrOverrideNewMode() async throws {
        let d = GuardDesktop()
        let guardModel = d.makeGuard(try preferences(), timeout: 0.05)
        d.accepts = false
        guardModel.configure(.quit, selected: d.selected)
        guardModel.update([d.chat, d.controller()], policy: Policy(), now: d.start)
        XCTAssertEqual(guardModel.prompt, .rejected)
        guardModel.dismiss()
        guardModel.update([d.chat, d.controller()], policy: Policy(), now: d.start + 90)
        XCTAssertNil(guardModel.prompt)
        XCTAssertEqual(d.attempts, [832])
        d.accepts = true
        guardModel.update([d.chat, d.controller(844)], policy: Policy(), now: d.start + 91)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(guardModel.prompt, .notConfirmed)
        XCTAssertFalse(guardModel.requested)
        guardModel.update([d.chat, d.controller(845)], policy: Policy(), now: d.start + 122)
        guardModel.configure(.observe)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(guardModel.prompt)
        XCTAssertEqual(d.attempts, [832, 844, 845])
        XCTAssertEqual(d.log.filter { $0 == .quitNotConfirmed }.count, 2)
    }

    @MainActor
    func testDismissalDoesNotClearUnresolvedQuitOrCauseRetry() async throws {
        let d = GuardDesktop()
        let model = d.makeGuard(try preferences())
        let apps = [d.chat, d.controller()]
        d.accepts = false
        model.configure(.quit, selected: d.selected)
        model.update(apps, policy: Policy(), now: d.start)
        model.dismiss()
        XCTAssertNil(model.prompt)
        XCTAssertEqual(model.attention, .rejected)
        model.preview()
        XCTAssertEqual(model.prompt, .preview)
        model.dismiss()
        model.update(apps, policy: Policy(), now: d.start + 60)
        XCTAssertEqual(model.attention, .rejected)
        XCTAssertEqual(d.attempts, [832])
        model.update([d.chat], policy: Policy(), now: d.start + 61)
        XCTAssertNil(model.attention)
        model.update([d.chat, d.controller(987)], policy: Policy(), now: d.start + 62)
        XCTAssertEqual(model.attention, .rejected)
        model.configure(.remind)
        model.update(apps, policy: Policy(), now: d.start + 63)
        XCTAssertNil(model.attention)
        XCTAssertEqual(model.prompt, .instruction)
        XCTAssertEqual(d.attempts, [832, 987])
    }

    @MainActor
    func testStartupWithOverlapRequiresIntactLocalRule() async throws {
        let settings = try preferences()
        let d = GuardDesktop()
        let guardModel = d.makeGuard(settings)
        guardModel.configure(.quit, selected: d.selected)
        settings.set(Data("damaged".utf8), forKey: "application-isolation.policy.v1")
        let model = DesktopModel(preferences: settings, readApps: { [d.controller(), d.chat] },
                                 guardController: guardModel)
        XCTAssertTrue(model.damagedPreferences)
        XCTAssertEqual(guardModel.prompt, .unverifiedChat)
        XCTAssertTrue(d.attempts.isEmpty)
        guardModel.configure(.remind)
        XCTAssertEqual(guardModel.prompt, .instruction)
        guardModel.configure(.observe)
        XCTAssertNil(guardModel.prompt)
        XCTAssertNil(guardModel.binding)
        let log = model.journalText(for: nil)
        for text in ["微信", "Skydive", "ABCDE12345", "example.Skydive", Policy.exampleID] {
            XCTAssertFalse(log.contains(text))
        }
    }

    @MainActor
    func testRealNonactivatingPanelAndMaskedTitle() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1")
        _ = NSApplication.shared
        AppDelegate.useAccessoryPolicy()
        let desktop = TestDesktop()
        let model = desktop.model(try preferences())
        let alerts = GuardAlerts(model: model, showSettings: {})
        defer { alerts.stop() }
        desktop.apps += [AppInfo(bundleID: Policy.exampleID, name: "微信"),
                         AppInfo(bundleID: "example.controller", name: "SkydiveHelper")]
        model.refresh()
        try await Task.sleep(for: .milliseconds(350))
        let panel = try XCTUnwrap(alerts.panel)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.isVisible)
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertEqual(panel.title, "Skydive，请勿操作微信")
        XCTAssertTrue((350...410).contains(panel.frame.width))
        try captureTestWindow(panel, name: "guard-reminder")
        model.setMaskNames(true)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(alerts.panel?.title, "共存提醒")
        XCTAssertFalse(panel.isVisible)
        if let masked = alerts.panel { try captureTestWindow(masked, name: "guard-masked") }
        model.weChatGuard.dismiss()
        model.refresh()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(alerts.panel)
        XCTAssertEqual(NSApp.activationPolicy(), .accessory)
    }

    @MainActor
    func testOnlyOwnUnboundFixtureCanBeAskedToQuitByTheTestHost() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1")
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Artifacts/ApplicationIsolationManager/AIM Control.app")
        XCTAssertNil(SkydiveQuit.inspect(app), "Other apps must be rejected")
        let process = Process()
        process.executableURL = app.appendingPathComponent("Contents/MacOS/AIMControl")
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < deadline {
            if let instance = NSRunningApplication(processIdentifier: process.processIdentifier),
               instance.bundleIdentifier == "local.aim.Control", instance.isFinishedLaunching {
                // The test host owns this exact synthetic process. The shipping
                // driver separately verifies the user-selected code identity.
                XCTAssertTrue(instance.terminate())
                while process.isRunning && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(50))
                }
                XCTAssertFalse(process.isRunning)
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("The owned fixture failed to finish launching.")
    }
}
