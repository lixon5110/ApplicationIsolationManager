import AppKit
import IsolationCore
import XCTest
@testable import IsolationMenu

final class MenuTests: XCTestCase {
    @MainActor
    private func preferences() throws -> UserDefaults {
        let suite = "local.aim.MenuTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    @MainActor
    func testSystemAccessibilityWinsOverLocalGlassPreference() async throws {
        for preference in [true, false] {
            for transparency in [true, false] {
                for contrast in [true, false] {
                    let result = GlassPolicy(preferred: preference, reduceTransparency: transparency,
                                             increasedContrast: contrast)
                    XCTAssertEqual(result.enabled, preference && !transparency && !contrast)
                    XCTAssertEqual(result.systemRequiresSolid, transparency || contrast)
                }
            }
        }
    }

    @MainActor
    func testPrivateRowsAndMenuPreferencesSurviveRelaunch() async throws {
        let settings = try preferences()
        let desktop = TestDesktop()
        let model = desktop.model(settings)
        XCTAssertTrue(model.preferGlass)
        XCTAssertTrue(model.showStatusText)
        XCTAssertFalse(model.maskNames)
        XCTAssertEqual(model.status.tone, .quiet)
        XCTAssertEqual(model.panelRows.map(\.title), ["微信", "Skydive"])

        desktop.apps += [
            AppInfo(bundleID: Policy.exampleID, name: "PrivateTarget", isActive: true),
            AppInfo(bundleID: "local.secret.Agent", name: "PrivateAgent", executable: "SkydiveHelper"),
            AppInfo(bundleID: "local.secret.Host", name: "Codex")
        ]
        model.refresh()
        XCTAssertEqual(model.status.tone, .conflict)
        XCTAssertEqual(model.panelRows.map(\.title), ["PrivateTarget", "PrivateAgent", "Codex"])
        model.setMaskNames(true)
        model.setStatusText(false)
        model.setGlass(false)
        XCTAssertEqual(model.panelRows.map(\.title), ["目标应用", "控制端", "宿主应用"])
        XCTAssertTrue(model.panelRows[0].foreground)
        let relaunched = desktop.model(settings)
        XCTAssertTrue(relaunched.maskNames)
        XCTAssertFalse(relaunched.showStatusText)
        XCTAssertFalse(relaunched.preferGlass)
        XCTAssertEqual(relaunched.panelRows, model.panelRows)
        desktop.apps.removeAll { $0.name == "PrivateAgent" }
        relaunched.refresh()
        XCTAssertEqual(relaunched.status.tone, .caution)
        let visible = String(describing: relaunched.panelRows) + relaunched.status.detail
        let logs = model.journalText(for: nil) + relaunched.journalText(for: nil)
        for secret in ["PrivateTarget", "PrivateAgent", "Codex", "Skydive", "local.secret", Policy.exampleID] {
            XCTAssertFalse(visible.contains(secret))
            XCTAssertFalse(logs.contains(secret))
        }
    }

    @MainActor
    func testMuteExpiryClockAndRiskEscalation() async throws {
        let desktop = TestDesktop()
        let model = desktop.model(try preferences())
        model.mute(minutes: 15)
        XCTAssertNil(model.session.mutedUntil)
        model.setSound(true)
        model.mute(minutes: 1)
        XCTAssertNil(model.session.mutedUntil)
        model.mute(minutes: 15)
        XCTAssertEqual(model.session.mutedUntil, desktop.date.addingTimeInterval(900))
        desktop.apps += [AppInfo(bundleID: Policy.exampleID), AppInfo(bundleID: "local.host", name: "Codex")]
        model.refresh()
        XCTAssertEqual(model.session.count, 1)
        XCTAssertEqual(desktop.sounds, 0)
        desktop.date.addTimeInterval(899)
        model.refresh()
        XCTAssertNotNil(model.session.mutedUntil)
        desktop.date.addTimeInterval(1)
        desktop.apps.append(AppInfo(bundleID: "local.agent", name: "SkydiveHelper"))
        model.refresh()
        XCTAssertNil(model.session.mutedUntil)
        XCTAssertEqual(desktop.sounds, 1)
        XCTAssertEqual(model.session.count, 1)
        model.refresh()
        XCTAssertEqual(desktop.sounds, 1)
        XCTAssertEqual(model.journal.entries.filter { $0.event == .resumed }.count, 1)
        model.mute(minutes: 30)
        model.mute(minutes: 60)
        XCTAssertEqual(model.session.mutedUntil, desktop.date.addingTimeInterval(3600))
        model.setSound(false)
        XCTAssertNil(model.session.mutedUntil)
        XCTAssertFalse(model.policy.audibleAlert)
        XCTAssertEqual(model.journalText(for: .warning).split(separator: "\n").count,
                       model.journal.filtered(by: .warning).count)
        XCTAssertFalse(model.journalText(for: .warning).contains("已临时静音"))
        XCTAssertTrue(model.journalText(for: .settings).contains("已临时静音"))
        model.clearJournal()
        XCTAssertTrue(model.journal.entries.isEmpty)
        XCTAssertEqual(model.session.count, 1)
    }

    @MainActor
    func testUnknownStatesAndAtomicRuleEditing() async throws {
        let settings = try preferences()
        let desktop = TestDesktop()
        desktop.apps = []
        let model = desktop.model(settings)
        XCTAssertEqual(model.status.short, "未知")
        XCTAssertTrue(model.panelRows.allSatisfy { $0.activity == "未知" })
        desktop.apps = [AppInfo(bundleID: "local.Test", name: "微信"),
                        AppInfo(bundleID: "local.Test", name: "微信")]
        model.refresh()
        XCTAssertEqual(model.status.short, "待核对")
        XCTAssertEqual(model.panelRows.first?.detail, "标识待核对 · 2 个实例")
        XCTAssertEqual(model.runningOptions().count, 1)
        XCTAssertTrue(model.addRule("local.Test", role: .deny, replacing: Policy.exampleID))
        XCTAssertNil(model.warning)
        XCTAssertEqual(model.status.short, "目标")
        XCTAssertTrue(model.addRule("local.Host", role: .observer))
        XCTAssertFalse(model.addRule("local.Test", role: .deny, replacing: "local.Host"))
        XCTAssertEqual(desktop.model(settings).policy, model.policy)
        model.remove("local.Test")
        XCTAssertNotNil(model.warning)
        XCTAssertThrowsError(try model.policy.fragment())
    }

    @MainActor
    func testActualStatusItemPopoverRoutesAndAccessoryWindow() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1",
                          "Opt in to the native menu test with AIM_LIVE_TESTS=1")
        let app = NSApplication.shared
        let original = app.activationPolicy()
        defer { if app.activationPolicy() != original { app.setActivationPolicy(original) } }
        AppDelegate.useAccessoryPolicy()
        let desktop = TestDesktop()
        let model = desktop.model(try preferences())
        let menu = MenuController(model: model)
        defer { menu.stop() }
        let button = try XCTUnwrap(menu.item.button)
        XCTAssertEqual(app.activationPolicy(), .accessory)
        XCTAssertTrue(button.title.contains("待机"))
        XCTAssertNotNil(button.image)
        XCTAssertTrue(button.image?.isTemplate == true)
        XCTAssertFalse(button.toolTip?.contains("微信") == true)
        // A status item is attached to its menu bar window asynchronously.
        try await Task.sleep(for: .milliseconds(350))
        print("Status item: \(button.bounds), window \(button.window?.isVisible == true), initial panel \(menu.panel.contentSize)")
        XCTAssertNotNil(button.window)
        XCTAssertGreaterThan(menu.panel.contentSize.height, 200)
        menu.panel.animates = false
        menu.togglePanel()
        try await Task.sleep(for: .milliseconds(200))
        print("Panel: \(menu.panel.contentSize) shown \(menu.panel.isShown)")
        XCTAssertTrue(menu.panel.isShown)
        XCTAssertEqual(menu.panel.contentSize.width, QuickPanel.width, accuracy: 2)
        let initialHeight = menu.panel.contentSize.height
        if let window = menu.panel.contentViewController?.view.window {
            try captureTestWindow(window, name: "live")
        }
        desktop.apps += [
            AppInfo(bundleID: Policy.exampleID, name: "微信", isActive: true),
            AppInfo(bundleID: "local.agent", name: "SkydiveHelper"),
            AppInfo(bundleID: "local.host", name: "Codex")
        ]
        model.refresh()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(button.title.contains("前台共存"))
        XCTAssertGreaterThan(menu.panel.contentSize.height, initialHeight)
        XCTAssertEqual(app.activationPolicy(), .accessory)
        if let window = menu.panel.contentViewController?.view.window {
            try captureTestWindow(window, name: "live-conflict")
        }
        menu.show(.preferences)
        let window = try XCTUnwrap(menu.managerWindow)
        XCTAssertFalse(menu.panel.isShown)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(model.page, .preferences)
        XCTAssertFalse(window.styleMask.contains(.miniaturizable))
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier?.rawValue, ManagerPage.preferences.rawValue)
        let commands = menu.applicationMenu()
        let navigation = try XCTUnwrap(commands.item(withTitle: "显示")?.submenu)
        XCTAssertEqual(navigation.items.prefix(4).map(\.keyEquivalent), ["1", "2", "3", "4"])
        navigation.performActionForItem(at: 0)
        XCTAssertEqual(model.page, .rules)
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier?.rawValue, ManagerPage.rules.rawValue)
        model.beginAdding()
        try await Task.sleep(for: .milliseconds(400))
        let sheet = try XCTUnwrap(window.attachedSheet)
        try captureTestWindow(sheet, name: "live-editor")
        menu.show(.journal)
        XCTAssertEqual(model.page, .rules)
        XCTAssertNotNil(model.draft)
        model.draft = nil
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(window.attachedSheet)
        navigation.performActionForItem(at: 1)
        XCTAssertEqual(model.page, .export)
        XCTAssertEqual(app.activationPolicy(), .accessory)
        window.close()
        XCTAssertFalse(window.isVisible)
        let shortcuts = menu.shortcutMenu()
        for title in ["遮挡面板名称", "菜单栏只显示图标", "事件日志…"] {
            let index = shortcuts.indexOfItem(withTitle: title)
            XCTAssertGreaterThanOrEqual(index, 0)
            if index >= 0 { shortcuts.performActionForItem(at: index) }
        }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(model.maskNames)
        XCTAssertFalse(model.showStatusText)
        XCTAssertEqual(button.title, "")
        XCTAssertNotNil(button.image)
        XCTAssertEqual(model.page, .journal)
        XCTAssertTrue(window === menu.managerWindow)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(app.activationPolicy(), .accessory)
    }
}
