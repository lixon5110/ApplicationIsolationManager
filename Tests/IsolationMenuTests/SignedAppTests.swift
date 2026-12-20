import Foundation
import IsolationCore
import XCTest
@testable import IsolationMenu

#if AUTO_QUIT || DEBUG
/// Exercise the shipping identity checks without asking any live app to quit.
final class SignedAppTests: XCTestCase {
    private let chat = SignedApp(identifier: Policy.exampleID, executable: "WeChat",
                                 team: "ABCDE12345", path: "/Applications/WeChat.app")
    private let controller = SignedApp(identifier: "example.Skydive", executable: "Skydive",
                                       team: "ZYXWV98765", path: "/Applications/Skydive.app")

    func testSecurityRequirementsAreRoleSpecific() {
        XCTAssertNotNil(SkydiveQuit.requirement(for: chat, asChat: true))
        XCTAssertNotNil(SkydiveQuit.requirement(for: controller, asChat: false))
        XCTAssertNil(SkydiveQuit.requirement(for: chat, asChat: false))
        XCTAssertNil(SkydiveQuit.requirement(for: controller, asChat: true))
        let host = SignedApp(identifier: "com.openai.codex", executable: "Codex",
                             team: controller.team, path: "/Applications/Codex.app")
        XCTAssertNil(SkydiveQuit.requirement(for: host, asChat: false))
    }

    func testTestRunnerCannotSatisfyEitherDynamicCodeRequirement() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        XCTAssertFalse(SkydiveQuit.validGuest(chat, pid: ownPID, asChat: true))
        XCTAssertFalse(SkydiveQuit.validGuest(controller, pid: ownPID, asChat: false))
    }

    func testNestedOrLinkedApplicationsCannotBecomeIndependentSelections() throws {
        let files = FileManager.default
        let area = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let nested = area.appendingPathComponent("Host.APP/Contents/Helpers/Skydive.app", isDirectory: true)
        try files.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: area) }
        XCTAssertNil(SkydiveQuit.canonicalBundle(nested))
        let link = area.appendingPathComponent("Alias.app")
        try files.createSymbolicLink(at: link, withDestinationURL: nested)
        XCTAssertNil(SkydiveQuit.canonicalBundle(link))
        let folder = area.appendingPathComponent("Helpers")
        try files.createSymbolicLink(at: folder, withDestinationURL: nested.deletingLastPathComponent())
        XCTAssertNil(SkydiveQuit.canonicalBundle(folder.appendingPathComponent("Skydive.app")))
        XCTAssertNil(SkydiveQuit.canonicalBundle(area))
        XCTAssertNil(SkydiveQuit.canonicalBundle(try XCTUnwrap(URL(string: "https://example.invalid/WeChat.app"))))
    }

    func testMainExecutableMustBelongToSelectedInstallationAndBeSigned() throws {
        let files = FileManager.default
        let area = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: area, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: area) }

        func fixture(in folder: String) throws -> (bundle: URL, executable: URL) {
            let bundle = area.appendingPathComponent(folder + "/Skydive.app", isDirectory: true)
            let macOS = bundle.appendingPathComponent("Contents/MacOS", isDirectory: true)
            try files.createDirectory(at: macOS, withIntermediateDirectories: true)
            let plist = ["CFBundleIdentifier": controller.identifier,
                         "CFBundleExecutable": controller.executable, "CFBundlePackageType": "APPL"]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: bundle.appendingPathComponent("Contents/Info.plist"))
            let executable = macOS.appendingPathComponent(controller.executable)
            try Data("inert test data".utf8).write(to: executable)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
            return (bundle, executable)
        }
        let original = try fixture(in: "Original")
        let copy = try fixture(in: "Copy")
        let root = try XCTUnwrap(SkydiveQuit.canonicalBundle(original.bundle))
        let expected = SignedApp(identifier: controller.identifier, executable: controller.executable,
                                 team: controller.team, path: root.path)
        XCTAssertTrue(SkydiveQuit.matchesMainExecutable(original.executable, of: expected))
        XCTAssertFalse(SkydiveQuit.matchesMainExecutable(copy.executable, of: expected))
        XCTAssertNil(SkydiveQuit.inspect(original.bundle))
        XCTAssertNil(SkydiveQuit.inspect(original.bundle, asChat: true))
        try files.removeItem(at: original.executable)
        try files.createSymbolicLink(at: original.executable, withDestinationURL: copy.executable)
        XCTAssertFalse(SkydiveQuit.matchesMainExecutable(original.executable, of: expected))
    }
}
#endif
