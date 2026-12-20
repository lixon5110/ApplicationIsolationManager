import AppKit
import SwiftUI
import XCTest
@testable import IsolationMenu

/// Only renders the views created by the test. No display or other window is read.
final class RenderingTests: XCTestCase {
    @MainActor
    func testPanelAndManagerLayout() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1",
                          "Opt in to the graphical check with AIM_LIVE_TESTS=1")
        _ = NSApplication.shared
        let suite = "local.aim.RenderTests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let model = DesktopModel(preferences: settings)
        XCTAssertTrue(model.addRule("local.aim.Target", role: .deny))
        XCTAssertTrue(model.addRule("local.aim.Control", role: .allow))
        model.notice = nil
        let quick = NSHostingView(rootView: QuickPanel(model: model)
            .background(Color(nsColor: .windowBackgroundColor)))
        let size = quick.fittingSize
        XCTAssertEqual(size.width, 352, accuracy: 1)
        XCTAssertTrue((180...580).contains(size.height))
        try await render(quick, size: size, name: "panel")
        for page in ManagerPage.allCases {
            let manager = NSHostingView(rootView: ManagerView(model: model, page: page)
                .background(Color(nsColor: .windowBackgroundColor)))
            try await render(manager, size: NSSize(width: 660, height: 554), name: page.rawValue)
        }
    }

    @MainActor
    private func render(_ view: NSView, size: NSSize, name: String) async throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = view
        window.setContentSize(size)
        window.orderFront(nil)
        try await Task.sleep(for: .milliseconds(350))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.bounds.width, size.width, accuracy: 1)
        XCTAssertEqual(view.bounds.height, size.height, accuracy: 1)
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
