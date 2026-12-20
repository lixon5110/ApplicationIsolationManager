import Foundation
import IsolationCore
import XCTest
@testable import IsolationMenu

final class PreflightTests: XCTestCase {
    private let chat = AppInfo(bundleID: Policy.exampleID, name: "WeChat")
    private let other = AppInfo(bundleID: "local.Other", name: "Something Else")
    private let controller = AppInfo(bundleID: "example.Controller", name: "SkydiveHelper")
    private let host = AppInfo(bundleID: "com.openai.codex", name: "Codex")

    private func check(_ apps: [AppInfo], policy: Policy = .init(), ids: Set<String> = [],
                       state: PreflightReport.GuardState = .init(), review: ConfigurationReview? = nil,
                       checking: Bool = false, expired: Bool = false,
                       damaged: Bool = false, masked: Bool = false) -> PreflightReport {
        .init(snapshot: .init(apps, policy: policy, binding: state.binding), policy: policy, confirmedIDs: ids,
              state: state, review: review, checking: checking, expired: expired, damaged: damaged, masked: masked)
    }

    private func matching(_ policy: Policy) throws -> ConfigurationReview {
        let bytes = Data(try policy.fragment().utf8)
        return ConfigurationCheck.assessment(bytes, policy: policy)
    }

    func testExampleOrUnrelatedSelectionDoesNotVerifyInstalledChat() throws {
        var policy = Policy()
        try policy.add(Rule("local.Other", .deny))
        let review = try matching(policy)
        let report = check([chat, other], policy: policy, ids: ["local.Other"], review: review)
        XCTAssertEqual(report.target, .unverified)
        XCTAssertEqual(report.file, .unverified)
        let known = check([other], policy: policy, ids: [Policy.exampleID], review: review)
        XCTAssertEqual(known.target, .selected)
        XCTAssertEqual(known.file, .denied)
        XCTAssertEqual(known.control, .unseen)
    }

    func testBindingProvidesAnExactCustomIdentifierBeforeLaunch() throws {
        let id = "example.LocalChat"
        let binding = try XCTUnwrap(ControllerBinding(
            chat: .init(identifier: id, executable: "WeChat", team: "ABCDE12345", path: "/Applications/WeChat.app"),
            controller: .init(identifier: "example.Controller", executable: "Skydive", team: "ZYXWV98765",
                              path: "/Applications/Skydive.app")))
        var policy = Policy()
        try policy.replace(Policy.exampleID, with: Rule(id, .deny))
        let review = try matching(policy)
        let state = PreflightReport.GuardState(binding: binding)
        let report = check([other], policy: policy, state: state, review: review)
        XCTAssertEqual(report.target, .bound)
        XCTAssertEqual(report.file, .denied)
        XCTAssertEqual(check([other], state: state).target, .missing)
        XCTAssertEqual(check([other], policy: policy, ids: [id]).target, .unverified)
        let running = AppInfo(bundleID: id, name: "WeChat")
        XCTAssertEqual(check([running], policy: policy, ids: [id]).target, .selected)
        XCTAssertEqual(check([chat, running], policy: policy, state: state).target, .conflicting)
        let renamed = AppInfo(bundleID: binding.identifier, name: "Other")
        XCTAssertEqual(check([renamed], policy: policy, state: state).control, .candidate)
    }

    func testCaseVariantAndUnidentifiedTargetRequireManualReview() throws {
        let unknown = AppInfo(bundleID: nil, name: "WeChat")
        let variant = AppInfo(bundleID: Policy.exampleID.lowercased())
        for app in [unknown, variant] {
            let report = check([app], ids: [Policy.exampleID], review: try matching(Policy()))
            XCTAssertEqual(report.target, .conflicting)
            XCTAssertEqual(report.file, .unverified)
        }
    }

