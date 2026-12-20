import Foundation
import TOMLDecoder
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct ConfigurationReview: Equatable, Sendable {
    public struct Addition: Equatable, Sendable {
        public enum Placement: Sendable { case endOfFile, existingTable }
        public let placement: Placement
        /// Only locally generated rules, never bytes copied out of the user's file.
        public let snippet: String
    }

    public let result: ConfigurationCheck
    public let addition: Addition?

    public init(_ result: ConfigurationCheck, addition: Addition? = nil) {
        self.result = result
        self.addition = addition
    }
}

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
        review(url, policy: policy).result
    }

    public static func review(_ url: URL, policy: Policy) -> ConfigurationReview {
        guard url.isFileURL, url.lastPathComponent == "config.toml" else { return .init(.wrongFile) }
        do {
            // URL resource values may be cached even after a file is replaced.
            // Inspect the opened descriptor and never follow a final symlink.
            let descriptor: Int32 = url.withUnsafeFileSystemRepresentation { name in
                guard let name else { return -1 }
                return open(name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            }
            guard descriptor >= 0 else { return .init(errno == ELOOP ? .wrongFile : .unreadable) }
            let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? file.close() }
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { return .init(.unreadable) }
            guard (info.st_mode & S_IFMT) == S_IFREG else { return .init(.wrongFile) }
            if info.st_size > maximumBytes { return .init(.tooLarge) }
            var bytes = Data()
            while bytes.count <= maximumBytes {
                guard let chunk = try file.read(upToCount: min(65536, maximumBytes + 1 - bytes.count)),
                      !chunk.isEmpty else { break }
                bytes.append(chunk)
            }
            return assessment(bytes, policy: policy)
        } catch {
            return .init(.unreadable)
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
        var missing = false
        for rule in policy.rules where rule.role == .deny || (rule.role == .allow && policy.restrictOthers) {
            guard let decision = rules[rule.id] else { missing = true; continue }
            guard decision.rawValue == rule.role.rawValue else { return .differentRule }
        }
        guard (use.default_app_access == .deny) == policy.restrictOthers else { return .differentDefault }
        if policy.restrictOthers {
            let allowed = policy.identifiers(.allow)
            if rules.contains(where: { $0.value == .allow && !allowed.contains($0.key) }) {
                return .extraAllowedApp
            }
        }
        return missing ? .missingRule : .matches
    }

    /// Suggest an insertion only when the complete file still parses and
    /// every expected decision matches after a dry run. No broadening of
    /// access, replacement of existing keys, or editing of the selected file.
    public static func assessment(_ bytes: Data, policy: Policy) -> ConfigurationReview {
        let result = inspect(bytes, policy: policy)
        guard result == .missingRule, !policy.restrictOthers,
              let text = String(data: bytes, encoding: .utf8),
              let doc = try? TOMLDecoder().decode(Document.self, from: text) else {
            return .init(result)
        }
        let existing = doc.computer_use?.macos?.bundle_ids
        let ids = policy.identifiers(.deny).filter { existing?[$0] == nil }.sorted()
        guard !ids.isEmpty else { return .init(result) }
        let rows = ids.map { "\"\($0)\" = \"deny\"\n" }.joined()
        let table = "[computer_use.macos.bundle_ids]"
        let addition: ConfigurationReview.Addition
        let candidate: String
        if existing == nil {
            addition = .init(placement: .endOfFile, snippet: table + "\n" + rows)
            candidate = text + "\n" + addition.snippet
        } else {
            // Only offer an insertion next to a single, unambiguous literal
            // header. Skip dotted/inline forms or a second lookalike in a string.
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            let headers = lines.filter {
                let code = $0.prefix(while: { $0 != "#" })
                return code.trimmingCharacters(in: .whitespaces) == table
            }
            guard headers.count == 1, let header = headers.first else { return .init(result) }
            addition = .init(placement: .existingTable, snippet: rows)
            candidate = String(text[..<header.endIndex]) + "\n" + rows + String(text[header.endIndex...])
        }
        guard inspect(Data(candidate.utf8), policy: policy) == .matches else { return .init(result) }
        return .init(result, addition: addition)
    }
}
