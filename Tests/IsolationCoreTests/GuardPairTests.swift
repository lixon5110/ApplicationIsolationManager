import Foundation
import XCTest
@testable import IsolationCore

final class GuardPairTests: XCTestCase {
    let when = Date(timeIntervalSince1970: 40)
    let target = AppInfo(bundleID: Policy.exampleID, executable: "WeChat")
    let binding = ControllerBinding(identifier: "example.Skydive", executable: "Skydive", team: "ABCDE12345")!
    var controller: AppInfo {
        AppInfo(bundleID: binding.identifier, executable: binding.executable, processID: 840, launchDate: when)
    }

    func testLaunchOrderNeverChangesAction() {
        for apps in [[target, controller], [controller, target]] {
            let pair = GuardPair(apps, policy: Policy())
            XCTAssertTrue(pair.overlap)
            XCTAssertTrue(pair.hasExactChat)
            XCTAssertEqual(pair.plan(mode: .observe, binding: binding), .idle)
            XCTAssertEqual(pair.plan(mode: .remind, binding: binding), .prompt(.instruction))
            XCTAssertEqual(pair.plan(mode: .quit, binding: nil), .prompt(.unbound))
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding),
                           .quit(binding, .init(processID: 840, launched: when)))
        }
    }

    func testHostAndSimilarNamesNeverTriggerSkydiveSpecificAction() {
        for name in ["Codex", "ChatGPT", "Codex Computer Use", "Skydive Notes", "SkydiveWeChatGuard",
                     "Skydive Guard for WeChat", "Skydive 微信守护", "Skydive Helper (Renderer)"] {
            let app = AppInfo(bundleID: "example.Host", name: name)
            let pair = GuardPair([target, app], policy: Policy())
            XCTAssertFalse(pair.overlap, name)
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding), .idle)
        }
        let single = AppInfo(bundleID: Policy.exampleID, name: "Skydive")
        XCTAssertFalse(GuardPair([single], policy: Policy()).overlap)
    }

    func testLooseNamesCanOnlyWarnUntilWeChatIDMatchesLocalDenial() throws {
        let weChat = AppInfo(bundleID: "local.Variant", name: "微信")
        for app in [weChat, AppInfo(bundleID: nil, name: "WeChat"),
                    AppInfo(bundleID: Policy.exampleID.lowercased())] {
            let pair = GuardPair([app, controller], policy: Policy())
            XCTAssertTrue(pair.overlap)
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding), .prompt(.unverifiedChat))
        }
        var policy = Policy()
        try policy.add(Rule("local.Variant", .deny))
        XCTAssertTrue(GuardPair([weChat, controller], policy: policy).hasExactChat)
        policy.remove(Policy.exampleID)
        XCTAssertEqual(GuardPair([target, controller], policy: policy).plan(mode: .quit, binding: binding),
                       .prompt(.unverifiedChat))
    }

    func testAmbiguousOrUnverifiedProcessNeverGetsAQuit() {
        let uncertain = [
            AppInfo(bundleID: binding.identifier, name: "Skydive", executable: "Codex", processID: 840, launchDate: when),
            AppInfo(bundleID: binding.identifier, executable: "Skydive", processID: 1, launchDate: when),
            AppInfo(bundleID: binding.identifier, executable: "Skydive", processID: 840),
            AppInfo(bundleID: binding.identifier, executable: "Skydive", launchDate: when),
            AppInfo(bundleID: "example.Other", executable: "Skydive", processID: 840, launchDate: when)
        ]
        for candidate in uncertain {
            let pair = GuardPair([target, candidate], policy: Policy())
            XCTAssertEqual(pair.plan(mode: .quit, binding: binding), .prompt(.ambiguous))
        }
        let duplicate = GuardPair([target, controller, controller], policy: Policy())
        XCTAssertEqual(duplicate.plan(mode: .quit, binding: binding), .prompt(.ambiguous))
    }

    func testControllerIdentityIsNarrowAndRecheckedAfterDecoding() throws {
        for name in ["Skydive", "SkydiveHelper", "Skydive Helper"] {
            XCTAssertNotNil(ControllerBinding(identifier: binding.identifier, executable: name, team: binding.team))
        }
        for name in ["WeChat", "微信", "Codex", "ChatGPT", "Skydive Helper Test", "SkydiveHelper\n"] {
            XCTAssertNil(ControllerBinding(identifier: binding.identifier, executable: name, team: binding.team))
        }
        for id in ["com.openai.codex", "com.openai.chatgpt", "com.tencent.xinWeChat", "com.apple.finder",
                   "local.aim.Manager", "com.example.WeChat", "app.invalid\""] {
            XCTAssertNil(ControllerBinding(identifier: id, executable: binding.executable, team: binding.team))
        }
        for team in ["", "lowercase0", "ABCDE1234!", "ABCDE12345 ", "ABCDE1234\""] {
            XCTAssertNil(ControllerBinding(identifier: binding.identifier, executable: binding.executable, team: team))
        }
        let forged = Data(#"{"identifier":"com.apple.finder","executable":"Skydive","team":"ABCDE12345"}"#.utf8)
        let restored = try JSONDecoder().decode(ControllerBinding.self, from: forged)
        XCTAssertFalse(restored.valid)
        XCTAssertEqual(GuardPair([target, controller], policy: Policy()).plan(mode: .quit, binding: restored),
                       .prompt(.unbound))
    }

    func testHelperDoesNotRedirectQuitToAnUnselectedController() throws {
        let app = AppInfo(bundleID: "example.other", executable: "SkydiveHelper",
                          processID: 839, launchDate: when)
        let pair = GuardPair([target, app, controller], policy: Policy())
        XCTAssertEqual(pair.plan(mode: .quit, binding: binding), .quit(binding, .init(processID: 840, launched: when)))
        let helper = try XCTUnwrap(ControllerBinding(identifier: "example.other", executable: "SkydiveHelper",
                                                    team: binding.team))
        XCTAssertEqual(pair.plan(mode: .quit, binding: helper), .quit(helper, .init(processID: 839, launched: when)))
        XCTAssertEqual(GuardPair([target, app], policy: Policy()).plan(mode: .quit, binding: binding),
                       .prompt(.ambiguous))
    }
}
