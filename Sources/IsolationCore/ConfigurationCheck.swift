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
              let doc = try? TOMLDecoder().decode(Document.self, from: text) else { return .init(.invalidFile) }
        let use = doc.computer_use
        let existing = use?.macos?.bundle_ids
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
        guard (use?.default_app_access == .deny) == policy.restrictOthers else {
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
