import Foundation
import XCTest
@testable import IsolationCore

final class PolicyTests: XCTestCase {
    func testDefaultPreservesOtherApps() throws {
        let policy = Policy()
        XCTAssertEqual(policy.identifiers(.deny), ["com.tencent.xinWeChat"])
        XCTAssertFalse(policy.audibleAlert)
        XCTAssertEqual(try policy.fragment(), """
        # Computer Use only. Review and merge. Skydive coverage is unverified.
        [computer_use.macos.bundle_ids]
        "com.tencent.xinWeChat" = "deny"

        """)
    }

    func testDormantAllowAndLocalObserversNotExported() throws {
        var policy = Policy()
        let baseline = try policy.fragment()
        try policy.add(Rule("test.Observer", .observer))
        try policy.add(Rule("test.Allowed", .allow))
        XCTAssertEqual(try policy.fragment(), baseline)
        policy.restrictOthers = true
        let text = try policy.fragment()
        XCTAssertTrue(text.contains("default_app_access = \"deny\""))
        XCTAssertTrue(text.contains("\"test.Allowed\" = \"allow\""))
        XCTAssertFalse(text.contains("Observer"))
        XCTAssertTrue(text.contains("\"com.tencent.xinWeChat\" = \"deny\""))
    }

    func testRefuseAllConflictingRolesIncludingCaseChange() {
        for role in Role.allCases {
            var policy = Policy()
            for id in [Policy.exampleID, Policy.exampleID.uppercased()] {
                XCTAssertThrowsError(try policy.add(Rule(id, role))) { error in
                    XCTAssertEqual(error as? PolicyError, .duplicate)
                }
                XCTAssertEqual(policy, Policy())
            }
        }
    }

    func testConservativeBundleIdentifier() {
        for id in ["x.0", "com.example.A-b", "net.example.1.0", "a." + String(repeating: "b", count: 253)] {
            XCTAssertTrue(Policy.validID(id))
        }
        for id in ["", "*", ".", ".app", "com.", "a..b", "com", "com.exam_ple",
                   "a.中", "com.test\n", "com.*", "/tmp/a.b", "a.b\u{0}",
                   "a.\"b", "a.b#c", "a.b ", " a.b", "a.b\n[bad]", "a.b\\c",
                   "a." + String(repeating: "b", count: 254)] {
            var policy = Policy()
            XCTAssertThrowsError(try policy.add(Rule(id, .allow))) { error in
                XCTAssertEqual(error as? PolicyError, .invalidIdentifier)
            }
        }
    }

    func testOnlyASCIISafePunctuationCanReachTOML() {
        for value in 0...127 {
            let character = Character(UnicodeScalar(value)!)
            let allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-."
            XCTAssertEqual(Policy.validID("org.b\(character)c"), allowed.contains(character))
        }
    }

    func testEmptyRuleSetsCannotExport() {
        var policy = Policy()
        policy.restrictOthers = true
        XCTAssertThrowsError(try policy.fragment()) {
            XCTAssertEqual($0 as? PolicyError, .missingAllow)
        }
        policy.remove(Policy.exampleID)
        XCTAssertThrowsError(try policy.fragment()) {
            XCTAssertEqual($0 as? PolicyError, .missingDeny)
        }
        policy.restrictOthers = false
        XCTAssertThrowsError(try policy.fragment())
    }

    func testExactRemovalDoesNotRemoveSimilarIDs() throws {
        var policy = Policy()
        try policy.add(Rule(Policy.exampleID + ".Helper", .deny))
        policy.remove(Policy.exampleID)
        XCTAssertEqual(policy.rules, [Rule(Policy.exampleID + ".Helper", .deny)])
        policy.remove("example.unlisted")
        XCTAssertEqual(policy.rules.count, 1)
    }

    func testStableRuleOrderAndPersistence() throws {
        var a = Policy()
        var b = Policy()
        let rules = [Rule("org.sample.Viewer", .observer), Rule("io.app.B", .allow),
                     Rule("org.sample.A", .deny)]
        for rule in rules { try a.add(rule) }
        for rule in rules.reversed() { try b.add(rule) }
        XCTAssertEqual(try a.fragment(), try b.fragment())
        a.restrictOthers = true
        a.audibleAlert = true
        XCTAssertEqual(try Policy(decoding: a.encoded()), a)
    }

    func testBadArchivesIncludeInvalidAndDuplicateIDs() throws {
        let base = String(decoding: try Policy().encoded(), as: UTF8.self)
        for raw in ["", "{", "{}", base.replacingOccurrences(of: "deny", with: "nonsense"),
                    base.replacingOccurrences(of: Policy.exampleID, with: "com.*"),
                    base.replacingOccurrences(of: "\"version\":1", with: "\"version\":900")] {
            XCTAssertThrowsError(try Policy(decoding: Data(raw.utf8)))
        }
        let duplicate = """
        {"version":1,"rules":[{"id":"a.b","role":"allow"},{"id":"A.B","role":"deny"}],
        "restrictOthers":false,"audibleAlert":false}
        """
        XCTAssertThrowsError(try Policy(decoding: Data(duplicate.utf8))) {
            XCTAssertEqual($0 as? PolicyError, .duplicate)
        }
    }
}
