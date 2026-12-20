import AppKit
import XCTest
import IsolationCore
@testable import IsolationMenu

final class InteractionTests: XCTestCase {
    @MainActor
    private func makeModel(_ desktop: TestDesktop) throws -> DesktopModel {
        let suite = "local.aim.InteractionTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return desktop.model(try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    @MainActor
    func testPanelRoutesToExactApplicationAndProtectsDraft() async throws {
        let desktop = TestDesktop()
        desktop.apps += [AppInfo(bundleID: Policy.exampleID, name: "微信", isActive: true),
                         AppInfo(bundleID: "local.ExampleAgent", name: "SkydiveHelper")]
        let model = try makeModel(desktop)
        XCTAssertTrue(model.addRule("local.Other", role: .allow))
        model.query = "other"
        model.roleFilter = .allow
        let target = try XCTUnwrap(model.panelRows.first { $0.kind == .target })
        let controller = try XCTUnwrap(model.panelRows.first { $0.kind == .controller })
        XCTAssertTrue(model.navigate(.application(target)))
        XCTAssertEqual(model.selectedRule, Rule(Policy.exampleID, .deny))
        XCTAssertTrue(model.query.isEmpty)
        XCTAssertNil(model.roleFilter)
        XCTAssertTrue(model.navigate(.application(controller)))
        let draft = try XCTUnwrap(model.draft)
        XCTAssertEqual(draft.initialID, "local.ExampleAgent")
        XCTAssertEqual(draft.role, .observer)
        XCTAssertFalse(model.navigate(.page(.export)))
        XCTAssertEqual(model.draft?.id, draft.id)
        XCTAssertEqual(model.page, .rules)
        XCTAssertTrue(model.policy.identifiers(.observer).isEmpty)
        model.draft = nil
        XCTAssertTrue(model.navigate(.reminders))
        XCTAssertEqual(model.page, .journal)
        XCTAssertEqual(model.journalFilter, .warning)
        XCTAssertTrue(model.navigate(.page(.journal)))
        XCTAssertNil(model.journalFilter)
        XCTAssertTrue(model.navigate(.addTarget))
        XCTAssertEqual(model.draft?.role, .deny)
        XCTAssertEqual(model.draft?.initialID, "")
    }

    @MainActor
    func testMaskRemovesIdentifiersAndDoesNotPrefillAHiddenApplication() async throws {
        let desktop = TestDesktop()
        desktop.apps += [AppInfo(bundleID: Policy.exampleID, name: "微信", isActive: true),
                         AppInfo(bundleID: "local.Secret", name: "SkydiveHelper")]
        let model = try makeModel(desktop)
        XCTAssertEqual(model.panelTitle, "微信在前台")
        let controller = try XCTUnwrap(model.panelRows.last)
        model.setMaskNames(true)
        XCTAssertFalse(model.panelTitle.contains("微信"))
        XCTAssertFalse(model.status.detail.contains("Skydive"))
        XCTAssertTrue(model.panelRows.allSatisfy { $0.bundleID == nil })
        XCTAssertTrue(model.navigate(.application(controller)))
        XCTAssertNil(model.draft)
        desktop.apps = []
        model.refresh()
        XCTAssertTrue(model.panelRows.allSatisfy { $0.bundleID == nil })
    }

    @MainActor
    func testInlineValidationAndUndoNeverOverwriteNewerChanges() async throws {
        let model = try makeModel(TestDesktop())
        let draft = RuleDraft()
        XCTAssertEqual(draft.validate(" ", role: .deny, against: model.policy), .empty)
        XCTAssertEqual(draft.validate("bad", role: .deny, against: model.policy), .invalid)
        XCTAssertEqual(draft.validate(Policy.exampleID.uppercased(), role: .allow, against: model.policy), .duplicate)
        let original = try XCTUnwrap(model.selectedRule)
        let edit = RuleDraft(original: original)
        XCTAssertEqual(edit.validate(original.id, role: .deny, against: model.policy), .unchanged)
        XCTAssertEqual(edit.validate(original.id, role: .observer, against: model.policy), .ready)
        XCTAssertTrue(edit.dropsDenial(original.id, role: .observer))
        XCTAssertTrue(edit.dropsDenial(original.id, role: .allow))
        XCTAssertTrue(edit.dropsDenial(original.id.lowercased(), role: .deny))
        XCTAssertFalse(edit.dropsDenial("  " + original.id, role: .deny))
        XCTAssertFalse(draft.dropsDenial("local.Agent", role: .allow))
        model.remove(original.id)
        XCTAssertEqual(model.lastRemoval, original)
        XCTAssertTrue(model.policy.rules.isEmpty)
        model.undoRemoval()
        XCTAssertEqual(model.policy.rules, [original])
        XCTAssertNil(model.lastRemoval)
        model.remove(original.id)
        XCTAssertTrue(model.addRule(original.id, role: .observer))
        model.undoRemoval()
        XCTAssertEqual(model.policy.rules, [Rule(original.id, .observer)])
    }

    @MainActor
    func testFileCheckShowsOnlyCurrentSelectionAndInvalidatesOnChange() async throws {
        let model = try makeModel(TestDesktop())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config.toml")
        let data = Data(try ("note='SUPER_PRIVATE'\n" + model.policy.fragment()).utf8)
        try data.write(to: file)
        await model.checkConfiguration(file)
        XCTAssertEqual(model.review?.result, .matches)
        XCTAssertFalse(model.reviewNeedsAttention)
        XCTAssertFalse(model.checkingFile)
        XCTAssertEqual(try Data(contentsOf: file), data)
        model.setSound(true)
        XCTAssertEqual(model.review?.result, .matches)
        XCTAssertTrue(model.addRule("local.Test", role: .deny))
        XCTAssertNil(model.review)
        await model.checkConfiguration(file)
        XCTAssertEqual(model.review?.result, .missingRule)
        XCTAssertTrue(model.reviewNeedsAttention)
        XCTAssertEqual(model.review?.report.addition?.placement, .existingTable)
        XCTAssertEqual(model.review?.report.addition?.snippet, "\"local.Test\" = \"deny\"\n")
        XCTAssertEqual(model.reviewLabel, "缺少拒绝项")
        let text = model.journalText(for: nil)
        for value in [file.path, "SUPER_PRIVATE", Policy.exampleID, "local.Test"] {
            XCTAssertFalse(text.contains(value))
        }
        model.setStrict(true)
        XCTAssertNil(model.review)
    }
}
