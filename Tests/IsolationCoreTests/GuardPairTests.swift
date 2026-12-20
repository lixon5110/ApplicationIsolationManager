import Foundation
import XCTest
@testable import IsolationCore

final class GuardPairTests: XCTestCase {
    private let chatStart = Date(timeIntervalSince1970: 20)
    private let controllerStart = Date(timeIntervalSince1970: 40)
    private let binding = ControllerBinding(
        chat: SignedApp(identifier: Policy.exampleID, executable: "WeChat",
                        team: "ABCDE12345", path: "/Applications/WeChat.app"),
        controller: SignedApp(identifier: "example.Skydive", executable: "Skydive",
                              team: "ZYXWV98765", path: "/Applications/Skydive.app")
    )!

    private var target: AppInfo {
        AppInfo(bundleID: binding.chat.identifier, executable: binding.chat.executable,
                processID: 410, launchDate: chatStart)
    }

    private var controller: AppInfo {
        AppInfo(bundleID: binding.controller.identifier, executable: binding.controller.executable,
                processID: 840, launchDate: controllerStart)
    }

    private func plan(_ apps: [AppInfo], policy: Policy = Policy()) -> GuardPair.Plan {
        GuardPair(apps, policy: policy, binding: binding).plan(mode: .quit, binding: binding)
    }

