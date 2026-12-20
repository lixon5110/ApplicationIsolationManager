import Foundation

public enum Role: String, Codable, CaseIterable, Sendable {
    case deny, allow, observer
}

public struct Rule: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let role: Role

    public init(_ id: String, _ role: Role) {
        self.id = id
        self.role = role
    }
}

public enum PolicyError: Error, Equatable, Sendable {
    case invalidIdentifier, duplicate, missingDeny, missingAllow, unsupportedVersion, missingOriginal
}

public struct Policy: Equatable, Sendable {
    public static let exampleID = "com.tencent.xinWeChat"
    public private(set) var rules: [Rule] = []
    public var restrictOthers = false
    public var audibleAlert = false

    public init() {
        rules = [Rule(Self.exampleID, .deny)]
    }

    // Accept only an explicit, conservative subset of CFBundleIdentifier syntax.
    // Preserve the installed spelling for Computer Use. No TOML escapes or wildcards.
    public static func validID(_ id: String) -> Bool {
        guard (3...255).contains(id.utf8.count), id.contains(".") else { return false }
        return id.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part.utf8.allSatisfy { c in
                (65...90).contains(c) || (97...122).contains(c) ||
                (48...57).contains(c) || c == 45
            }
        }
    }

    public mutating func add(_ rule: Rule) throws {
        guard Self.validID(rule.id) else { throw PolicyError.invalidIdentifier }
        guard !rules.contains(where: { $0.id.lowercased() == rule.id.lowercased() }) else {
            throw PolicyError.duplicate
        }
        rules.append(rule)
        rules.sort { $0.id < $1.id }
    }

    public mutating func replace(_ id: String, with rule: Rule) throws {
        guard rules.contains(where: { $0.id == id }) else { throw PolicyError.missingOriginal }
        var next = self
        next.remove(id)
        try next.add(rule)
        self = next
    }

    public mutating func remove(_ id: String) {
        rules.removeAll { $0.id == id }
    }

    public func identifiers(_ role: Role) -> Set<String> {
        Set(rules.filter { $0.role == role }.map(\.id))
    }

    public var exportedRules: [Rule] {
        rules.filter { $0.role == .deny || (restrictOthers && $0.role == .allow) }
    }

    public func fragment() throws -> String {
        guard !identifiers(.deny).isEmpty else { throw PolicyError.missingDeny }
        if restrictOthers && identifiers(.allow).isEmpty { throw PolicyError.missingAllow }
        var lines = ["# Computer Use only. Review and merge. Skydive coverage is unverified."]
        if restrictOthers {
            lines += ["[computer_use]", "default_app_access = \"deny\"", ""]
        }
        lines.append("[computer_use.macos.bundle_ids]")
        for rule in exportedRules {
            lines.append("\"\(rule.id)\" = \"\(rule.role.rawValue)\"")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func export(to url: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "toml",
              !["config.toml", "requirements.toml"].contains(url.lastPathComponent.lowercased())
        else { throw CocoaError(.fileWriteInvalidFileName) }
        try Data(fragment().utf8).write(to: url, options: .withoutOverwriting)
    }

    // Revalidate persisted rules through the same gate as interactive edits.
    private struct Archive: Codable {
        let version: Int
        let rules: [Rule]
        let restrictOthers: Bool
        let audibleAlert: Bool
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(Archive(
            version: 1, rules: rules, restrictOthers: restrictOthers, audibleAlert: audibleAlert
        ))
    }

    public init(decoding data: Data) throws {
        let archive = try JSONDecoder().decode(Archive.self, from: data)
        guard archive.version == 1 else { throw PolicyError.unsupportedVersion }
        try self.init(validating: archive.rules, restrictOthers: archive.restrictOthers,
                      audibleAlert: archive.audibleAlert)
    }

    init(validating items: [Rule], restrictOthers: Bool, audibleAlert: Bool) throws {
        var seen = Set<String>()
        for rule in items {
            guard Self.validID(rule.id) else { throw PolicyError.invalidIdentifier }
            guard seen.insert(rule.id.lowercased()).inserted else { throw PolicyError.duplicate }
        }
        rules = items.sorted { $0.id < $1.id }
        self.restrictOthers = restrictOthers
        self.audibleAlert = audibleAlert
    }
}
