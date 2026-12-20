import AppKit
import IsolationCore
#if AUTO_QUIT || DEBUG
import Security
#endif

/// The sandboxed shipping binary does not compile a termination call.
/// The optional build runs as the logged-in user without a privilege helper.
@MainActor
enum SkydiveQuit {
    /// Only the binding is stored after confirmation. The identity shown
    /// to the user comes from the verified leaf certificate, never the app name.
    struct Selection {
        let binding: ControllerBinding
        let signer: String
    }

    #if AUTO_QUIT
    static let available = Bundle.main.bundleIdentifier == "local.aim.Manager.AutoQuit"
    #else
    static let available = false
    #endif

    static func inspect(_ url: URL) -> Selection? {
        #if AUTO_QUIT || DEBUG
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url),
              let identifier = bundle.bundleIdentifier,
              let executable = bundle.executableURL?.lastPathComponent else { return nil }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var data: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &data) == errSecSuccess,
              let info = data as? [String: Any],
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String,
              let binding = ControllerBinding(identifier: identifier, executable: executable, team: team),
              let expected = requirement(for: binding),
              SecStaticCodeCheckValidity(code, [], expected) == errSecSuccess,
              let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first, let summary = SecCertificateCopySubjectSummary(leaf) else { return nil }
        let signer = (summary as String).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !signer.isEmpty, signer.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return Selection(binding: binding, signer: signer)
        #else
        return nil
        #endif
    }

    #if AUTO_QUIT || DEBUG
    private static func requirement(for binding: ControllerBinding) -> SecRequirement? {
        guard binding.valid else { return nil }
        // Binding permits only conservative ASCII IDs and a 10-character team ID.
        let text = "anchor apple generic and identifier \"\(binding.identifier)\" " +
            "and certificate leaf[subject.OU] = \"\(binding.team)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else {
            return nil
        }
        return requirement
    }
    #endif

    static func request(_ binding: ControllerBinding, instance: ControllerInstance) -> Bool {
        #if AUTO_QUIT
        guard available, binding.valid, instance.processID != ProcessInfo.processInfo.processIdentifier,
              let running = NSRunningApplication(processIdentifier: instance.processID),
              !running.isTerminated, running.launchDate == instance.launched,
              running.bundleIdentifier == binding.identifier,
              let url = running.bundleURL, let executable = running.executableURL,
              executable.lastPathComponent == binding.executable,
              Bundle(url: url)?.executableURL?.resolvingSymlinksInPath() == executable.resolvingSymlinksInPath(),
              let expected = requirement(for: binding) else { return false }
        var guest: SecCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: instance.processID)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess,
              let guest, SecCodeCheckValidity(guest, [], expected) == errSecSuccess,
              !running.isTerminated, running.launchDate == instance.launched else { return false }
        // A true return acknowledges dispatch only. The application can decline.
        return running.terminate()
        #else
        return false
        #endif
    }
}
