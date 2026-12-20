import AppKit
import SwiftUI
import XCTest
import IsolationCore
@testable import IsolationMenu

@MainActor
final class TestDesktop {
    var apps = [AppInfo(bundleID: "local.example.Desktop")]
    var date = Date()
    var sounds = 0

    func model(_ preferences: UserDefaults) -> DesktopModel {
        DesktopModel(preferences: preferences, readApps: { self.apps },
                     now: { self.date }, playSound: { self.sounds += 1 })
    }
}

/// Render only the test process's own views against synthetic app snapshots.
final class RenderingTests: XCTestCase {
    @MainActor
    func testPanelAndManagerLayout() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1",
                          "Opt in to the graphical check with AIM_LIVE_TESTS=1")
        let app = NSApplication.shared
        let policy = app.activationPolicy()
        defer { if policy != app.activationPolicy() { app.setActivationPolicy(policy) } }
        AppDelegate.useAccessoryPolicy()
        if !app.isRunning { app.finishLaunching() }
        app.activate()
        let workspace = NSWorkspace.shared
        print("Runner display preferences: reduce transparency \(workspace.accessibilityDisplayShouldReduceTransparency), increased contrast \(workspace.accessibilityDisplayShouldIncreaseContrast), reduce motion \(workspace.accessibilityDisplayShouldReduceMotion)")
        let suite = "local.aim.RenderTests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let desktop = TestDesktop()
        let model = desktop.model(settings)
        let info = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let data = try Data(contentsOf: info)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let version = try XCTUnwrap(plist?["CFBundleShortVersionString"] as? String)
        // Sample both presentation branches independently of the runner's
        // display preferences. The system still controls native compositing.
        try await render(QuickPanel(model: model) { _ in }.modifier(AIMAppearance(model: model)),
                         name: "panel-system", checkPanel: true)
        try await renderPanel(model, name: "panel")
        desktop.apps += [
            AppInfo(bundleID: Policy.exampleID, name: "微信", isActive: true),
            AppInfo(bundleID: "local.example.Control", name: "SkydiveHelper"),
            AppInfo(bundleID: "local.example.Host", name: "Codex")
        ]
        model.refresh()
        try await renderPanel(model, name: "panel-conflict")
        try await renderPanel(model, name: "panel-dark", dark: true)
        model.setMaskNames(true)
        model.setSound(true)
        model.mute(minutes: 15)
        try await renderPanel(model, name: "panel-private", dark: true)
        model.setMaskNames(false)
        let basicApps = desktop.apps
        for number in 1...6 {
            let id = "local.example.app" + String(number)
            XCTAssertTrue(model.addRule(id, role: .deny))
            desktop.apps.append(AppInfo(bundleID: id, name: String(repeating: "长名字", count: 10)))
        }
        model.refresh()
        XCTAssertGreaterThan(model.panelRows.count, 4)
        try await renderPanel(model, name: "panel-many")
        desktop.apps = basicApps
        for number in 1...6 { model.remove("local.example.app" + String(number)) }
        model.setGlass(false)
        try await renderPanel(model, name: "panel-solid")
        model.setGlass(true)
        XCTAssertTrue(model.addRule("local.aim.Control", role: .allow))
        XCTAssertTrue(model.addRule("local.example.Control", role: .observer))
        model.select(Policy.exampleID)
        model.notice = nil

        for page in ManagerPage.allCases {
            model.page = page
            for dark in [false, true] {
                try await render(ManagerView(model: model, version: version), size: ManagerView.initialSize,
                                 name: page.rawValue + (dark ? "-dark" : ""), dark: dark, manager: model)
            }
        }
        model.page = .export
        model.recordReview(ConfigurationCheck.assessment(Data("[computer_use.macos.bundle_ids]".utf8),
                                                         policy: model.policy))
        try await render(ManagerView(model: model, version: version), size: ManagerView.minimumSize,
                         name: "audit", manager: model)
        let conflict = Data("computer_use.macos.bundle_ids.'com.tencent.xinWeChat'='allow'".utf8)
        model.recordReview(ConfigurationCheck.assessment(conflict, policy: model.policy))
        try await render(ManagerView(model: model, version: version), size: ManagerView.initialSize,
                         name: "audit-conflict", manager: model)
        var incoming = Policy()
        try incoming.add(Rule("local.aim.New", .deny))
        incoming.remove(Policy.exampleID)
        let plan = RuleRestore(current: model.policy, proposed: RuleBackup(incoming))
        try await render(RestoreSheet(model: model, plan: plan), name: "restore")
        let guardModel = GuardModel(settings: settings, canQuit: true, request: { _, _ in false })
        let simulated = TestDesktop()
        let alternate = DesktopModel(preferences: settings, readApps: { simulated.apps }, guardController: guardModel)
        alternate.page = .preferences
        try await render(ManagerView(model: alternate, version: version), size: ManagerView.initialSize,
                         name: "guard-auto", manager: alternate)
        let chat = SignedApp(identifier: Policy.exampleID, executable: "WeChat",
                             team: "SAMPLE1234", path: "/Applications/WeChat.app")
        let selected = SignedApp(identifier: "example.Skydive", executable: "Skydive",
                                 team: "EXAMPLE123", path: "/Applications/Skydive.app")
        let controller = try XCTUnwrap(ControllerBinding(chat: chat, controller: selected))
        XCTAssertTrue(alternate.enableAutoQuit(controller))
        try await render(ManagerView(model: alternate, version: version), size: ManagerView.initialSize,
                         name: "guard-bound", manager: alternate)
        simulated.apps += [AppInfo(bundleID: Policy.exampleID, name: "微信", executable: "WeChat",
                                    processID: 899, launchDate: simulated.date),
                            AppInfo(bundleID: controller.identifier, executable: controller.executable,
                                    processID: 900, launchDate: simulated.date)]
        alternate.refresh()
        guardModel.dismiss()
        XCTAssertEqual(guardModel.attention, .rejected)
        try await renderPanel(alternate, name: "guard-failed")
        try await render(PreflightView(model: alternate), name: "preflight")
        alternate.setMaskNames(true)
        try await render(PreflightView(model: alternate), name: "preflight-private", dark: true)
        alternate.setMaskNames(false)
        try await render(ManagerView(model: alternate, version: version), size: ManagerView.initialSize,
                         name: "guard-check", manager: alternate)
        model.clearReview()
        try await render(RuleSheet(model: model, draft: RuleDraft()), name: "editor")
        try await render(RuleSheet(model: model, draft: RuleDraft(candidate: Policy.exampleID)),
                         name: "editor-duplicate")
        model.page = .rules
        model.setGlass(false)
        try await render(ManagerView(model: model, version: version).modifier(AIMAppearance(model: model)),
                         size: ManagerView.initialSize, name: "rules-solid", manager: model)
        model.setGlass(true)
        try await render(ManagerView(model: model, version: version)
            .dynamicTypeSize(.accessibility3), size: ManagerView.minimumSize, name: "compact", manager: model)
    }

    @MainActor
    private func renderPanel(_ model: DesktopModel, name: String, dark: Bool = false) async throws {
        try await render(QuickPanel(model: model) { _ in }
            .environment(\.aimGlass, GlassPolicy(preferred: model.preferGlass)),
                         name: name, dark: dark, checkPanel: true)
    }

    @MainActor
    private func render<Content: View>(_ content: Content, size: NSSize? = nil, name: String,
                                      dark: Bool = false, checkPanel: Bool = false,
                                      manager: DesktopModel? = nil) async throws {
        // Provide a deterministic underlay where the real app uses the system popover.
        let view = NSHostingView(rootView: content.background(Color(nsColor: .windowBackgroundColor))
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .environment(\.appearsActive, true)
            .environment(\.colorScheme, dark ? .dark : .light))
        let expected = size ?? view.fittingSize
        if checkPanel {
            XCTAssertEqual(expected.width, QuickPanel.width, accuracy: 1)
            XCTAssertTrue((210...600).contains(expected.height), "\(name): \(expected)")
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: expected),
                              styleMask: checkPanel ? [.borderless] : [.titled, .closable, .resizable], backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        let toolbar = manager.map { PageToolbar(window: window, model: $0) }
        defer { withExtendedLifetime(toolbar) {} }
        window.setContentSize(expected)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        if name == "rules" { print("Fixture isKeyWindow \(window.isKeyWindow), active \(NSApp.isActive)") }
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.bounds.width, expected.width, accuracy: 1, name)
        XCTAssertEqual(view.bounds.height, expected.height, accuracy: 1, name)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(png.count, 2_000)
        if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" {
            let dir = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Artifacts/Views")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try png.write(to: dir.appendingPathComponent(name + ".png"))
            try captureTestWindow(window, name: name)
        }
    }
}
