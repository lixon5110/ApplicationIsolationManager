import Foundation
import XCTest
@testable import IsolationCore

final class ConfigurationTests: XCTestCase {
    private func check(_ input: String, _ policy: Policy = Policy()) -> ConfigurationCheck {
        ConfigurationCheck.inspect(Data(input.utf8), policy: policy)
    }

    func testValidSettingsIgnoreUnrelatedSectionsAndObserver() throws {
        var policy = Policy()
        try policy.add(Rule("local.Helper", .observer))
        try policy.add(Rule("local.Allowed", .allow))
        let config = """
        unrelated = "must stay private"
        [computer_use.macos.bundle_ids]
        'com.tencent.xinWeChat' = 'deny' # explicit decision
        "other.product" = "allow"
        [features]
        enabled = true
        """
        XCTAssertEqual(check(config, policy), .matches)
        XCTAssertEqual(check(try policy.fragment(), policy), .matches)
        XCTAssertEqual(check("computer_use.macos.bundle_ids.\"com.tencent.xinWeChat\"='deny'"), .matches)
    }

    func testMissingCaseIncorrectAndCommentedRules() {
        XCTAssertEqual(check(""), .missingRule)
        XCTAssertEqual(check("# computer_use.macos.bundle_ids.'com.tencent.xinWeChat'='deny'"), .missingRule)
        XCTAssertEqual(check("computer_use.macos.bundle_ids.'com.tencent.xinwechat'='deny'"), .missingRule)
        XCTAssertEqual(check("computer_use.macos.bundle_ids.'com.tencent.xinWeChat'='allow'"), .differentRule)
        XCTAssertEqual(check("text='''[computer_use.macos.bundle_ids]\n\"com.tencent.xinWeChat\"=\"deny\"'''"), .missingRule)
        XCTAssertEqual(check("[profiles.test.computer_use.macos.bundle_ids]\n'com.tencent.xinWeChat'='deny'"), .missingRule)
    }

    func testMalformedDuplicateAndAmbiguousEntriesAreNeverMatches() throws {
        let valid = try Policy().fragment()
        XCTAssertEqual(check(valid + "bad=42"), .invalidFile)
        XCTAssertEqual(check(valid + "'com.example.other'='ignore'"), .invalidFile)
        XCTAssertEqual(check(valid + "'com.tencent.xinWeChat'='allow'"), .invalidFile)
        XCTAssertEqual(check(valid + "'com.tencent.xinwechat'='allow'"), .invalidFile)
        XCTAssertEqual(check(valid + "[computer_use.macos.bundle_ids]"), .invalidFile)
        XCTAssertEqual(check(valid + "other.app='deny'"), .invalidFile)
        XCTAssertEqual(check(valid + "\n[invalid"), .invalidFile)
        XCTAssertEqual(ConfigurationCheck.inspect(Data([255]), policy: Policy()), .invalidFile)
    }

    func testScalarOrArrayCannotSupplyRulesFromParentTable() {
        let decision = "'com.tencent.xinWeChat' = 'deny'"
        for wrong in ["false", "1", "'bad'", "[]", "[{}]"] {
            for input in [
                "computer_use = \(wrong)\n[macos.bundle_ids]\n" + decision,
                "[computer_use]\nmacos = \(wrong)\n[computer_use.bundle_ids]\n" + decision,
                "[computer_use.macos]\nbundle_ids = \(wrong)\n" + decision,
                "computer_use.macos = \(wrong)",
                "computer_use = \(wrong)"
            ] {
                let report = ConfigurationCheck.assessment(Data(input.utf8), policy: Policy())
                XCTAssertEqual(report, ConfigurationReview(.invalidFile), input)
            }
        }
    }

    func testInvalidComputerUseFieldsCannotAccompanyAMatchingRule() throws {
        let valid = try Policy().fragment()
        for invalid in [
            "computer_use.default_app_acess='deny'", "computer_use.default_app_access=true",
            "computer_use.default_app_access='ask'", "computer_use.macos.bundle_id={}",
            "computer_use.macos.always_allowed_app_ids=[]", "computer_use.windows=false",
            "computer_use.windows.aumids=[]", "computer_use.windows.aumids.'Example!App'='ask'",
            "computer_use.windows.exe=[]", "computer_use.windows.exes={}",
            "computer_use.windows.exes=[true]", "computer_use.windows.exes=[{access='deny'}]",
            "computer_use.windows.always_allowed_app_ids=true",
            "computer_use.windows.always_allowed_app_ids=['chat.exe', false]"
        ] {
            XCTAssertEqual(check(invalid + "\n" + valid), .invalidFile, invalid)
        }
        let exe = "[[computer_use.windows.exes]]\npublisher_name='CN=Example'\nproduct_name='Chat'\n"
        for invalid in ["access='other'", "access='deny'\nbinary_name=4", "access='allow'\nunknown=false"] {
            XCTAssertEqual(check(valid + exe + invalid), .invalidFile, invalid)
        }
    }