    func testLaunchOrderNeverChangesAction() {
        XCTAssertEqual(binding.team, binding.controller.team)
        XCTAssertNotEqual(binding.team, binding.chat.team)
        for apps in [[target, controller], [controller, target]] {
            let pair = GuardPair(apps, policy: Policy(), binding: binding)
            XCTAssertTrue(pair.overlap)
            XCTAssertTrue(pair.hasExactChat)
            XCTAssertEqual(pair.plan(mode: .observe, binding: binding), .idle)
            XCTAssertEqual(pair.plan(mode: .remind, binding: binding), .prompt(.instruction))
            XCTAssertEqual(pair.plan(mode: .quit, binding: nil), .prompt(.unbound))
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding),
                           .quit(binding, .init(processID: 840, launched: controllerStart,
                                                chatPID: 410, chatLaunched: chatStart)))
        }
        XCTAssertEqual(plan([]), .idle)
        XCTAssertEqual(plan([target]), .idle)
        XCTAssertEqual(plan([controller]), .idle)
    }

    func testRestartOfEitherAppRequiresANewIdentityEvenIfPIDIsReused() {
        let original = plan([target, controller])
        let originalKeys = GuardPair([target, controller], policy: Policy(), binding: binding).riskKeys
        let launches: [(Int32, Date, Int32, Date)] = [
            (411, chatStart, 840, controllerStart),
            (410, chatStart.addingTimeInterval(0.001), 840, controllerStart),
            (410, chatStart, 841, controllerStart),
            (410, chatStart, 840, controllerStart.addingTimeInterval(0.001))
        ]
        for (chatPID, chatLaunch, pid, launch) in launches {
            let chat = AppInfo(bundleID: binding.chat.identifier, executable: binding.chat.executable,
                               processID: chatPID, launchDate: chatLaunch)
            let app = AppInfo(bundleID: binding.controller.identifier, executable: binding.controller.executable,
                              processID: pid, launchDate: launch)
            let next = plan([chat, app])
            XCTAssertNotEqual(next, original)
            let fresh = GuardPair([chat, app], policy: Policy(), binding: binding).riskKeys
            XCTAssertNotEqual(fresh, originalKeys)
            XCTAssertTrue(fresh.contains { $0.reconciling(originalKeys).isNew })
            XCTAssertFalse(fresh.contains { $0.reconciling(fresh).isNew })
            XCTAssertEqual(next, .quit(binding, .init(processID: pid, launched: launch,
                                                       chatPID: chatPID, chatLaunched: chatLaunch)))
        }
        let sparse = GuardPair([AppInfo(bundleID: binding.identifier, executable: "Skydive", processID: 840)],
                               policy: Policy(), binding: binding).riskKeys
        let latest = GuardPair([controller], policy: Policy(), binding: binding).riskKeys
        let merged = sparse.map { $0.reconciling(originalKeys) }
        XCTAssertEqual(Set(merged.map(\.key)), latest)
        XCTAssertFalse(merged.contains { $0.isNew })
        XCTAssertFalse(latest.contains { $0.reconciling(sparse).isNew })
        let anonymous = GuardPair([AppInfo(bundleID: nil, name: "Skydive")], policy: Policy()).riskKeys
        XCTAssertTrue(anonymous.contains { $0.reconciling(latest).isNew })
        XCTAssertFalse(anonymous.contains { $0.reconciling(anonymous).isNew })
    }

    func testHostsCanOnlyWarnWhenEnabledAndComputerUseOnlyPrompts() {
        for host in [AppInfo(bundleID: nil, executable: "Codex"), AppInfo(bundleID: nil, name: "ChatGPT"),
                     AppInfo(bundleID: "com.openai.codex"), AppInfo(bundleID: "com.openai.chatgpt")] {
            let pair = GuardPair([target, host], policy: Policy(), binding: binding)
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding), .idle)
            XCTAssertEqual(pair.plan(mode: .observe, binding: binding, includeHosts: true), .idle)
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding, includeHosts: true), .prompt(.hostOnly))
        }
        let related = AppInfo(bundleID: "example.Agent", name: "Codex Computer Use")
        XCTAssertEqual(plan([target, related]), .prompt(.related))
        XCTAssertEqual(plan([related]), .idle)
    }

    func testUserRulesAloneCannotMakeAnApplicationEligibleForQuit() throws {
        var policy = Policy()
        try policy.add(Rule("example.OtherAgent", .observer))
        try policy.add(Rule("example.OtherTarget", .deny))
        let observer = AppInfo(bundleID: "example.OtherAgent", executable: "Other", processID: 840,
                               launchDate: controllerStart)
        let denied = AppInfo(bundleID: "example.OtherTarget", executable: "Other", processID: 410,
                             launchDate: chatStart)
        XCTAssertEqual(plan([target, observer], policy: policy), .prompt(.related))
        XCTAssertEqual(plan([denied, controller], policy: policy), .prompt(.related))
        XCTAssertEqual(plan([denied, observer], policy: policy), .prompt(.related))
        let similarlyNamed = AppInfo(bundleID: "example.OtherTarget", executable: "WeChat",
                                     processID: 410, launchDate: chatStart)
        XCTAssertEqual(plan([similarlyNamed, controller], policy: policy), .prompt(.ambiguous))
    }

    func testSimilarNamesAndSingleProcessesCannotCreateAConflict() {
        for name in ["Skydive Notes", "SkydiveWeChatGuard", "Skydive Guard for WeChat",
                     "Skydive 微信守护", "Skydive Helper (Renderer)"] {
            let app = AppInfo(bundleID: "example.Host", name: name)
            XCTAssertEqual(plan([target, app]), .idle, name)
        }
        let single = AppInfo(bundleID: Policy.exampleID, name: "Skydive")
        XCTAssertFalse(GuardPair([single], policy: Policy()).overlap)
    }

    func testLooseNamesAndMissingDenyCannotAuthorizeQuit() throws {
        for app in [AppInfo(bundleID: "local.Variant", name: "微信"),
                    AppInfo(bundleID: nil, name: "WeChat"),
                    AppInfo(bundleID: Policy.exampleID.lowercased(), executable: "WeChat")] {
            XCTAssertEqual(plan([app, controller]), .prompt(.unverifiedChat))
        }
        var policy = Policy()
        policy.remove(Policy.exampleID)
        XCTAssertEqual(plan([target, controller], policy: policy), .prompt(.unverifiedChat))
        try policy.add(Rule("local.Variant", .deny))
        try policy.add(Rule(Policy.exampleID, .allow))
        XCTAssertEqual(plan([target, controller], policy: policy), .prompt(.unverifiedChat))
    }

    func testMissingOrInvalidProcessIdentityOnEitherSidePreventsQuit() {
        let incomplete: [(Int32?, Date?)] = [(nil, chatStart), (-1, chatStart), (0, chatStart),
                                            (1, chatStart), (900, nil)]
        for (pid, launch) in incomplete {
            let app = AppInfo(bundleID: binding.controller.identifier, executable: binding.controller.executable,
                              processID: pid, launchDate: launch)
            let chat = AppInfo(bundleID: binding.chat.identifier, executable: binding.chat.executable,
                               processID: pid, launchDate: launch)
            XCTAssertEqual(plan([target, app]), .prompt(.ambiguous))
            XCTAssertEqual(plan([chat, controller]), .prompt(.ambiguous))
        }
        let samePID = AppInfo(bundleID: binding.controller.identifier, executable: binding.controller.executable,
                              processID: target.processID, launchDate: controllerStart)
        XCTAssertEqual(plan([target, samePID]), .prompt(.ambiguous))
    }

    func testBoundBundleWithDifferentExecutableCannotDisappearOrBeTargeted() {
        for name in ["Codex", "UpdatedProgram"] {
            let changed = AppInfo(bundleID: binding.controller.identifier, executable: name,
                                  processID: 840, launchDate: controllerStart)
            XCTAssertEqual(plan([target, changed]), .prompt(.changed))
        }
        let changedChat = AppInfo(bundleID: binding.chat.identifier, executable: "OtherChat",
                                  processID: 410, launchDate: chatStart)
        XCTAssertEqual(plan([changedChat, controller]), .prompt(.changed))
    }

    func testMultipleInstancesAndAdditionalControllersOnlyPrompt() throws {
        let secondChat = AppInfo(bundleID: binding.chat.identifier, executable: binding.chat.executable,
                                 processID: 411, launchDate: chatStart)
        let secondController = AppInfo(bundleID: binding.controller.identifier, executable: binding.controller.executable,
                                       processID: 841, launchDate: controllerStart)
        for other in [secondChat, secondController, AppInfo(bundleID: nil, name: "Skydive Helper")] {
            XCTAssertEqual(plan([target, other, controller]), .prompt(.ambiguous))
        }
        let helper = SignedApp(identifier: "example.SkydiveHelper", executable: "SkydiveHelper",
                               team: binding.controller.team, path: "/Applications/SkydiveHelper.app")
        let otherBinding = try XCTUnwrap(ControllerBinding(chat: binding.chat, controller: helper))
        let other = AppInfo(bundleID: helper.identifier, executable: helper.executable,
                            processID: 839, launchDate: controllerStart)
        for selected in [binding, otherBinding] {
            let pair = GuardPair([target, controller, other], policy: Policy(), binding: selected)
            XCTAssertEqual(pair.plan(mode: .quit, binding: selected), .prompt(.ambiguous))
        }
        let onlyHelper = GuardPair([target, other], policy: Policy(), binding: otherBinding)
        XCTAssertEqual(onlyHelper.plan(mode: .quit, binding: otherBinding),
                       .quit(otherBinding, .init(processID: 839, launched: controllerStart,
                                                 chatPID: 410, chatLaunched: chatStart)))
        XCTAssertEqual(plan([target, other]), .prompt(.ambiguous))
    }

    func testBothIdentitiesHaveDistinctRolesAndStrictFields() {
        let chat = binding.chat
        let app = binding.controller
        XCTAssertFalse(chat.validController)
        XCTAssertFalse(app.validWeChat)
        XCTAssertNil(ControllerBinding(chat: app, controller: chat))
        XCTAssertNil(ControllerBinding(chat: chat, controller: chat))
        for name in ["Skydive", "SkydiveHelper", "Skydive Helper"] {
            XCTAssertTrue(SignedApp(identifier: app.identifier, executable: name, team: app.team,
                                    path: app.path).validController, name)
        }
        for name in ["WeChat", "微信", "Codex", "ChatGPT", "Skydive Helper Test", "SkydiveHelper\n"] {
            XCTAssertFalse(SignedApp(identifier: app.identifier, executable: name, team: app.team,
                                     path: app.path).validController, name)
        }
        for id in ["com.openai.codex", "com.openai.chatgpt", "com.tencent.xinWeChat", "com.apple.finder",
                   "local.aim.Manager", "com.example.WeChat", "app.invalid\""] {
            XCTAssertFalse(SignedApp(identifier: id, executable: app.executable, team: app.team,
                                     path: app.path).validController, id)
        }
        for team in ["", "lowercase0", "ABCDE1234!", "ABCDE12345 ", "ABCDE1234\""] {
            XCTAssertFalse(SignedApp(identifier: app.identifier, executable: app.executable, team: team,
                                     path: app.path).validController, team)
            XCTAssertFalse(SignedApp(identifier: chat.identifier, executable: chat.executable, team: team,
                                     path: chat.path).validWeChat, team)
        }
    }

    func testOtherwiseValidInstallationsCannotSharePathIdentifierOrTeam() {
        let chat = SignedApp(identifier: "example.Shared", executable: "WeChat", team: binding.chat.team,
                             path: "/Applications/微信.app")
        let app = binding.controller
        XCTAssertTrue(chat.validWeChat)
        for other in [
            SignedApp(identifier: app.identifier, executable: app.executable, team: app.team,
                      path: chat.path.uppercased()),
            SignedApp(identifier: chat.identifier.uppercased(), executable: app.executable, team: app.team,
                      path: app.path),
            SignedApp(identifier: app.identifier, executable: app.executable, team: chat.team, path: app.path)
        ] {
            XCTAssertTrue(other.validController)
            XCTAssertNil(ControllerBinding(chat: chat, controller: other))
        }
    }

    func testBothPathsMustBeAbsoluteStandaloneBundlesWithoutAmbiguousComponents() {
        for path in ["", "Skydive.app", "~/Applications/Skydive.app", "file:///Applications/Skydive.app",
                     "/Applications/.app", "/" + String(repeating: "x", count: 4092) + ".app",
                     "/Applications/Skydive", "/Applications/Skydive.app/", "/Applications/Skydive.app/Contents",
                     "/Applications/Host.APP/Contents/Helpers/Skydive.app", "/Applications//Skydive.app",
                     "//Applications/Skydive.app", "/Applications/./Skydive.app", "/Applications/../Skydive.app",
                     "/Applications/A\nB.app", "/Applications/A\0B.app", "/Applications/A\u{202E}B.app"] {
            let chat = SignedApp(identifier: binding.chat.identifier, executable: binding.chat.executable,
                                 team: binding.chat.team, path: path)
            let app = SignedApp(identifier: binding.controller.identifier, executable: binding.controller.executable,
                                team: binding.controller.team, path: path)
            XCTAssertFalse(chat.validWeChat, path.debugDescription)
            XCTAssertFalse(app.validController, path.debugDescription)
        }
    }

    func testRestoredBindingsMustValidateBothAppsAndRejectLegacySingleAppData() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        XCTAssertEqual(try decoder.decode(ControllerBinding.self, from: encoder.encode(binding)), binding)
        let legacy = Data(#"{"identifier":"example.Skydive","executable":"Skydive","team":"ZYXWV98765"}"#.utf8)
        XCTAssertThrowsError(try decoder.decode(ControllerBinding.self, from: legacy))
        let forged = SignedApp(identifier: "com.apple.finder", executable: "Skydive",
                               team: binding.controller.team, path: binding.controller.path)
        for invalid in [["chat": binding.chat, "controller": forged],
                        ["chat": binding.controller, "controller": binding.controller]] {
            let restored = try decoder.decode(ControllerBinding.self, from: encoder.encode(invalid))
            XCTAssertFalse(restored.valid)
            let pair = GuardPair([target, controller], policy: Policy(), binding: restored)
            XCTAssertEqual(pair.plan(mode: .quit, binding: restored), .prompt(.unbound))
        }
    }
}
