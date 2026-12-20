import AppKit
import IsolationCore
#if AUTO_QUIT || DEBUG
import Security
#endif

/// Only the optional, non-sandboxed edition can ask an application to quit.
/// Debug tests can exercise the checks but cannot dispatch a quit.
enum SkydiveQuit {
    struct Selection: Sendable {
        let identity: SignedApp
        let signer: String
    }

    /// Only validateGuests can issue this single-use proof. No SecCode or
    /// NSRunningApplication object is shared between the worker and main actor.
    final class VerifiedPair: Sendable {
        fileprivate let binding: ControllerBinding
        fileprivate let instance: ControllerInstance
        @MainActor fileprivate var consumed = false

        fileprivate init(_ binding: ControllerBinding, _ instance: ControllerInstance) {
            self.binding = binding
            self.instance = instance
        }
    }

    #if AUTO_QUIT
    static let available = Bundle.main.bundleIdentifier == "local.aim.Manager.AutoQuit"
    #else
    static let available = false
    #endif

    /// User-initiated validation can read an entire app bundle. No app is launched.
    static func inspect(_ url: URL, asChat: Bool = false) -> Selection? {
        #if AUTO_QUIT || DEBUG
        guard let root = canonicalBundle(url) else { return nil }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(root as CFURL, [], &code) == errSecSuccess, let code,
              let preliminary = information(code),
              let app = identity(preliminary, at: root, asChat: asChat),
              let expected = requirement(for: app, asChat: asChat) else { return nil }

        // Preliminary metadata only constructs a restrictive requirement. Show
        // the signer only after validating the bundle and all architecture slices.
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(code, flags, expected) == errSecSuccess,
              let verified = information(code), matchesMetadata(verified, of: app, asChat: asChat),
              let certificates = verified[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first, let summary = SecCertificateCopySubjectSummary(leaf) else { return nil }
        let signer = (summary as String).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !signer.isEmpty, signer.unicodeScalars.allSatisfy({
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
        }) else { return nil }
        return Selection(identity: app, signer: signer)
        #else
        return nil
        #endif
    }

    #if AUTO_QUIT || DEBUG
    private static func localFile(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        return url.isFileURL && (host.isEmpty || host == "localhost")
    }

    /// Reject both visible and resolved nesting. A helper inside a host bundle
    /// must never be presented as an independent app.
    static func canonicalBundle(_ url: URL) -> URL? {
        func standalone(_ location: URL) -> Bool {
            location.pathExtension.lowercased() == "app" &&
            !location.deletingLastPathComponent().pathComponents.contains { $0.lowercased().hasSuffix(".app") }
        }
        guard localFile(url), standalone(url),
              let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsLocalKey]),
              values.isDirectory == true, values.isSymbolicLink == false, values.volumeIsLocal == true else { return nil }
        let root = url.resolvingSymlinksInPath()
        return standalone(root) ? root : nil
    }

    static func matchesMainExecutable(_ url: URL, of app: SignedApp) -> Bool {
        guard localFile(url), url.lastPathComponent == app.executable,
              url.resolvingSymlinksInPath().path == app.path + "/Contents/MacOS/" + app.executable,
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isExecutableKey])
        else { return false }
        return values.isRegularFile == true && values.isSymbolicLink == false && values.isExecutable == true
    }

    private static func information(_ code: SecStaticCode) -> [String: Any]? {
        var data: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &data) == errSecSuccess else { return nil }
        return data as? [String: Any]
    }

    private static func identity(_ info: [String: Any], at root: URL, asChat: Bool) -> SignedApp? {
        guard let identifier = info[kSecCodeInfoIdentifier as String] as? String,
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String,
              let plist = info[kSecCodeInfoPList as String] as? [String: Any],
              plist["CFBundlePackageType"] as? String == "APPL",
              plist["CFBundleIdentifier"] as? String == identifier,
              let executable = plist["CFBundleExecutable"] as? String,
              let image = info[kSecCodeInfoMainExecutable as String] as? URL else { return nil }
        let app = SignedApp(identifier: identifier, executable: executable, team: team, path: root.path)
        guard (asChat ? app.validWeChat : app.validController), matchesMainExecutable(image, of: app) else { return nil }
        return app
    }

    /// The Team ID comes from the signed CodeDirectory. For App Store apps,
    /// the leaf certificate belongs to Apple, so its OU cannot pin the team.
    /// Use the same full identity check after static and live validation.
    static func matchesMetadata(_ info: [String: Any], of app: SignedApp, asChat: Bool) -> Bool {
        let root = URL(fileURLWithPath: app.path, isDirectory: true)
        return identity(info, at: root, asChat: asChat) == app
    }

    static func requirement(for app: SignedApp, asChat: Bool) -> SecRequirement? {
        // Only validated ASCII identifiers and ten-character team IDs may
        // participate in the code requirement, including restored preferences.
        guard asChat ? app.validWeChat : app.validController else { return nil }
        // TN3127: Apple re-signs Mac App Store builds. Only the Developer ID
        // branch uses the team's leaf OU. Both branches require matchesMetadata.
        let text = """
        anchor apple generic and identifier "\(app.identifier)" and (
            certificate leaf[field.1.2.840.113635.100.6.1.9]
            or (
                certificate 1[field.1.2.840.113635.100.6.2.6]
                and certificate leaf[field.1.2.840.113635.100.6.1.13]
                and certificate leaf[subject.OU] = "\(app.team)"
            )
        )
        """
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else {
            return nil
        }
        return requirement
    }

    static func validGuest(_ app: SignedApp, pid: Int32, asChat: Bool) -> Bool {
        var guest: SecCode?
        var installed: SecStaticCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard pid > 1, let expected = requirement(for: app, asChat: asChat),
              SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest,
              SecCodeCheckValidity(guest, [], expected) == errSecSuccess,
              SecCodeCopyStaticCode(guest, [], &installed) == errSecSuccess, let installed,
              let metadata = information(installed), matchesMetadata(metadata, of: app, asChat: asChat)
        else { return false }
        return true
    }

    /// Count all apps with the identifier, including differently named copies.
    /// A second instance cannot be discarded based on path or display name.
    @MainActor
    private static func instance(of app: SignedApp, pid: Int32, launched: Date,
                                 in running: [NSRunningApplication]) -> NSRunningApplication? {
        let candidates = running.filter {
            !$0.isTerminated && $0.bundleIdentifier?.caseInsensitiveCompare(app.identifier) == .orderedSame
        }
        guard candidates.count == 1, let candidate = candidates.first, candidate.processIdentifier == pid,
              candidate.bundleIdentifier == app.identifier, candidate.launchDate == launched,
              let bundle = candidate.bundleURL, canonicalBundle(bundle)?.path == app.path,
              let image = candidate.executableURL, matchesMainExecutable(image, of: app) else { return nil }
        return candidate
    }

    /// Repeat the monitor's classification on the final snapshot. A different
    /// helper with its own ID can appear while both signatures are being read.
    /// Policy authorization is checked separately by GuardModel.
    static func hasUniqueCandidates(_ apps: [AppInfo], for binding: ControllerBinding) -> Bool {
        let pair = GuardPair(apps, policy: Policy(), binding: binding)
        return pair.chats.count == 1 && pair.controllers.count == 1
            && pair.chats.first?.bundleID == binding.chat.identifier
            && pair.controllers.first?.bundleID == binding.controller.identifier
    }

    @MainActor
    private static func currentController(_ binding: ControllerBinding, _ pair: ControllerInstance)
        -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        guard hasUniqueCandidates(DesktopModel.desktopApps(running), for: binding),
              let chat = instance(of: binding.chat, pid: pair.chatPID, launched: pair.chatLaunched, in: running),
              let target = instance(of: binding.controller, pid: pair.processID, launched: pair.launched, in: running),
              !chat.isTerminated, !target.isTerminated else { return nil }
        return target
    }
    #endif

    nonisolated static func validateGuests(_ binding: ControllerBinding, instance pair: ControllerInstance)
        -> VerifiedPair? {
        #if AUTO_QUIT || DEBUG
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard binding.valid, pair.chatPID > 1, pair.processID > 1, pair.chatPID != pair.processID,
              pair.chatPID != ownPID, pair.processID != ownPID,
              validGuest(binding.chat, pid: pair.chatPID, asChat: true),
              validGuest(binding.controller, pid: pair.processID, asChat: false) else { return nil }
        return VerifiedPair(binding, pair)
        #else
        return nil
        #endif
    }

    @MainActor
    static func requestValidated(_ proof: VerifiedPair) -> Bool {
        #if AUTO_QUIT
        guard available, !proof.consumed else { return false }
        proof.consumed = true
        guard let target = currentController(proof.binding, proof.instance) else { return false }
        // A true return acknowledges dispatch only. The app may decline.
        return target.terminate()
        #else
        return false
        #endif
    }
}
