import Foundation
import IsolationCore
import XCTest
@testable import IsolationMenu

#if AUTO_QUIT || DEBUG
import Security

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

    func testCompiledRequirementsCoverAppStoreAndDeveloperIDDistribution() throws {
        for (app, isChat) in [(chat, true), (controller, false)] {
            let requirement = try XCTUnwrap(SkydiveQuit.requirement(for: app, asChat: isChat))
            var result: CFString?
            XCTAssertEqual(SecRequirementCopyString(requirement, [], &result), errSecSuccess)
            let text = try XCTUnwrap(result) as String
            for marker in ["anchor apple generic", app.identifier, "1.2.840.113635.100.6.1.9", " or ",
                           "1.2.840.113635.100.6.2.6", "1.2.840.113635.100.6.1.13", "subject.OU", app.team] {
                XCTAssertTrue(text.contains(marker), marker)
            }
        }
    }

    func testTestRunnerCannotSatisfyEitherDynamicCodeRequirement() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        XCTAssertFalse(SkydiveQuit.validGuest(chat, pid: ownPID, asChat: true))
        XCTAssertFalse(SkydiveQuit.validGuest(controller, pid: ownPID, asChat: false))
    }

    func testAdditionalCandidateDuringValidationInvalidatesFinalSnapshot() throws {
        let binding = try XCTUnwrap(ControllerBinding(chat: chat, controller: controller))
        let pair = [AppInfo(bundleID: chat.identifier, executable: chat.executable),
                    AppInfo(bundleID: controller.identifier, executable: controller.executable)]
        let host = AppInfo(bundleID: "com.openai.codex", executable: "Codex")
        XCTAssertTrue(SkydiveQuit.hasUniqueCandidates(pair + [host], for: binding))
        XCTAssertFalse(SkydiveQuit.hasUniqueCandidates([pair[0], host], for: binding))
        for extra in [AppInfo(bundleID: "example.Helper", executable: "SkydiveHelper"),
                      AppInfo(bundleID: nil, name: "Skydive Helper"),
                      AppInfo(bundleID: "example.Chat", executable: "Weixin"),
                      AppInfo(bundleID: chat.identifier, name: "Other"),
                      AppInfo(bundleID: controller.identifier, name: "Other")] {
            XCTAssertFalse(SkydiveQuit.hasUniqueCandidates(pair + [extra], for: binding))
        }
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

    func testMetadataCannotSubstituteOrOmitEitherCodeDirectoryTeam() throws {
        let files = FileManager.default
        let area = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: area, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: area) }
        for (app, isChat) in [(chat, true), (controller, false)] {
            let bundle = area.appendingPathComponent(app.executable + ".app", isDirectory: true)
            let image = bundle.appendingPathComponent("Contents/MacOS/" + app.executable)
            try files.createDirectory(at: image.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("inert test data".utf8).write(to: image)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: image.path)
            let expected = SignedApp(identifier: app.identifier, executable: app.executable, team: app.team,
                                     path: bundle.resolvingSymlinksInPath().path)
            var metadata: [String: Any] = [
                kSecCodeInfoIdentifier as String: app.identifier,
                kSecCodeInfoPList as String: ["CFBundleIdentifier": app.identifier, "CFBundlePackageType": "APPL",
                                             "CFBundleExecutable": app.executable],
                kSecCodeInfoMainExecutable as String: image,
                kSecCodeInfoTeamIdentifier as String: app.team
            ]
            XCTAssertTrue(SkydiveQuit.matchesMetadata(metadata, of: expected, asChat: isChat))
            metadata[kSecCodeInfoTeamIdentifier as String] = isChat ? controller.team : chat.team
            XCTAssertFalse(SkydiveQuit.matchesMetadata(metadata, of: expected, asChat: isChat))
            metadata.removeValue(forKey: kSecCodeInfoTeamIdentifier as String)
            XCTAssertFalse(SkydiveQuit.matchesMetadata(metadata, of: expected, asChat: isChat))
        }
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
