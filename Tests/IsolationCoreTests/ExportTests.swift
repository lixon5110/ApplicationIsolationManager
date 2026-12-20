import Foundation
import XCTest
@testable import IsolationCore

final class ExportTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testGeneratedExamplesMatchCheckedFixtures() throws {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var policy = Policy()
        XCTAssertEqual(try policy.fragment(), try String(
            contentsOf: repo.appendingPathComponent("Examples/wechat.toml"), encoding: .utf8))
        policy.remove(Policy.exampleID)
        try policy.add(Rule("local.aim.Target", .deny))
        try policy.add(Rule("local.aim.Control", .allow))
        policy.restrictOthers = true
        XCTAssertEqual(try policy.fragment(), try String(
            contentsOf: repo.appendingPathComponent("Examples/canaries.toml"), encoding: .utf8))
    }

    func testNewFileAndNoOverwrite() throws {
        let dest = try folder().appendingPathComponent("rules.toml")
        var policy = Policy()
        try policy.export(to: dest)
        let expected = try policy.fragment()
        try policy.add(Rule("org.example.Other", .deny))
        XCTAssertThrowsError(try policy.export(to: dest))
        XCTAssertEqual(try String(contentsOf: dest, encoding: .utf8), expected)
    }

    func testReservedNamesAndInvalidExtensions() throws {
        let dir = try folder()
        for name in ["config.toml", "REQUIREMENTS.TOML", "example", "sample.toml.txt"] {
            let dest = dir.appendingPathComponent(name)
            XCTAssertThrowsError(try Policy().export(to: dest))
            XCTAssertFalse(FileManager.default.fileExists(atPath: dest.path))
        }
        XCTAssertThrowsError(try Policy().export(to: XCTUnwrap(URL(string: "https://example.org/x.toml"))))
    }

    func testSymlinkCannotOverwriteExistingFile() throws {
        let dir = try folder()
        let real = dir.appendingPathComponent("original")
        let link = dir.appendingPathComponent("new.toml")
        try Data("unchanged".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        XCTAssertThrowsError(try Policy().export(to: link))
        XCTAssertEqual(try Data(contentsOf: real), Data("unchanged".utf8))
    }
}