    func testWindowsRulesAndSavedApprovalsNeverStandInForMacRules() throws {
        let windows = """
        [computer_use.windows]
        always_allowed_app_ids = ["Chat.exe", "Example_123456789abcd!Chat"]
        [computer_use.windows.aumids]
        "Example_123456789abcd!Chat" = "allow"
        [[computer_use.windows.exes]]
        publisher_name = "CN=Example"
        product_name = "Editor"
        binary_name = "Editor.exe"
        access = "allow"
        """ + "\n"
        let inline = """
        [computer_use.windows]
        always_allowed_app_ids = []
        aumids = {}
        exes = [{publisher_name='CN=Example',product_name='Chat',access='deny'}]
        """ + "\n"
        var strict = Policy()
        strict.restrictOthers = true
        try strict.add(Rule("local.Control", .allow))
        for settings in [windows, inline] {
            let report = ConfigurationCheck.assessment(Data(settings.utf8), policy: Policy())
            XCTAssertEqual(report.result, .missingRule)
            XCTAssertEqual(report.addition?.placement, .endOfFile)
            XCTAssertFalse(String(describing: report).contains("Example"))
            XCTAssertEqual(check(settings + (try Policy().fragment())), .matches)
            XCTAssertEqual(check((try strict.fragment()) + settings, strict), .matches)
        }
        let full = "computer_use={macos={bundle_ids={'com.tencent.xinWeChat'='deny'}}}"
        XCTAssertEqual(check(full), .matches)
    }

    func testStrictDefaultsAndExtraAllow() throws {
        var strict = Policy()
        strict.restrictOthers = true
        XCTAssertEqual(check("", strict), .incompletePolicy)
        try strict.add(Rule("local.Control", .allow))
        let config = try strict.fragment()
        XCTAssertEqual(check(config, strict), .matches)
        XCTAssertEqual(check(config), .differentDefault)
        XCTAssertEqual(check(config.replacingOccurrences(of: "default_app_access = \"deny\"", with: ""), strict),
                       .differentDefault)
        XCTAssertEqual(check(config + "'local.Unexpected'='allow'", strict), .extraAllowedApp)
        XCTAssertEqual(check(config + "'local.other'='deny'", strict), .matches)
    }

    func testBoundedFileReadNeverModifiesInput() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config.toml")
        let fragment = folder.appendingPathComponent("export.toml")
        let policy = Policy()
        XCTAssertEqual(ConfigurationCheck.read(file, policy: policy), .unreadable)
        let input = Data(try policy.fragment().utf8)
        try input.write(to: file)
        try input.write(to: fragment)
        XCTAssertEqual(ConfigurationCheck.read(file, policy: policy), .matches)
        XCTAssertEqual(try Data(contentsOf: file), input)
        XCTAssertEqual(ConfigurationCheck.read(fragment, policy: policy), .wrongFile)
        try Data(repeating: 32, count: ConfigurationCheck.maximumBytes + 1).write(to: file)
        XCTAssertEqual(ConfigurationCheck.read(file, policy: policy), .tooLarge)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: fragment)
        XCTAssertEqual(ConfigurationCheck.read(file, policy: policy), .wrongFile)
    }
}

extension ConfigurationTests {
    func testInsertionPreviewNeverCopiesUnrelatedTextOrExistingDecisions() throws {
        var policy = Policy()
        try policy.add(Rule("local.Deny", .deny))
        try policy.add(Rule("local.Agent", .observer))
        let config = Data("personal='SENSITIVE'\n[other]\nflag=true".utf8)
        let report = ConfigurationCheck.assessment(config, policy: policy)
        let addition = try XCTUnwrap(report.addition)
        XCTAssertEqual(addition.placement, .endOfFile)
        XCTAssertFalse(addition.snippet.contains("SENSITIVE"))
        XCTAssertFalse(addition.snippet.contains("local.Agent"))
        XCTAssertEqual(ConfigurationCheck.inspect(config + Data(("\n" + addition.snippet).utf8),
                                                  policy: policy), .matches)
        let header = "[computer_use.macos.bundle_ids] # local rules\r\n"
        let existing = header + "'local.Deny'='deny'\r\n'private.Other'='allow'\r\n[other]\r\nx=4"
        let second = ConfigurationCheck.assessment(Data(existing.utf8), policy: policy)
        XCTAssertEqual(second.addition?.placement, .existingTable)
        XCTAssertEqual(second.addition?.snippet, "\"com.tencent.xinWeChat\" = \"deny\"\n")
        XCTAssertEqual(second.result, .missingRule)
    }

    func testNoInsertionForAmbiguityConflictOrStrictPolicy() throws {
        let header = "[computer_use.macos.bundle_ids]\n"
        for text in [
            header + "'com.tencent.xinWeChat'='allow'",
            header + "'com.tencent.xinwechat'='deny'",
            "computer_use.macos.bundle_ids.'test.Example'='deny'",
            "note='''\n" + header + "'''\n" + header,
            "computer_use.default_app_access='deny'",
            "bad='invalid",
            try Policy().fragment()
        ] {
            XCTAssertNil(ConfigurationCheck.assessment(Data(text.utf8), policy: Policy()).addition)
        }
        var policy = Policy()
        policy.restrictOthers = true
        try policy.add(Rule("local.Control", .allow))
        XCTAssertNil(ConfigurationCheck.assessment(Data(), policy: policy).addition)
    }
}
