import Foundation
import XCTest
@testable import IsolationCore

final class BackupTests: XCTestCase {
    private func fixture() throws -> Policy {
        var policy = Policy()
        try policy.add(Rule("local.Agent", .observer))
        try policy.add(Rule("local.Control", .allow))
        policy.restrictOthers = true
        policy.audibleAlert = true
        return policy
    }

    func testOnlyPortableFieldsSurviveRoundTrip() throws {
        let policy = try fixture()
        let data = try RuleBackup(policy).encoded()
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["format", "version", "restrictOthers", "rules"])
        let restored = try RuleBackup(decoding: data)
        XCTAssertEqual(restored, RuleBackup(policy))
        XCTAssertEqual(try restored.encoded(), data)
        let original = Policy()
        let plan = RuleRestore(current: original, proposed: restored)
        let next = try plan.applying(to: original)
        XCTAssertEqual(next.rules, policy.rules)
        XCTAssertTrue(next.restrictOthers)
        XCTAssertFalse(next.audibleAlert)
        XCTAssertTrue(plan.needsExtraReview)
        XCTAssertTrue(plan.changesDefault)
        XCTAssertEqual(plan.changes.map(\.id), ["local.Agent", "local.Control"])
        XCTAssertEqual(try plan.undoing(in: next), original)
        XCTAssertTrue(RuleRestore(current: next, proposed: restored).isUnchanged)
    }

    func testDoNotOverwriteOrReadUnsupportedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("rules.json")
        let link = root.appendingPathComponent("linked.json")
        let backup = try RuleBackup(fixture())
        try backup.save(to: file)
        XCTAssertEqual(try RuleBackup(reading: file), backup)
        XCTAssertThrowsError(try RuleBackup(Policy()).save(to: file))
        XCTAssertEqual(try Data(contentsOf: file), try backup.encoded())
        XCTAssertThrowsError(try backup.save(to: root.appendingPathComponent("config.toml")))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try RuleBackup(reading: link))
        let large = Data(repeating: 32, count: RuleBackup.maximumBytes + 1)
        try large.write(to: file)
        XCTAssertThrowsError(try RuleBackup(reading: file))
        XCTAssertThrowsError(try RuleBackup(decoding: large))
    }

    func testUntrustedBackupsRevalidatedBeforeAnyChange() throws {
        let good = try RuleBackup(Policy()).encoded()
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: good) as? [String: Any])
        for replacement in ["version": 2 as Any, "format": "different" as Any, "restrictOthers": true as Any] {
            var bad = root
            bad[replacement.key] = replacement.value
            XCTAssertThrowsError(try RuleBackup(decoding: JSONSerialization.data(withJSONObject: bad)))
        }
        let rules: [[[String: String]]] = [
            [], [["id": "local.*", "role": "deny"]],
            [["id": "local.Test", "role": "allow"]],
            [["id": "local.Test", "role": "deny"], ["id": "LOCAL.test", "role": "observer"]],
            [["id": "local.Test", "role": "none"]],
            (0...RuleBackup.maximumRules).map { ["id": "local.T\($0)", "role": "deny"] }
        ]
        for value in rules {
            root["rules"] = value
            XCTAssertThrowsError(try RuleBackup(decoding: JSONSerialization.data(withJSONObject: root)))
        }
        XCTAssertThrowsError(try RuleBackup(decoding: Policy().encoded()))
    }

    func testStalePreviewOrUndoCannotReplaceNewRules() throws {
        var current = Policy()
        let plan = try RuleRestore(current: current, proposed: RuleBackup(fixture()))
        current.audibleAlert = true
        var result = try plan.applying(to: current)
        XCTAssertTrue(result.audibleAlert)
        try current.add(Rule("local.New", .deny))
        XCTAssertThrowsError(try plan.applying(to: current))
        try result.add(Rule("local.New", .deny))
        XCTAssertThrowsError(try plan.undoing(in: result))
    }

    func testWeakenedDenialsAndCaseChangesNeedReview() throws {
        let original = try fixture()
        var replacement = original
        try replacement.replace(Policy.exampleID, with: Rule(Policy.exampleID.lowercased(), .deny))
        let rename = RuleRestore(current: original, proposed: RuleBackup(replacement))
        XCTAssertTrue(rename.needsExtraReview)
        XCTAssertEqual(rename.changes.filter(\.removesDenial).map(\.id), [Policy.exampleID])
        let relaxed = RuleRestore(current: original, proposed: RuleBackup(Policy()))
        XCTAssertTrue(relaxed.needsExtraReview)
        var additional = Policy()
        try additional.add(Rule("local.New", .deny))
        XCTAssertFalse(RuleRestore(current: Policy(), proposed: RuleBackup(additional)).needsExtraReview)
    }
}
