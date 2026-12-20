import Foundation
import XCTest
@testable import IsolationCore

final class MonitorTests: XCTestCase {
    let regular = AppInfo(bundleID: "org.example.regular", isActive: true)
    let host = AppInfo(bundleID: nil, name: "ChatGPT")
    let agent = AppInfo(bundleID: nil, executable: "SkydiveHelper")
    let target = AppInfo(bundleID: Policy.exampleID)
    let front = AppInfo(bundleID: Policy.exampleID, isActive: true)

    func snapshot(_ apps: [AppInfo]) -> Observation {
        Observation(apps, policy: Policy())
    }

    func testStatesAndOrdering() {
        XCTAssertEqual(snapshot([]).state, .unavailable)
        XCTAssertEqual(snapshot([regular]).state, .noMatch)
        XCTAssertEqual(snapshot([host]).state, .agentOnly)
        XCTAssertEqual(snapshot([agent]).state, .agentOnly)
        XCTAssertEqual(snapshot([target]).state, .targetOnly)
        XCTAssertEqual(snapshot([target, host]).state, .coexistence)
        XCTAssertEqual(snapshot([agent, front]).state, .targetInFront)
        XCTAssertEqual(snapshot([front, agent]), snapshot([agent, front]))
    }

    func testNoSubstringRules() {
        XCTAssertEqual(snapshot([
            AppInfo(bundleID: "com.example.skydive", name: "Skydive Notes"),
            AppInfo(bundleID: Policy.exampleID + ".unrelated")
        ]).state, .noMatch)
    }

    func testUnverifiedIdentitiesTriggerWarningWithoutGeneratingRules() {
        for item in [AppInfo(bundleID: nil, name: "微信"),
                     AppInfo(bundleID: Policy.exampleID.lowercased()),
                     AppInfo(bundleID: "test.variant", executable: "WeChat")] {
            let state = snapshot([item, host])
            XCTAssertEqual(state.unverifiedTargetCount, 1)
            XCTAssertEqual(state.targetCount, 1)
            XCTAssertEqual(state.agentCount, 0)
            XCTAssertEqual(state.hostOnlyCount, 1)
            XCTAssertTrue(state.conflict)
        }
    }

    func testExplicitObserverAndCustomTarget() throws {
        var policy = Policy()
        try policy.add(Rule("org.example.Agent", .observer))
        try policy.add(Rule("org.example.Private", .deny))
        let apps = [AppInfo(bundleID: "org.example.Agent", name: "Codex"),
                    AppInfo(bundleID: "org.example.Private"), regular]
        let state = Observation(apps, policy: policy)
        XCTAssertTrue(state.conflict)
        XCTAssertEqual(state.agentCount, 1)
        XCTAssertEqual(state.hostOnlyCount, 0)
        let uncertain = Observation([AppInfo(bundleID: "org.example.private"),
                                     AppInfo(bundleID: nil, executable: "Codex Computer Use")], policy: policy)
        XCTAssertTrue(uncertain.conflict)
        XCTAssertEqual(uncertain.unverifiedTargetCount, 1)
        XCTAssertEqual(uncertain.matches.map(\.evidence), [.caseVariant, .name])
        policy.remove("org.example.Private")
        XCTAssertEqual(Observation(apps, policy: policy).state, .agentOnly)
    }

    func testNoAlertStormAndRearmOnReturn() {
        let overlap = snapshot([target, host])
        let confirmed = snapshot([target, host, agent])
        let foreground = snapshot([front, agent])
        XCTAssertTrue(overlap.shouldAlert(after: Observation()))
        XCTAssertFalse(overlap.shouldAlert(after: overlap))
        XCTAssertTrue(confirmed.shouldAlert(after: overlap))
        XCTAssertTrue(foreground.shouldAlert(after: confirmed))
        XCTAssertFalse(foreground.shouldAlert(after: foreground))
        XCTAssertFalse(confirmed.shouldAlert(after: foreground))
        XCTAssertFalse(snapshot([agent]).shouldAlert(after: foreground))
        XCTAssertTrue(foreground.shouldAlert(after: snapshot([agent])))
    }

    func testMultipleInstancesAndLargeSnapshots() {
        let many = Array(repeating: regular, count: 2_000) + [target, front, agent, agent]
        let result = snapshot(many)
        XCTAssertEqual(result.state, .targetInFront)
        XCTAssertEqual(result.targetCount, 2)
        XCTAssertEqual(result.agentCount, 2)
        XCTAssertEqual(result.unverifiedTargetCount, 0)
    }

    func testJournalCapacityNewestFirstAndClear() {
        var journal = Journal()
        for i in 0..<121 {
            journal.append(.exportFailed, at: Date(timeIntervalSince1970: TimeInterval(i)))
        }
        XCTAssertEqual(journal.entries.count, 100)
        XCTAssertEqual(journal.entries.first?.time.timeIntervalSince1970, 120)
        XCTAssertEqual(journal.entries.last?.time.timeIntervalSince1970, 21)
        XCTAssertEqual(Set(journal.entries.map(\.id)).count, 100)
        journal.clear()
        XCTAssertTrue(journal.entries.isEmpty)
    }
}
