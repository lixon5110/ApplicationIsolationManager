import Foundation
import XCTest
@testable import IsolationCore
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

final class ReviewTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testMixedReportKeepsOnlyLocallyExpectedIDs() throws {
        var policy = Policy()
        try policy.add(Rule("local.A", .deny))
        try policy.add(Rule("local.B", .deny))
        try policy.add(Rule("local.C", .deny))
        try policy.add(Rule("local.D", .observer))
        try policy.add(Rule("local.E", .allow))
        let input = """
        other = "PRIVATE_VALUE"
        [computer_use.macos.bundle_ids]
        "private.Unlisted" = "allow"
        "com.tencent.xinWeChat" = "allow"
        "local.A" = "deny"
        "local.b" = "deny"
        """
        let result = ConfigurationCheck.assessment(Data(input.utf8), policy: policy)
        XCTAssertEqual(result.result, .differentRule)
        XCTAssertNil(result.addition)
        XCTAssertEqual(result.findings.map(\.id), policy.exportedRules.map(\.id))
        XCTAssertEqual(result.findings.map(\.status), [.opposite, .matches, .spelling, .missing])
        XCTAssertEqual(result.findings.map(\.actual), [.allow, .deny, nil, nil])
        for value in ["PRIVATE_VALUE", "private.Unlisted", "local.b", "local.D", "local.E"] {
            XCTAssertFalse(String(describing: result).contains(value))
        }
    }

    func testStrictPolicyFindingsSurviveGlobalMismatch() throws {
        var policy = Policy()
        policy.restrictOthers = true
        try policy.add(Rule("local.Control", .allow))
        let file = try policy.fragment()
        let other = file + "'private.Extra'='allow'\n"
        let report = ConfigurationCheck.assessment(Data(other.utf8), policy: policy)
        XCTAssertEqual(report.result, .extraAllowedApp)
        XCTAssertEqual(report.findings.map(\.actual), [.deny, .allow])
        XCTAssertFalse(String(describing: report).contains("private.Extra"))
        let denial = file.replacingOccurrences(of: "\"allow\"", with: "\"deny\"")
        let rejected = ConfigurationCheck.assessment(Data(denial.utf8), policy: policy)
        XCTAssertEqual(rejected.findings.last?.status, .opposite)
        XCTAssertEqual(rejected.findings.last?.actual, .deny)
        XCTAssertEqual(rejected.result, .differentRule)
        XCTAssertNil(rejected.addition)
    }

    func testNothingRetainedAfterInvalidOrOversizedInput() throws {
        let prefix = try Policy().fragment()
        for data in [Data((prefix + "malformed").utf8), Data([255]),
                     Data(repeating: 32, count: ConfigurationCheck.maximumBytes + 1)] {
            let report = ConfigurationCheck.assessment(data, policy: Policy())
            XCTAssertTrue(report.findings.isEmpty)
            XCTAssertNil(report.addition)
            XCTAssertNotEqual(report.result, .matches)
        }
    }

    func testMalformedUnrelatedValuesPreventAgreementOrInsertion() throws {
        let fragment = try Policy().fragment()
        for invalid in ["private = NOT_A_VALUE", "private = [1, bad]", "private = 2024-02-31",
                        "private = \"bad\\q\"", "private = {flag = invalid}"] {
            for suffix in ["", fragment] {
                let data = Data((invalid + "\n" + suffix).utf8)
                XCTAssertEqual(ConfigurationCheck.assessment(data, policy: Policy()), .init(.invalidFile))
            }
        }
    }

    func testNestingBudgetIgnoresQuotedValuesAndComments() throws {
        let fragment = try Policy().fragment()
        let open = String(repeating: "[", count: 256)
        let dots = String(repeating: "key.", count: 256)
        let valid = """
        note = "quoted \\" \(open) \(dots)"
        personal = '''\(open)
        \(dots)'''
        # \(open) \(dots)
        """ + "\n" + fragment
        XCTAssertEqual(ConfigurationCheck.inspect(Data(valid.utf8), policy: Policy()), .matches)
        for deep in ["x=" + open + "0" + String(repeating: "]", count: 256), dots + "x=0",
                     String(repeating: "x={", count: 128) + "a=1" + String(repeating: "}", count: 128)] {
            let input = Data((deep + "\n" + fragment).utf8)
            XCTAssertEqual(ConfigurationCheck.assessment(input, policy: Policy()), .init(.invalidFile))
        }
    }

    func testBoundedReadRejectsDirectoryAndFifoWithoutWaitingForAWriter() throws {
        let folder = try temporaryFolder()
        let pipe = folder.appendingPathComponent("config.toml")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        XCTAssertEqual(ConfigurationCheck.read(pipe, policy: Policy()), .wrongFile)
        let directory = try temporaryFolder().appendingPathComponent("config.toml", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        XCTAssertEqual(ConfigurationCheck.read(directory, policy: Policy()), .wrongFile)
    }

    func testReplacementBetweenOpenAndReadRejectsUnrelatedBytes() throws {
        let file = try temporaryFolder().appendingPathComponent("config.toml")
        try Data("a=1\n".utf8).write(to: file)
        XCTAssertThrowsError(try SelectedFile.read(file, limit: 10) { _ in
            try Data("b=2\n".utf8).write(to: file, options: .atomic)
        }) { error in
            XCTAssertEqual(error as? SelectedFile.Failure, .changed)
        }
        XCTAssertEqual(try SelectedFile.read(file, limit: 4), Data("b=2\n".utf8))
        XCTAssertThrowsError(try SelectedFile.read(file, limit: 3))
    }

    func testNewTargetNewControllerAndActiveTargetSwitchAreDistinctRisks() throws {
        var policy = Policy()
        try policy.add(Rule("local.Mail", .deny))
        try policy.add(Rule("local.Control", .observer))
        let agent = AppInfo(bundleID: nil, name: "Skydive")
        let other = AppInfo(bundleID: "local.Control")
        let chat = AppInfo(bundleID: Policy.exampleID)
        let mail = AppInfo(bundleID: "local.Mail")
        let front = AppInfo(bundleID: "local.Mail", isActive: true)
        let start = Observation([agent, front], policy: policy)
        let joined = Observation([agent, front, chat], policy: policy)
        let multiple = Observation([agent, front, chat, chat], policy: policy)
        let anotherAgent = Observation([agent, front, chat, other], policy: policy)
        let switched = Observation([agent, mail, AppInfo(bundleID: Policy.exampleID, isActive: true)], policy: policy)
        XCTAssertTrue(joined.shouldAlert(after: start))
        XCTAssertFalse(multiple.shouldAlert(after: joined))
        XCTAssertTrue(anotherAgent.shouldAlert(after: joined))
        XCTAssertTrue(switched.shouldAlert(after: joined))
        XCTAssertFalse(joined.shouldAlert(after: multiple))
        XCTAssertFalse(start.shouldAlert(after: joined))
    }
}
