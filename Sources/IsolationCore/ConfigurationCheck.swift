import Foundation
import TOMLDecoder

/// This is an observation of one selected file at a point in time. It makes
/// no assertion about client loading, policy precedence or input enforcement.
public enum ConfigurationCheck: Equatable, Sendable {
    case matches, incompletePolicy, missingRule, differentRule, differentDefault
    case extraAllowedApp, invalidFile, unreadable, tooLarge, wrongFile

    public static let maximumBytes = 1_048_576

    private enum Decision: String, Decodable { case allow, deny }

    private struct Document: Decodable {
        struct Use: Decodable {
            struct Mac: Decodable {
                let bundle_ids: [String: Decision]?
            }
            let macos: Mac?
            let default_app_access: Decision?
        }
        let computer_use: Use?
    }

    /// The caller passes only the file picked in NSOpenPanel. No path, source
    /// text, unrelated settings or decoder diagnostic is returned or persisted.
    public static func read(_ url: URL, policy: Policy) -> Self {
        guard url.isFileURL, url.lastPathComponent == "config.toml" else { return .wrongFile }
        do {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { return .wrongFile }
            if let size = info.fileSize, size > maximumBytes { return .tooLarge }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            var bytes = Data()
            while bytes.count <= maximumBytes {
                guard let chunk = try file.read(upToCount: min(65536, maximumBytes + 1 - bytes.count)),
                      !chunk.isEmpty else { break }
                bytes.append(chunk)
            }
            return inspect(bytes, policy: policy)
        } catch {
            return .unreadable
        }
    }

    public static func inspect(_ bytes: Data, policy: Policy) -> Self {
        guard bytes.count <= maximumBytes else { return .tooLarge }
        guard (try? policy.fragment()) != nil else { return .incompletePolicy }
        guard let text = String(data: bytes, encoding: .utf8),
              let doc = try? TOMLDecoder().decode(Document.self, from: text) else { return .invalidFile }
        guard let use = doc.computer_use, let rules = use.macos?.bundle_ids else { return .missingRule }
        var normalized = Set<String>()
        for id in rules.keys {
            guard Policy.validID(id), normalized.insert(id.lowercased()).inserted else {
                return .invalidFile
            }
        }
        for rule in policy.rules where rule.role == .deny || (rule.role == .allow && policy.restrictOthers) {
            guard let decision = rules[rule.id] else { return .missingRule }
            guard decision.rawValue == rule.role.rawValue else { return .differentRule }
        }
        guard (use.default_app_access == .deny) == policy.restrictOthers else { return .differentDefault }
        if policy.restrictOthers {
            let allowed = policy.identifiers(.allow)
            if rules.contains(where: { $0.value == .allow && !allowed.contains($0.key) }) {
                return .extraAllowedApp
            }
        }
        return .matches
    }
}
