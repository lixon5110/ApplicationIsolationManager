import Foundation

/// Portable rules only. This format deliberately excludes UI preferences,
/// login settings, audible alerts, live app data, journal and TOML contents.
public struct RuleBackup: Equatable, Sendable {
    public enum Failure: Error { case unsupportedFormat, wrongFile, tooLarge, stalePreview }
    public static let maximumBytes = 1_048_576
    public static let maximumRules = 2_048

    private struct Document: Codable {
        let format: String
        let version: Int
        let restrictOthers: Bool
        let rules: [Rule]
    }

    public let rules: [Rule]
    public let restrictOthers: Bool

    public init(_ policy: Policy) {
        rules = policy.rules
        restrictOthers = policy.restrictOthers
    }

    public init(decoding data: Data) throws {
        guard data.count <= Self.maximumBytes else { throw Failure.tooLarge }
        let doc = try JSONDecoder().decode(Document.self, from: data)
        guard doc.format == "local.aim.rules", doc.version == 1 else { throw Failure.unsupportedFormat }
        guard doc.rules.count <= Self.maximumRules else { throw Failure.tooLarge }
        let policy = try Policy(validating: doc.rules, restrictOthers: doc.restrictOthers, audibleAlert: false)
        _ = try policy.fragment()
        self.init(policy)
    }

    public init(reading url: URL) throws {
        guard url.pathExtension.lowercased() == "json" else { throw Failure.wrongFile }
        try self.init(decoding: SelectedFile.read(url, limit: Self.maximumBytes))
    }

    public func encoded() throws -> Data {
        guard rules.count <= Self.maximumRules else { throw Failure.tooLarge }
        let policy = try replacingRules(in: Policy())
        _ = try policy.fragment()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Document(format: "local.aim.rules", version: 1,
                                               restrictOthers: restrictOthers, rules: rules))
        guard data.count <= Self.maximumBytes else { throw Failure.tooLarge }
        return data
    }

    public func save(to url: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else { throw Failure.wrongFile }
        try encoded().write(to: url, options: .withoutOverwriting)
    }

    fileprivate func replacingRules(in policy: Policy) throws -> Policy {
        try Policy(validating: rules, restrictOthers: restrictOthers, audibleAlert: policy.audibleAlert)
    }
}

public struct RuleRestore: Identifiable, Sendable {
    public struct Change: Identifiable, Sendable {
        public let id: String
        public let before: Role?
        public let after: Role?
        public var removesDenial: Bool { before == .deny && after != .deny }
    }

    public let id = UUID()
    public let original: RuleBackup
    public let proposed: RuleBackup
    public let changes: [Change]
    public var changesDefault: Bool { original.restrictOthers != proposed.restrictOthers }
    public var isUnchanged: Bool { !changesDefault && changes.isEmpty }
    public var needsExtraReview: Bool {
        (changesDefault && !proposed.restrictOthers) ||
            changes.contains(where: \.removesDenial) ||
            (proposed.restrictOthers && changes.contains { $0.after == .allow }) ||
            (changesDefault && proposed.restrictOthers && proposed.rules.contains { $0.role == .allow })
    }

    public init(current: Policy, proposed: RuleBackup) {
        self.original = RuleBackup(current)
        self.proposed = proposed
        let old = Dictionary(uniqueKeysWithValues: current.rules.map { ($0.id, $0.role) })
        let new = Dictionary(uniqueKeysWithValues: proposed.rules.map { ($0.id, $0.role) })
        changes = Set(old.keys).union(new.keys).sorted().compactMap { id in
            guard old[id] != new[id] else { return nil }
            return Change(id: id, before: old[id], after: new[id])
        }
    }

    /// Keep unrelated changes made while the import sheet was open, but
    /// never overwrite a more recent change to the rules or strict mode.
    public func applying(to current: Policy) throws -> Policy {
        guard RuleBackup(current) == original else { throw RuleBackup.Failure.stalePreview }
        let updated = try proposed.replacingRules(in: current)
        _ = try updated.fragment()
        return updated
    }

    public func undoing(in current: Policy) throws -> Policy {
        guard RuleBackup(current) == proposed else { throw RuleBackup.Failure.stalePreview }
        return try original.replacingRules(in: current)
    }
}
