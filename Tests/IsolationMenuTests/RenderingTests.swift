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
        _ = NSApplication.shared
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
        model.setGlass(false)
        try await renderPanel(model, name: "panel-solid")
        model.setGlass(true)
        XCTAssertTrue(model.addRule("local.aim.Control", role: .allow))
        XCTAssertTrue(model.addRule("local.example.Control", role: .observer))
        model.notice = nil

        for page in ManagerPage.allCases {
            model.page = page
            for dark in [false, true] {
                try await render(ManagerView(model: model, version: version), size: ManagerView.initialSize,
                                 name: page.rawValue + (dark ? "-dark" : ""), dark: dark)
            }
        }
        try await render(RuleSheet(model: model, original: nil, role: .deny) {},
                         name: "editor")
        model.page = .rules
        model.setGlass(false)
        try await render(ManagerView(model: model, version: version).modifier(AIMAppearance(model: model)),
                         size: ManagerView.initialSize, name: "rules-solid")
        model.setGlass(true)
        try await render(ManagerView(model: model, version: version)
            .dynamicTypeSize(.accessibility3), size: ManagerView.minimumSize, name: "compact")
    }

    @MainActor
    private func renderPanel(_ model: DesktopModel, name: String, dark: Bool = false) async throws {
        try await render(QuickPanel(model: model) { _ in }
            .environment(\.aimGlass, GlassPolicy(preferred: model.preferGlass)),
                         name: name, dark: dark, checkPanel: true)
    }

    @MainActor
    private func render<Content: View>(_ content: Content, size: NSSize? = nil, name: String,
                                      dark: Bool = false, checkPanel: Bool = false) async throws {
        // Provide a deterministic underlay where the real app uses the system popover.
        let view = NSHostingView(rootView: content.tint(Ink.teal).background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light))
        let expected = size ?? view.fittingSize
        if checkPanel {
            XCTAssertEqual(expected.width, QuickPanel.width, accuracy: 1)
            XCTAssertTrue((300...650).contains(expected.height), "\(name): \(expected)")
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: expected),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        window.setContentSize(expected)
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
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
            // AppKit cacheDisplay can omit live composition layers. Request an
            // additional composited copy of this synthetic test window only,
            // on ephemeral GitHub-hosted runners. Never capture the display.
            if ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
               ["rules", "panel", "panel-private", "preferences-dark"].contains(name),
               window.windowNumber > 0, window.isVisible, window.contentView === view {
                let url = dir.appendingPathComponent("window-" + name + ".png")
                let capture = Process()
                capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
                try capture.run()
                capture.waitUntilExit()
                print("Synthetic test window \(name) compositor status \(capture.terminationStatus)")
            }
        }
    }
}
