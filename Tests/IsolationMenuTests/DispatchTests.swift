import Foundation
import IsolationCore
import XCTest
@testable import IsolationMenu

@MainActor
private final class SimulatedVerifier {
    var calls = 0
    var complete: CheckedContinuation<Void, Never>?
    var ready: Bool { complete != nil }

    func wait() async {
        await withCheckedContinuation { complete = $0 }
    }

    func finish() {
        complete?.resume()
        complete = nil
    }
}

final class DispatchTests: XCTestCase {
    @MainActor
    private func fixture(_ driver: SimulatedVerifier, timeout: TimeInterval = 5)
        throws -> (DesktopModel, TestDesktop, UserDefaults) {
        let suite = "local.aim.DispatchTests." + UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let fixture = TestDesktop()
        let lhs = SignedApp(identifier: Policy.exampleID, executable: "WeChat",
                            team: "ABCDE12345", path: "/Applications/WeChat.app")
        let rhs = SignedApp(identifier: "example.Skydive", executable: "Skydive",
                            team: "ZYXWV98765", path: "/Applications/Skydive.app")
        let pair = try XCTUnwrap(ControllerBinding(chat: lhs, controller: rhs))
        fixture.apps += [
            AppInfo(bundleID: lhs.identifier, executable: lhs.executable, processID: 420, launchDate: fixture.date),
            AppInfo(bundleID: rhs.identifier, executable: rhs.executable, processID: 421, launchDate: fixture.date)
        ]
        let guardModel = GuardModel(settings: settings, canQuit: true, timeoutInterval: timeout,
                                    prepare: { _, _ in
            await driver.wait()
            return { @MainActor in driver.calls += 1; return true }
        })
        let model = DesktopModel(preferences: settings, readApps: { fixture.apps }, guardController: guardModel)
        XCTAssertTrue(model.enableAutoQuit(pair))
        return (model, fixture, settings)
    }

    @MainActor
    private func until(_ ready: () -> Bool) async throws {
        let end = ContinuousClock.now.advanced(by: .seconds(3))
        while !ready() && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ready())
    }

    @MainActor
    func testCompletionIsRejectedAfterModeSessionPolicyOrInstanceChange() async throws {
        for change in 0..<7 {
            let driver = SimulatedVerifier()
            defer { driver.finish() }
            let (model, desktop, settings) = try fixture(driver)
            let guardModel = model.weChatGuard
            try await until { driver.ready }
            XCTAssertTrue(guardModel.verifying)
            XCTAssertFalse(guardModel.requested)
            switch change {
            case 0: guardModel.configure(.observe)
            case 1: guardModel.setPaused(true)
            case 2: model.remove(Policy.exampleID)
            case 3: desktop.apps.removeLast()
            case 4: desktop.apps.append(AppInfo(bundleID: "example.Other", executable: "SkydiveHelper"))
            case 5: settings.set("observe", forKey: "guard.mode.v1")
            default: desktop.apps = []
            }
            driver.finish()
            try await until { !guardModel.verifying }
            XCTAssertFalse(guardModel.requested)
            XCTAssertEqual(driver.calls, 0)
            if change == 5 {
                XCTAssertEqual(guardModel.mode, .remind)
                XCTAssertEqual(settings.string(forKey: "guard.mode.v1"), "observe")
            }
        }
    }

    @MainActor
    func testUnchangedPairDispatchesOnceAfterAsyncValidation() async throws {
        let driver = SimulatedVerifier()
        defer { driver.finish() }
        let (model, _, _) = try fixture(driver)
        try await until { driver.ready }
        for _ in 0...4 { model.refresh() }
        XCTAssertEqual(driver.calls, 0)
        driver.finish()
        try await until { model.weChatGuard.requested }
        for _ in 0...4 { model.refresh() }
        XCTAssertEqual(driver.calls, 1)
        model.weChatGuard.configure(.observe)
    }

    @MainActor
    func testLateProofCannotDispatchAfterTimeout() async throws {
        let driver = SimulatedVerifier()
        defer { driver.finish() }
        let (model, _, _) = try fixture(driver, timeout: 0.2)
        try await until { driver.ready }
        try await until { !model.weChatGuard.verifying }
        XCTAssertEqual(model.weChatGuard.attention, .changed)
        driver.finish()
        try await Task.sleep(for: .milliseconds(60))
        model.refresh()
        XCTAssertFalse(model.weChatGuard.requested)
        XCTAssertEqual(driver.calls, 0)
    }

    func testLeaseExcludesSecondOwnerAndReleasesWithoutDeletingLock() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        try withExtendedLifetime(InstanceLease(in: folder)) {
            XCTAssertThrowsError(try InstanceLease(in: folder)) { error in
                XCTAssertEqual(error as? InstanceLease.Failure, .busy)
            }
        }
        XCTAssertNoThrow(try InstanceLease(in: folder))
        let lock = folder.appendingPathComponent("instance.lock")
        let data = try Data(contentsOf: lock)
        XCTAssertTrue(data.isEmpty)
        try manager.removeItem(at: lock)
        try manager.createSymbolicLink(at: lock, withDestinationURL: folder)
        XCTAssertThrowsError(try InstanceLease(in: folder))
    }
}
