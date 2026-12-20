import Foundation
import IsolationCore
import XCTest
@testable import IsolationMenu

/// All process identities, clocks and quit responses are local to each test.
@MainActor
private final class GuardSafetyScenario {
    let settings: UserDefaults
    let binding: ControllerBinding
    let launch = Date(timeIntervalSince1970: 1_700_000_000)
    var elapsed: TimeInterval = 100
    var accepts = false
    var requests = [Int32]()
    var events = [IsolationCore.Event]()
    lazy var model = makeModel()

    init(settings: UserDefaults) throws {
        self.settings = settings
        let chat = SignedApp(identifier: Policy.exampleID, executable: "WeChat",
                             team: "ABCDE12345", path: "/Applications/WeChat.app")
        let controller = SignedApp(identifier: "example.Skydive", executable: "Skydive",
                                   team: "ZYXWV98765", path: "/Applications/Skydive.app")
        binding = try XCTUnwrap(ControllerBinding(chat: chat, controller: controller))
    }

    func makeModel() -> GuardModel {
        let request: GuardModel.Request = { [weak self] binding, instance in
            guard let self else { return false }
            XCTAssertEqual(binding, self.binding)
            XCTAssertEqual(instance.chatPID, 701)
            XCTAssertEqual(instance.chatLaunched, self.launch)
            XCTAssertEqual(instance.launched, self.launch)
            self.requests.append(instance.processID)
            return self.accepts
        }
        let guardModel = GuardModel(settings: settings, canQuit: true,
                                    uptime: { [weak self] in self?.elapsed ?? 0 }, request: request)
        guardModel.log = { [weak self] in self?.events.append($0) }
        return guardModel
    }

    func chat(front: Bool = false) -> AppInfo {
        AppInfo(bundleID: Policy.exampleID, name: "微信", executable: "WeChat",
                isActive: front, processID: 701, launchDate: launch)
    }

    func controller(_ pid: Int32? = 801, executable: String = "Skydive", dated: Bool = true) -> AppInfo {
        AppInfo(bundleID: "example.Skydive", name: executable, executable: executable,
                processID: pid, launchDate: dated ? launch : nil)
    }

    func scan(_ apps: [AppInfo], after seconds: TimeInterval = 0, clockShift: TimeInterval = 0,
              policy: Policy = Policy()) {
        elapsed += seconds
        model.update(apps, policy: policy, now: launch.addingTimeInterval(elapsed + clockShift))
    }
}

