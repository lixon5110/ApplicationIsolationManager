import Foundation
import TOMLDecoder

public struct ConfigurationReview: Equatable, Sendable {
    public struct Addition: Equatable, Sendable {
        public enum Placement: Sendable { case endOfFile, existingTable }
        public let placement: Placement
        /// Only locally generated rules, never bytes copied out of the user's file.
        public let snippet: String
    }

    /// Project onto local rules only. A misspelling never counts as an exact match.
    public struct Finding: Equatable, Identifiable, Sendable {
        public enum Status: Sendable { case matches, opposite, spelling, missing }
        public let rule: Rule
        public let status: Status
        public var id: String { rule.id }
        public var actual: Role? {
            switch status {
            case .matches: rule.role
            case .opposite: rule.role == .deny ? .allow : .deny
            case .missing, .spelling: nil
            }
        }
    }

    public let result: ConfigurationCheck
    public let addition: Addition?
    public let findings: [Finding]

    public init(_ result: ConfigurationCheck, findings: [Finding] = [], addition: Addition? = nil) {
        self.result = result
        self.findings = findings
        self.addition = addition
    }
}

/// This is an observation of one selected file at a point in time. It makes
/// no assertion about client loading, policy precedence or input enforcement.
public enum ConfigurationCheck: Equatable, Sendable {
    case matches, incompletePolicy, missingRule, differentRule, differentDefault
    case extraAllowedApp, invalidFile, unreadable, tooLarge, wrongFile, fileChanged

    public static let maximumBytes = 1_048_576

    private enum Decision: String { case allow, deny }

    /// Read each table explicitly. A missing table is a possible insertion point,
    /// but a scalar at that key must never let its parent's keys supply the rules.
    private struct Document {
        private struct Invalid: Error {}
        var defaultAccess: Decision?
        var bundleIDs: [String: Decision]?

        init(_ text: String) throws {
            guard Self.boundedNesting(text) else { throw Invalid() }
            let root = try TOMLTable(source: text)
            // TOMLDecoder validates scalar tokens lazily. Force validation even
            // outside computer_use, then discard the values and any diagnostics.
            _ = try Dictionary(root)
            guard root.contains(key: "computer_use") else { return }
            let use = try root.table(forKey: "computer_use")
            try Self.checkKeys(use, ["default_app_access", "macos", "windows"])
            if use.contains(key: "default_app_access") {
                defaultAccess = try Self.decision(use, "default_app_access")
            }
            if use.contains(key: "windows") {
                try Self.checkWindows(use.table(forKey: "windows"))
            }
            guard use.contains(key: "macos") else { return }
            let mac = try use.table(forKey: "macos")
            try Self.checkKeys(mac, ["bundle_ids"])
            guard mac.contains(key: "bundle_ids") else { return }
            let ids = try mac.table(forKey: "bundle_ids")
            var rules = [String: Decision]()
            for id in ids.keys {
                rules[id] = try Self.decision(ids, id)
            }
            bundleIDs = rules
        }

        // TOMLDecoder recurses for dotted keys, inline tables and arrays. Bound
        // that work before parsing, without counting quoted text and comments.
        private static func boundedNesting(_ text: String) -> Bool {
            let bytes = Array(text.utf8)
            var index = 0, depth = 0
            var levels = [0]
            var quote: UInt8 = 0
            var multiline = false
            while index < bytes.count {
                let c = bytes[index]
                index += 1
                if quote != 0 {
                    if quote == UInt8(ascii: "\""), c == UInt8(ascii: "\\") { index += 1; continue }
                    guard c == quote else { continue }
                    if multiline {
                        let start = index
                        while index < bytes.count, bytes[index] == c { index += 1 }
                        if index - start < 2 { continue }
                        if index - start > 4 { return false }
                    }
                    quote = 0
                    continue
                }
                switch c {
                case UInt8(ascii: "#"):
                    while index < bytes.count, bytes[index] != 10, bytes[index] != 13 { index += 1 }
                case UInt8(ascii: "\""), UInt8(ascii: "'"):
                    quote = c
                    multiline = index + 1 < bytes.count && bytes[index] == c && bytes[index + 1] == c
                    if multiline { index += 2 }
                case UInt8(ascii: "["), UInt8(ascii: "{"):
                    depth += 1
                    levels.append(depth)
                case UInt8(ascii: "]"), UInt8(ascii: "}"):
                    guard levels.count > 1 else { return false }
                    depth = levels.removeLast() - 1
                case UInt8(ascii: "."): depth += 1
                case UInt8(ascii: ","), 10, 13: depth = levels.last ?? 0
                default: break
                }
                if depth > 64 { return false }
            }
            return quote == 0 && levels.count == 1
        }

        private static func checkKeys(_ table: TOMLTable, _ allowed: Set<String>) throws {
            guard table.keys.allSatisfy(allowed.contains) else { throw Invalid() }
        }

        private static func decision(_ table: TOMLTable, _ key: String) throws -> Decision {
            guard let value = Decision(rawValue: try table.string(forKey: key)) else { throw Invalid() }
            return value
        }

