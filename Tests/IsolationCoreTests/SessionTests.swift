import Foundation
import XCTest
@testable import IsolationCore

final class SessionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 10000)

    func testOneApplicationCannotTriggerAnOverlapWithItself() throws {
        var policy = Policy()
        try policy.add(Rule("org.example.Chat", .deny))
        try policy.add(Rule("org.example.Observer", .observer))
        let chat = AppInfo(bundleID: "org.example.Chat", name: "ChatGPT")
        let watcher = AppInfo(bundleID: "org.example.Observer", name: "微信")
        XCTAssertEqual(Observation([chat], policy: policy).state, .targetOnly)
        XCTAssertEqual(Observation([watcher], policy: policy).state, .agentOnly)
        let both = Observation([chat, watcher], policy: policy)
        XCTAssertTrue(both.conflict)
        XCTAssertEqual(both.matches.map(\.kind), [.target, .controller])
        XCTAssertEqual(both.matches.map(\.evidence), [.identifier, .identifier])
    }

    func testInstanceAggregationDoesNotLoseActiveOrUnverifiedEvidence() {
        let items = [
            AppInfo(bundleID: "org.example.host", name: "ChatGPT"),
            AppInfo(bundleID: Policy.exampleID.lowercased(), name: "WeChat"),
            AppInfo(bundleID: Policy.exampleID.lowercased(), name: "WeChat", isActive: true)
        ]
        let observed = Observation(items, policy: Policy())
        XCTAssertEqual(observed.matches.count, 2)
        XCTAssertEqual(observed.matches[0].instances, 2)
        XCTAssertEqual(observed.matches[0].evidence, .caseVariant)
        XCTAssertTrue(observed.matches[0].isActive)
        XCTAssertEqual(observed.targetCount, 2)
        XCTAssertEqual(observed.unverifiedTargetCount, 2)
        XCTAssertTrue(observed.hostOnly)
        XCTAssertEqual(observed.state, .targetInFront)
        XCTAssertEqual(Observation(items.reversed(), policy: Policy()), observed)
    }

    func testCandidatesDoNotExposeUnmatchedApps() {
        let snapshot = Observation([
            AppInfo(bundleID: "org.Unrelated.App", name: "Not in the list"),
            AppInfo(bundleID: nil, executable: "SkydiveHelper"),
            AppInfo(bundleID: nil, name: "微信"),
            AppInfo(bundleID: nil, name: "Codex")
        ], policy: Policy())
        XCTAssertEqual(snapshot.matches.map(\.name), ["微信", "SkydiveHelper", "Codex"])
        XCTAssertFalse(snapshot.hostOnly)
        XCTAssertEqual(Set(snapshot.matches.map(\.id)).count, 3)
        XCTAssertTrue(snapshot.matches.allSatisfy { $0.evidence == .name })
    }

    func testDisplayNameFallbackAndControlCharacters() {
        XCTAssertEqual(AppInfo(bundleID: "a.b", name: " \n  ").displayName, "a.b")
        XCTAssertEqual(AppInfo(bundleID: nil, name: "Al\nph\ra").displayName, "Alpha")
        XCTAssertEqual(AppInfo(bundleID: nil, name: String(repeating: "A", count: 512)).displayName.count, 96)
    }

    func testSessionCountsOnlyRisingEdgesAndHandlesClockChanges() {
        var session = Session()
        session.update(conflict: false, at: now)
        XCTAssertEqual(session.count, 0)
        session.update(conflict: true, at: now)
        session.update(conflict: true, at: now + 33)
        XCTAssertEqual(session.count, 1)
        XCTAssertEqual(session.elapsed(at: now + 61), 61)
        XCTAssertEqual(session.elapsed(at: now - 20), 0)
        session.update(conflict: false, at: now + 100)
        XCTAssertEqual(session.elapsed(at: now + 120), 0)
        XCTAssertNil(session.since)
        session.update(conflict: true, at: now + 200)
        XCTAssertEqual(session.count, 2)
    }

    func testMuteDeadlineAndCancelDoNotStopObservation() {
        var session = Session()
        session.silence(forMinutes: 15, at: now)
        session.update(conflict: true, at: now + 2)
        XCTAssertTrue(session.isMuted(at: now + 899))
        XCTAssertFalse(session.isMuted(at: now + 900))
        XCTAssertFalse(session.expireMute(at: now + 2))
        XCTAssertTrue(session.expireMute(at: now + 1000))
        XCTAssertFalse(session.expireMute(at: now + 1001))
        XCTAssertEqual(session.count, 1)
        session.silence(forMinutes: 60, at: now)
        session.silence(forMinutes: 0, at: now)
        XCTAssertNil(session.mutedUntil)
    }

    func testAtomicRuleEditing() throws {
        var policy = Policy()
        try policy.add(Rule("org.example.One", .allow))
        let seed = policy
        for id in ["com.tencent.xinwechat", "a..b"] {
            XCTAssertThrowsError(try policy.replace("org.example.One", with: Rule(id, .observer)))
            XCTAssertEqual(policy, seed)
        }
        XCTAssertThrowsError(try policy.replace("missing.key", with: Rule("a.b", .allow)))
        try policy.replace("org.example.One", with: Rule("org.example.ONE", .observer))
        XCTAssertEqual(policy.identifiers(.observer), ["org.example.ONE"])
        XCTAssertTrue(policy.identifiers(.allow).isEmpty)
    }

    func testFilterKeepsReverseOrderAndDoesNotModifyJournal() {
        var journal = Journal()
        journal.append(.badArchive)
        journal.append(.muted)
        journal.append(.state(.noMatch))
        journal.append(.state(.coexistence))
        XCTAssertEqual(journal.filtered(by: .warning).map(\.event), [.state(.coexistence), .badArchive])
        XCTAssertEqual(journal.filtered(by: .activity).map(\.event), [.state(.noMatch)])
        XCTAssertEqual(journal.filtered(by: .settings).map(\.event), [.muted])
        XCTAssertEqual(journal.filtered(by: nil).count, 4)
    }
}

extension SessionTests {
    func testForegroundPriorityAndStableOrderingAcrossWorkspaceRefreshes() throws {
        var policy = Policy()
        try policy.add(Rule("local.Zulu", .deny))
        try policy.add(Rule("local.Alpha", .deny))
        let apps = [
            AppInfo(bundleID: "local.agent", name: "SkydiveHelper"),
            AppInfo(bundleID: "local.Alpha"),
            AppInfo(bundleID: "local.Zulu", isActive: true),
            AppInfo(bundleID: Policy.exampleID),
            AppInfo(bundleID: "local.Zulu")
        ]
        let snapshot = IsolationCore.Observation(apps, policy: policy)
        XCTAssertEqual(snapshot.matches.compactMap(\.bundleID),
                       ["local.Zulu", Policy.exampleID, "local.Alpha", "local.agent"])
        XCTAssertEqual(snapshot.matches.first?.instances, 2)
        XCTAssertEqual(snapshot, IsolationCore.Observation(apps.reversed(), policy: policy))
        XCTAssertEqual(AppInfo(bundleID: nil, name: "\n\t", executable: "  ").displayName, "未知应用")
        XCTAssertEqual(AppInfo(bundleID: nil, name: nil, executable: "helper").displayName, "helper")
    }
}