    func testLiveStatusDistinguishesHostObserverAndController() throws {
        var policy = Policy()
        try policy.add(Rule("local.Other", .observer))
        XCTAssertEqual(check([host]).control, .host)
        XCTAssertEqual(check([chat, host]).control, .host)
        XCTAssertEqual(check([other, host], policy: policy).control, .watched)
        XCTAssertEqual(check([controller, host]).control, .candidate)
        XCTAssertEqual(check([other], state: .init(attention: .related)).control, .watched)
        XCTAssertEqual(check([other], state: .init(overlap: true)).control, .candidate)
        XCTAssertEqual(check([other], state: .init(requested: true)).control, .pending)
        let failed = check([controller], state: .init(attention: .notConfirmed, needsRebind: true))
        XCTAssertEqual(failed.control, .unresolved)
        XCTAssertTrue(failed.needsRebind)
    }

    func testUnavailableOrPausedTakesPrecedenceOverStaleObservations() {
        XCTAssertEqual(check([], state: .init(requested: true)).control, .unavailable)
        XCTAssertEqual(check([host], state: .init(paused: true)).control, .unavailable)
        XCTAssertEqual(check([controller], state: .init(attention: .inactive)).control, .unavailable)
    }

    func testOldOrIncompleteEvidenceCannotConfirmADeny() throws {
        var policy = Policy()
        let ids: Set<String> = [Policy.exampleID]
        let old = try matching(policy)
        XCTAssertEqual(check([other], ids: ids).file, .unchecked)
        XCTAssertEqual(check([other], ids: ids, review: old, checking: true).file, .checking)
        XCTAssertEqual(check([other], ids: ids, review: old, expired: true).file, .expired)
        XCTAssertEqual(check([other], ids: ids, review: .init(.matches)).file, .different)
        XCTAssertEqual(check([other], ids: ids, review: .init(.invalidFile)).file, .different)
        let damaged = check([other], ids: ids, review: old, damaged: true)
        XCTAssertEqual(damaged.target, .damaged)
        XCTAssertEqual(damaged.file, .incomplete)
        try policy.add(Rule("local.Other", .deny))
        XCTAssertEqual(check([other], policy: policy, ids: ids, review: old).file, .different)
        policy.restrictOthers = true
        XCTAssertEqual(check([other], policy: policy, ids: ids, review: old).file, .incomplete)
        var empty = Policy()
        empty.remove(Policy.exampleID)
        XCTAssertEqual(check([other], policy: empty).target, .missing)
    }

    func testFileConflictsAreVisibleEvenWhenTheTargetIsExplicitlyDenied() throws {
        var policy = Policy()
        let text = try policy.fragment().replacingOccurrences(of: "\"deny\"", with: "\"allow\"")
        let opposite = ConfigurationCheck.assessment(Data(text.utf8), policy: policy)
        XCTAssertEqual(check([other], review: opposite).file, .allowed)
        policy.restrictOthers = true
        try policy.add(Rule("local.Allowed", .allow))
        let source = try policy.fragment() + "\"local.Extra\" = \"allow\"\n"
        let extra = ConfigurationCheck.assessment(Data(source.utf8), policy: policy)
        XCTAssertEqual(extra.result, .extraAllowedApp)
        XCTAssertEqual(check([other], policy: policy, ids: [Policy.exampleID], review: extra).file, .different)
    }

    func testHiddenChecklistRetainsOnlyTheManualStepsAndGenericFindings() throws {
        let report = check([chat, host, controller], ids: [Policy.exampleID], review: try matching(Policy()), masked: true)
        XCTAssertEqual(report.instructions.count, 3)
        XCTAssertTrue(report.instructions[0].contains("Stop"))
        XCTAssertTrue(report.instructions[0].contains("Esc"))
        XCTAssertTrue(report.instructions[2].contains("Always-allowed apps"))
        XCTAssertTrue(report.instructions[2].contains("Locked use"))
        let visible = [report.title, report.controlText, report.targetText, report.fileText,
                       report.instructions.joined(), String(describing: report)].joined().lowercased()
        for name in ["微信", "wechat", "chatgpt", "codex", "skydive", "example.controller",
                     Policy.exampleID.lowercased(), "com.openai"] {
            XCTAssertFalse(visible.contains(name))
        }
    }
}