final class GuardSafetyTests: XCTestCase {
    @MainActor
    private func scenario() throws -> GuardSafetyScenario {
        let suite = "local.aim.GuardSafetyTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return try GuardSafetyScenario(settings: XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    @MainActor
    func testRejectedInstanceIsNotRetriedWhenAnotherInstanceLeaves() async throws {
        let d = try scenario()
        d.model.configure(.quit, selected: d.binding)
        let original = [d.chat(), d.controller()]
        d.scan(original)
        XCTAssertEqual(d.requests, [801])
        d.model.dismiss()
        d.scan(original + [d.controller(802)], after: 31)
        XCTAssertEqual(d.requests, [801])
        d.scan(original, after: 1)
        XCTAssertEqual(d.requests, [801])
        XCTAssertNotNil(d.model.attention)
    }

    @MainActor
    func testNewlyConfirmedControllerCanActOnceAfterMismatchedHelperBinding() async throws {
        let d = try scenario()
        let helper = SignedApp(identifier: "example.Helper", executable: "SkydiveHelper",
                               team: d.binding.controller.team, path: "/Applications/SkydiveHelper.app")
        let previous = try XCTUnwrap(ControllerBinding(chat: d.binding.chat, controller: helper))
        let desktop = DesktopModel(preferences: d.settings, readApps: { [d.chat(), d.controller()] },
                                   guardController: d.model)
        XCTAssertTrue(desktop.enableAutoQuit(previous))
        XCTAssertNotNil(d.model.prompt)
        XCTAssertTrue(d.requests.isEmpty)
        d.model.dismiss()
        d.elapsed += 40
        XCTAssertTrue(desktop.enableAutoQuit(d.binding))
        XCTAssertEqual(d.requests, [801])
        XCTAssertNotNil(d.model.attention)

        // This time the app actually declined. Changing modes must not retry it.
        d.model.configure(.remind)
        d.elapsed += 40
        XCTAssertTrue(desktop.enableAutoQuit(d.binding))
        XCTAssertEqual(d.requests, [801])
    }

    @MainActor
    func testInitiallyUndatedControllerStaysManualAfterMetadataAndEnumerationRecover() async throws {
        let d = try scenario()
        d.model.configure(.quit, selected: d.binding)
        d.scan([d.chat(), d.controller(dated: false)])
        XCTAssertNotNil(d.model.prompt)
        d.model.dismiss()
        d.scan([d.chat(), d.controller()], after: 31)
        XCTAssertTrue(d.requests.isEmpty)
        d.scan([d.chat()], after: 2)
        d.scan([d.chat(), d.controller()], after: 2)
        XCTAssertTrue(d.requests.isEmpty)
        XCTAssertNotNil(d.model.attention)
    }

    @MainActor
    func testEmptyOrIncompleteSnapshotsDoNotRearmRejectedInstance() async throws {
        let d = try scenario()
        d.model.configure(.quit, selected: d.binding)
        let original = [d.chat(), d.controller()]
        d.scan(original)
        XCTAssertEqual(d.requests, [801])
        for gap in [[], [d.chat(), d.controller(dated: false)],
                    [d.chat(), d.controller(nil)], [d.chat(), d.controller(-1)]] {
            d.model.dismiss()
            d.scan(gap, after: 31)
            d.scan(original, after: 1)
            XCTAssertEqual(d.requests, [801])
        }
    }

    @MainActor
    func testPartialEnumerationDoesNotRearmTheSameDatedController() async throws {
        let d = try scenario()
        d.model.configure(.quit, selected: d.binding)
        d.scan([d.chat(), d.controller()])
        d.model.dismiss()
        d.scan([d.chat()], after: 32)
        d.scan([d.chat(), d.controller()], after: 2)
        XCTAssertEqual(d.requests, [801])
        XCTAssertEqual(d.model.attention, .rejected)
    }

    @MainActor
    func testMissingLaunchDateIsNotEvidenceOfExit() async throws {
        let d = try scenario()
        d.accepts = true
        d.model.configure(.quit, selected: d.binding)
        d.scan([d.chat(), d.controller()])
        XCTAssertTrue(d.model.requested)
        d.scan([d.chat(), d.controller(dated: false)], after: 1)
        XCTAssertFalse(d.events.contains(.controllerNoLongerListed))
        d.model.configure(.observe)
    }

    @MainActor
    func testCooldownFollowsElapsedTimeAcrossWallClockJumps() async throws {
        let d = try scenario()
        d.model.configure(.quit, selected: d.binding)
        d.scan([d.chat(), d.controller()])
        d.model.dismiss()
        d.scan([d.chat(), d.controller(802)], after: 1, clockShift: 3600)
        XCTAssertEqual(d.requests, [801])
        XCTAssertNotNil(d.model.prompt)
        d.scan([d.chat(), d.controller(803)], after: 30, clockShift: -3600)
        XCTAssertEqual(d.requests, [801, 803])
    }

    @MainActor
    func testHostRemindersAreOptionalAndNeverAuthorizeQuit() async throws {
        let d = try scenario()
        XCTAssertFalse(d.model.hostReminders)
        for name in ["Codex", "ChatGPT"] {
            let host = AppInfo(bundleID: "com.openai." + name.lowercased(), name: name,
                               executable: name, processID: 901, launchDate: d.launch)
            let apps = [d.chat(), host]
            d.model.setHostReminders(false)
            d.scan(apps)
            XCTAssertNil(d.model.prompt)
            d.model.setHostReminders(true)
            d.scan(apps)
            XCTAssertNotNil(d.model.prompt)
            d.model.dismiss()
            d.scan(apps, after: 31)
            XCTAssertNil(d.model.prompt)
            d.model.configure(.quit, selected: d.binding)
            d.scan(apps)
            XCTAssertTrue(d.requests.isEmpty)
            d.model.configure(.observe)
            d.scan(apps)
            XCTAssertNil(d.model.prompt)
            d.model.configure(.remind)
            d.scan([d.chat()])
        }
        XCTAssertTrue(d.makeModel().hostReminders)
    }

    @MainActor
    func testFrontRemindersRequireOptInAndASeparateActivationAfterFifteenSeconds() async throws {
        let d = try scenario()
        let back = [d.chat(), d.controller()]
        let front = [d.chat(front: true), d.controller()]
        XCTAssertFalse(d.model.frontReminders)
        d.scan(back)
        XCTAssertNotNil(d.model.prompt)
        d.model.dismiss()
        d.scan(front, after: 20)
        XCTAssertNil(d.model.prompt)
        d.model.setFrontReminders(true)
        XCTAssertTrue(d.makeModel().frontReminders)
        d.scan(back)
        d.model.dismiss()
        d.scan(front, after: 16)
        XCTAssertNotNil(d.model.prompt)
        d.model.dismiss()
        d.scan(back)
        d.scan(front, after: 14)
        XCTAssertNil(d.model.prompt)
        d.scan(back)
        d.scan(front, after: 1)
        XCTAssertNotNil(d.model.prompt)
        d.model.dismiss()
        d.scan(front, after: 30)
        XCTAssertNil(d.model.prompt)
        XCTAssertTrue(d.requests.isEmpty)
    }

    @MainActor
    func testTransientMissingLaunchDateDoesNotLookLikeARestart() async throws {
        let d = try scenario()
        d.scan([d.chat(), d.controller()])
        XCTAssertNotNil(d.model.prompt)
        d.model.dismiss()
        d.scan([d.chat(), d.controller(dated: false)], after: 1)
        XCTAssertNil(d.model.prompt)
        d.scan([d.chat(), d.controller()], after: 1)
        XCTAssertNil(d.model.prompt)
        XCTAssertEqual(d.events.filter { $0 == .guardPrompt }.count, 1)

        let restarted = AppInfo(bundleID: d.binding.controller.identifier, executable: "Skydive",
                                processID: 801, launchDate: d.launch.addingTimeInterval(1))
        d.scan([d.chat(), restarted], after: 1)
        XCTAssertNotNil(d.model.prompt)
        XCTAssertEqual(d.events.filter { $0 == .guardPrompt }.count, 2)
        XCTAssertTrue(d.requests.isEmpty)
    }

    @MainActor
    func testNewControllerOrHelperRearmsReminderButReorderingDoesNot() async throws {
        let d = try scenario()
        let helper = AppInfo(bundleID: "example.Helper", executable: "SkydiveHelper",
                             processID: 803, launchDate: d.launch)
        for apps in [[d.chat(), d.controller()], [d.chat(), d.controller(802)],
                     [d.chat(), d.controller(802), helper]] {
            d.scan(apps, after: 31)
            XCTAssertNotNil(d.model.prompt)
            d.model.dismiss()
            d.scan(Array(apps.reversed()), after: 1)
            XCTAssertNil(d.model.prompt)
        }
        XCTAssertTrue(d.requests.isEmpty)
    }

    @MainActor
    func testChangedBoundExecutableOrMissingDenialOnlyWarns() async throws {
        let d = try scenario()
        d.model.configure(.quit, selected: d.binding)
        d.scan([d.chat(), d.controller(executable: "Renamed Controller")])
        XCTAssertNotNil(d.model.prompt)
        d.model.dismiss()
        var policy = Policy()
        policy.remove(Policy.exampleID)
        d.scan([d.chat(), d.controller(802)], after: 31, policy: policy)
        XCTAssertNotNil(d.model.prompt)
        XCTAssertTrue(d.requests.isEmpty)
    }

    @MainActor
    func testResumePreservesPendingReminderButDoesNotReviveDismissedOne() async throws {
        let d = try scenario()
        let apps = [d.chat(), d.controller()]
        d.scan(apps)
        XCTAssertNotNil(d.model.prompt)
        for pending in [true, false] {
            if !pending { d.model.dismiss() }
            d.model.setPaused(true)
            d.scan([d.chat()], after: 30)
            d.model.setPaused(false)
            d.scan(apps)
            XCTAssertEqual(d.model.prompt != nil, pending)
        }
        XCTAssertEqual(d.events.filter { $0 == .guardPrompt }.count, 1)
        XCTAssertTrue(d.requests.isEmpty)
    }

    @MainActor
    func testPausedSessionAndRevokedModeNeverDispatchNewRequests() async throws {
        let d = try scenario()
        d.accepts = true
        d.model.configure(.quit, selected: d.binding)
        d.scan([d.chat(), d.controller()])
        XCTAssertTrue(d.model.requested)
        d.model.setPaused(true)
        XCTAssertTrue(d.model.isPaused)
        d.scan([d.chat(), d.controller(802)], after: 31)
        XCTAssertEqual(d.requests, [801])
        d.model.configure(.observe)
        d.model.setPaused(false)
        XCTAssertFalse(d.model.isPaused)
        d.scan([d.chat(), d.controller(803)], after: 31)
        XCTAssertNil(d.model.prompt)
        XCTAssertFalse(d.model.requested)
        d.model.configure(.remind)
        d.scan([d.chat(), d.controller(804)], after: 31)
        XCTAssertNotNil(d.model.prompt)
        XCTAssertEqual(d.requests, [801])
    }
}