        // Both platforms may share config.toml. Check Windows field shapes only.
        // Its saved approvals are documented separately from allow/deny rules.
        private static func checkWindows(_ windows: TOMLTable) throws {
            try checkKeys(windows, ["aumids", "exes", "always_allowed_app_ids"])
            if windows.contains(key: "aumids") {
                let apps = try windows.table(forKey: "aumids")
                for id in apps.keys { _ = try decision(apps, id) }
            }
            if windows.contains(key: "exes") {
                let exes = try windows.array(forKey: "exes")
                for index in 0..<exes.count {
                    let rule = try exes.table(atIndex: index)
                    try checkKeys(rule, ["publisher_name", "product_name", "binary_name", "access"])
                    _ = try rule.string(forKey: "publisher_name")
                    _ = try rule.string(forKey: "product_name")
                    if rule.contains(key: "binary_name") { _ = try rule.string(forKey: "binary_name") }
                    _ = try decision(rule, "access")
                }
            }
            if windows.contains(key: "always_allowed_app_ids") {
                let saved = try windows.array(forKey: "always_allowed_app_ids")
                for index in 0..<saved.count { _ = try saved.string(atIndex: index) }
            }
        }
    }

    public static func read(_ url: URL, policy: Policy) -> Self {
        review(url, policy: policy).result
    }

    public static func review(_ url: URL, policy: Policy) -> ConfigurationReview {
        review(url, policy: policy, onOpen: nil)
    }

    #if os(macOS)
    /// Arm the invalidation source before reading. A replacement cannot silently
    /// turn the next file at the same path into a previously checked file.
    public static func reviewingChanges(
        at url: URL, policy: Policy, onChange: @escaping @Sendable () -> Void
    ) -> (report: ConfigurationReview, watch: ConfigurationWatch?) {
        var watch: ConfigurationWatch?
        let report = review(url, policy: policy) { descriptor in
            watch = try ConfigurationWatch(file: url, matching: descriptor, onChange: onChange)
        }
        return (report, report.findings.isEmpty ? nil : watch)
    }
    #endif

    private static func review(_ url: URL, policy: Policy,
                               onOpen: ((Int32) throws -> Void)?) -> ConfigurationReview {
        guard url.isFileURL, url.lastPathComponent == "config.toml" else { return .init(.wrongFile) }
        do {
            let bytes = try SelectedFile.read(url, limit: maximumBytes, onOpen: onOpen)
            return assessment(bytes, policy: policy)
        } catch SelectedFile.Failure.unsupported { return .init(.wrongFile) }
        catch SelectedFile.Failure.tooLarge { return .init(.tooLarge) }
        catch SelectedFile.Failure.changed { return .init(.fileChanged) }
        catch { return .init(.unreadable) }
    }

    public static func inspect(_ bytes: Data, policy: Policy) -> Self {
        analyze(bytes, policy: policy, suggest: false).result
    }

    public static func assessment(_ bytes: Data, policy: Policy) -> ConfigurationReview {
        analyze(bytes, policy: policy, suggest: true)
    }

    private static func analyze(_ bytes: Data, policy: Policy, suggest: Bool) -> ConfigurationReview {
        guard bytes.count <= maximumBytes else { return .init(.tooLarge) }
        guard (try? policy.fragment()) != nil else { return .init(.incompletePolicy) }
        guard let text = String(data: bytes, encoding: .utf8),
              let doc = try? Document(text) else { return .init(.invalidFile) }
        let existing = doc.bundleIDs
        let rules = existing ?? [:]
        var normalized = Set<String>()
        for id in rules.keys {
            guard Policy.validID(id), normalized.insert(id.lowercased()).inserted else {
                return .init(.invalidFile)
            }
        }
        var findings = [ConfigurationReview.Finding]()
        for rule in policy.exportedRules {
            let status: ConfigurationReview.Finding.Status
            if let decision = rules[rule.id] {
                status = decision.rawValue == rule.role.rawValue ? .matches : .opposite
            } else {
                status = normalized.contains(rule.id.lowercased()) ? .spelling : .missing
            }
            findings.append(.init(rule: rule, status: status))
        }
        if findings.contains(where: { $0.status == .opposite }) {
            return .init(.differentRule, findings: findings)
        }
        guard (doc.defaultAccess == .deny) == policy.restrictOthers else {
            return .init(.differentDefault, findings: findings)
        }
        if policy.restrictOthers {
            let allowed = policy.identifiers(.allow)
            if rules.contains(where: { $0.value == .allow && !allowed.contains($0.key) }) {
                return .init(.extraAllowedApp, findings: findings)
            }
        }
        let missing = findings.filter { $0.status != .matches }
        guard !missing.isEmpty else { return .init(.matches, findings: findings) }
        let addition: ConfigurationReview.Addition?
        if suggest, !policy.restrictOthers, missing.allSatisfy({ $0.status == .missing }) {
            addition = insertion(in: text, hasTable: existing != nil, ids: missing.map(\.id), policy: policy)
        } else {
            addition = nil
        }
        return .init(.missingRule, findings: findings, addition: addition)
    }

    /// Only offer a conservative insertion if the full document passes a dry run.
    private static func insertion(in text: String, hasTable: Bool, ids: [String],
                                  policy: Policy) -> ConfigurationReview.Addition? {
        let rows = ids.map { "\"\($0)\" = \"deny\"\n" }.joined()
        let table = "[computer_use.macos.bundle_ids]"
        let addition: ConfigurationReview.Addition
        let candidate: String
        if !hasTable {
            addition = .init(placement: .endOfFile, snippet: table + "\n" + rows)
            candidate = text + "\n" + addition.snippet
        } else {
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            let headers = lines.filter {
                let code = $0.prefix(while: { $0 != "#" })
                return code.trimmingCharacters(in: .whitespaces) == table
            }
            guard headers.count == 1, let header = headers.first else { return nil }
            addition = .init(placement: .existingTable, snippet: rows)
            candidate = String(text[..<header.endIndex]) + "\n" + rows + String(text[header.endIndex...])
        }
        guard inspect(Data(candidate.utf8), policy: policy) == .matches else { return nil }
        return addition
    }
}
