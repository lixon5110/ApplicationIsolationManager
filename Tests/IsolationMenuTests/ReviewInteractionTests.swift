import AppKit
import IsolationCore
import XCTest
@testable import IsolationMenu

final class ReviewInteractionTests: XCTestCase {
    @MainActor
    private func model(_ desktop: TestDesktop) throws -> DesktopModel {
        let suite = "local.aim.ReviewTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return desktop.model(try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    private func folder() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    @MainActor
    func testFileEventsClearReviewAndSuggestionsForAllSaveStyles() async throws {
        let directory = try folder()
        let file = directory.appendingPathComponent("config.toml")
        let desktop = TestDesktop()
        let manager = try model(desktop)
        let empty = Data("name = 'UNRELATED_TEST_VALUE'\n".utf8)
        for step in 0..<4 {
            try empty.write(to: file)
            await manager.checkConfiguration(file)
            XCTAssertEqual(manager.review?.result, .missingRule)
            XCTAssertNotNil(manager.review?.report.addition)
            XCTAssertNil(manager.reviewExpiry)
            let bytes = Data(try manager.policy.fragment().utf8)
            switch step {
            case 0: try bytes.write(to: file)
            case 1: try bytes.write(to: file, options: .atomic)
            case 2: try FileManager.default.removeItem(at: file)
            default: try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("old.toml"))
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while manager.review != nil, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(30))
            }
            XCTAssertNil(manager.review, "Change \(step) must clear review")
            XCTAssertEqual(manager.reviewExpiry, .changed)
            XCTAssertEqual(manager.status.tone, .caution)
            XCTAssertEqual(manager.status.headline, "请核对配置文件")
            XCTAssertTrue(manager.reviewNeedsAttention)
            XCTAssertEqual(manager.journal.entries.filter { $0.event == .fileChanged }.count, step + 1)
        }
        let output = manager.journalText(for: nil)
        XCTAssertFalse(output.contains("UNRELATED_TEST_VALUE"))
        XCTAssertFalse(output.contains(directory.path))
        XCTAssertFalse(output.contains(Policy.exampleID))
    }

    @MainActor
    func testOldWatcherCannotClearNextSelectionOrRepopulateEditedPolicy() async throws {
        let first = try folder().appendingPathComponent("config.toml")
        let second = try folder().appendingPathComponent("config.toml")
        let manager = try model(TestDesktop())
        let valid = Data(try manager.policy.fragment().utf8)
        try valid.write(to: first)
        try valid.write(to: second)
        await manager.checkConfiguration(first)
        await manager.checkConfiguration(second)
        try Data().write(to: first)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(manager.review?.result, .matches)
        manager.clearReview()
        try Data().write(to: second)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(manager.review)
        XCTAssertNil(manager.reviewExpiry)
        await manager.checkConfiguration(first)
        XCTAssertTrue(manager.addRule("test.sensitive", role: .deny))
        try valid.write(to: first)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(manager.review)
        XCTAssertNil(manager.reviewExpiry)
    }

    @MainActor
    func testExpiryAndClockRollbackInvalidateResultsAndCopySuggestions() async throws {
        let desktop = TestDesktop()
        let manager = try model(desktop)
        let original = try XCTUnwrap(manager.selectedRule)
        let report = ConfigurationCheck.assessment(Data(), policy: manager.policy)
        manager.recordReview(report)
        manager.notice = "Unrelated notice"
        XCTAssertEqual(manager.fileLabel(for: original), "缺少规则")
        desktop.date.addTimeInterval(599)
        manager.refresh()
        XCTAssertNotNil(manager.review?.report.addition)
        desktop.date.addTimeInterval(1)
        manager.refresh()
        XCTAssertNil(manager.review)
        XCTAssertEqual(manager.reviewExpiry, .elapsed)
        XCTAssertEqual(manager.notice, "Unrelated notice")
        XCTAssertEqual(manager.fileLabel(for: original), "请重新核对")
        manager.recordReview(report)
        desktop.date.addTimeInterval(-1)
        manager.refresh()
        XCTAssertNil(manager.review)
        manager.recordReview(report)
        manager.expireReview(.elapsed)
        XCTAssertNil(manager.review)
        manager.clearReview()
        XCTAssertFalse(manager.reviewNeedsAttention)
    }

    @MainActor
    func testRuleLevelLabelsAndMaskingOnActualAllowConflict() async throws {
        let manager = try model(TestDesktop())
        let original = try XCTUnwrap(manager.selectedRule)
        let other = Rule("test.Second", .deny)
        XCTAssertTrue(manager.addRule(other.id, role: .deny))
        let config = try manager.policy.fragment().replacingOccurrences(
            of: "\"\(original.id)\" = \"deny\"", with: "\"\(original.id)\" = \"allow\""
        )
        manager.recordReview(ConfigurationCheck.assessment(Data(config.utf8), policy: manager.policy))
        XCTAssertTrue(manager.hasAllowedTarget)
        XCTAssertTrue(manager.reviewNeedsAttention)
        XCTAssertEqual(manager.fileLabel(for: original), "文件中为 allow")
        XCTAssertEqual(manager.fileLabel(for: other), "文件中为 deny")
        XCTAssertEqual(manager.status.tone, .caution)
        manager.setMaskNames(true)
        for value in [original.id, other.id, "微信"] {
            XCTAssertFalse((manager.status.detail + manager.panelTitle + manager.reviewLabel).contains(value))
        }
    }

    @MainActor
    func testBackupPreviewCancelApplyAndUndo() async throws {
        let manager = try model(TestDesktop())
        let file = try folder().appendingPathComponent("AIM-Rules.json")
        var other = Policy()
        try other.add(Rule("local.Replacement", .deny))
        other.remove(Policy.exampleID)
        try RuleBackup(other).save(to: file)
        let before = manager.policy
        manager.recordReview(ConfigurationCheck.assessment(Data(), policy: before))
        await manager.previewBackup(file)
        XCTAssertEqual(manager.policy, before)
        XCTAssertFalse(manager.navigate(.page(.rules)))
        XCTAssertTrue(manager.pendingRestore?.needsExtraReview == true)
        let cancelled = try XCTUnwrap(manager.pendingRestore)
        manager.pendingRestore = nil
        manager.restoreRules(cancelled)
        XCTAssertEqual(manager.policy, before)
        XCTAssertNotNil(manager.review)
        await manager.previewBackup(file)
        let plan = try XCTUnwrap(manager.pendingRestore)
        manager.setSound(true)
        manager.restoreRules(plan)
        XCTAssertNil(manager.pendingRestore)
        XCTAssertNil(manager.review)
        XCTAssertEqual(manager.policy.rules, other.rules)
        XCTAssertTrue(manager.policy.audibleAlert)
        XCTAssertEqual(manager.selectedID, "local.Replacement")
        manager.undoRestore()
        XCTAssertTrue(manager.policy.audibleAlert)
        XCTAssertEqual(manager.policy.rules, before.rules)
        XCTAssertNil(manager.lastRestore)
        XCTAssertEqual(manager.selectedID, Policy.exampleID)
        XCTAssertFalse(manager.journalText(for: nil).contains("local.Replacement"))
        XCTAssertFalse(manager.journalText(for: nil).contains(file.path))
    }

    @MainActor
    func testUntrustedAndStalePreviewCannotChangePolicy() async throws {
        let manager = try model(TestDesktop())
        let file = try folder().appendingPathComponent("rules.json")
        let before = manager.policy
        try Data("{\"secret\":\"FAKE_PRIVATE_DATA\"}".utf8).write(to: file)
        await manager.previewBackup(file)
        XCTAssertNil(manager.pendingRestore)
        XCTAssertEqual(manager.journal.entries.first?.event, .backupRejected)
        XCTAssertFalse(manager.journalText(for: nil).contains("FAKE_PRIVATE_DATA"))
        XCTAssertEqual(manager.policy, before)
        try FileManager.default.removeItem(at: file)
        try RuleBackup(before).save(to: file)
        await manager.previewBackup(file)
        XCTAssertNil(manager.pendingRestore)
        XCTAssertTrue(manager.addRule("local.New", role: .deny))
        await manager.previewBackup(file)
        let preview = try XCTUnwrap(manager.pendingRestore)
        XCTAssertTrue(manager.addRule("local.Last", role: .deny))
        let latest = manager.policy
        manager.restoreRules(preview)
        XCTAssertEqual(manager.policy, latest)
        XCTAssertNil(manager.pendingRestore)
        XCTAssertNil(manager.lastRestore)
    }
}
