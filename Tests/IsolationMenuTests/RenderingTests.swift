import AppKit
import SwiftUI
import XCTest
import IsolationCore
@testable import IsolationMenu

/// Render only the test process's own views against synthetic app snapshots.
final class RenderingTests: XCTestCase {
    @MainActor
    func testPanelAndManagerLayout() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1",
                          "Opt in to the graphical check with AIM_LIVE_TESTS=1")
        _ = NSApplication.shared
        let suite = "local.aim.RenderTests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        var apps = [AppInfo(bundleID: "local.example.Desktop")]
        let model = DesktopModel(preferences: settings, readApps: { apps }, playSound: {})
        try await renderPanel(model, name: "panel")
        apps += [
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
        XCTAssertTrue(model.addRule("local.aim.Control", role: .allow))
        XCTAssertTrue(model.addRule("local.example.Control", role: .observer))
        model.notice = nil

        for page in ManagerPage.allCases {
            model.page = page
            for dark in [false, true] {
                try await render(ManagerView(model: model), size: ManagerView.initialSize,
                                 name: page.rawValue + (dark ? "-dark" : ""), dark: dark)
            }
        }
        try await render(RuleSheet(model: model, original: nil, role: .deny) {},
                         name: "editor")
        model.page = .rules
        try await render(ManagerView(model: model)
            .dynamicTypeSize(.accessibility3), size: ManagerView.minimumSize, name: "compact")
    }

    @MainActor
    private func renderPanel(_ model: DesktopModel, name: String, dark: Bool = false) async throws {
        try await render(QuickPanel(model: model) { _ in }, name: name, dark: dark, checkPanel: true)
    }

    @MainActor
    private func render<Content: View>(_ content: Content, size: NSSize? = nil, name: String,
                                      dark: Bool = false, checkPanel: Bool = false) async throws {
        let view = NSHostingView(rootView: content.environment(\.colorScheme, dark ? .dark : .light))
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
        window.orderFront(nil)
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
        }
    }
}
