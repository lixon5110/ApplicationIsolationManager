import AppKit
import XCTest
import IsolationCore
@testable import IsolationMenu

final class DesktopTests: XCTestCase {
    @MainActor
    func testRuleEditorPersistenceAndJournal() async throws {
        let suite = "local.aim.Tests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let model = DesktopModel(preferences: settings)
        XCTAssertFalse(model.damagedPreferences)
        XCTAssertTrue(model.addRule("  local.aim.Test  ", role: .deny))
        XCTAssertFalse(model.addRule("LOCAL.AIM.TEST", role: .allow))
        XCTAssertEqual(model.journal.entries.first?.event, .rejectedRule)
        XCTAssertTrue(model.addRule("local.aim.Control", role: .allow))
        model.setStrict(true)
        let restored = DesktopModel(preferences: settings)
        XCTAssertEqual(restored.policy, model.policy)
        XCTAssertTrue(try restored.policy.fragment().contains("default_app_access"))
        restored.remove("local.aim.Test")
        XCTAssertFalse(restored.policy.identifiers(.deny).contains("local.aim.Test"))
        restored.clearJournal()
        XCTAssertTrue(restored.journal.entries.isEmpty)
    }

    @MainActor
    func testInvalidPreferencesRemainIntactUntilReset() async throws {
        let suite = "local.aim.Tests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let bad = Data([0xff, 0x00])
        let key = "application-isolation.policy.v1"
        settings.set(bad, forKey: key)
        let model = DesktopModel(preferences: settings)
        XCTAssertTrue(model.damagedPreferences)
        model.setStrict(true)
        XCTAssertEqual(settings.data(forKey: key), bad)
        XCTAssertFalse(model.policy.restrictOthers)
        model.resetPreferences()
        XCTAssertFalse(model.damagedPreferences)
        XCTAssertEqual(try Policy(decoding: XCTUnwrap(settings.data(forKey: key))), Policy())
    }

    @MainActor
    private func waitUntil(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(12))
        while !ready() {
            guard ContinuousClock.now < deadline else {
                throw CocoaError(.executableLoad)
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    @MainActor
    func testWorkspaceTracksTwoTestApplications() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AIM_LIVE_TESTS"] == "1",
                          "Build the packaged fixtures, then opt in with AIM_LIVE_TESTS=1")
        let suite = "local.aim.Tests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        _ = NSApplication.shared
        let targetID = "local.aim.Target"
        let controlID = "local.aim.Control"
        let model = DesktopModel(preferences: settings)
        try XCTSkipIf(model.choices.contains(targetID) || model.choices.contains(controlID),
                      "Close existing test apps before the live check")
        XCTAssertTrue(model.addRule(targetID, role: .deny))
        // In this lifecycle test, the Control fixture stands in for a watched agent.
        XCTAssertTrue(model.addRule(controlID, role: .observer))
        let initialTargets = model.snapshot.targetCount
        let initialAgents = model.snapshot.agentCount
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Artifacts/ApplicationIsolationManager")
        let target = Process()
        let control = Process()
        target.executableURL = folder.appendingPathComponent("AIM Target.app/Contents/MacOS/AIMTarget")
        control.executableURL = folder.appendingPathComponent("AIM Control.app/Contents/MacOS/AIMControl")
        defer {
            if control.isRunning { control.terminate() }
            if target.isRunning { target.terminate() }
        }
        try target.run()
        // No manual refresh from this point on. The model must react to AppKit.
        try await waitUntil { model.choices.contains(targetID) }
        XCTAssertEqual(model.snapshot.targetCount, initialTargets + 1)
        try control.run()
        try await waitUntil { model.choices.contains(controlID) }
        XCTAssertEqual(model.snapshot.agentCount, initialAgents + 1)
        XCTAssertTrue(model.snapshot.conflict)
        if control.isRunning { control.terminate() }
        try await waitUntil { !model.choices.contains(controlID) }
        XCTAssertEqual(model.snapshot.agentCount, initialAgents)
        if target.isRunning { target.terminate() }
        try await waitUntil { !model.choices.contains(targetID) }
        XCTAssertEqual(model.snapshot.targetCount, initialTargets)
    }
}
