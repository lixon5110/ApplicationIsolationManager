import Foundation

public struct AppInfo: Sendable {
    public let bundleID: String?
    public let name: String?
    public let executable: String?
    public let isActive: Bool
    public let processID: Int32?
    public let launchDate: Date?

    public init(bundleID: String?, name: String? = nil, executable: String? = nil,
                isActive: Bool = false, processID: Int32? = nil, launchDate: Date? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.executable = executable
        self.isActive = isActive
        self.processID = processID
        self.launchDate = launchDate
    }

    func hasName(in names: Set<String>) -> Bool {
        [name, executable].compactMap { $0?.lowercased() }.contains { names.contains($0) }
    }

    public var displayName: String {
        for name in [name, executable, bundleID].compactMap({ $0 }) {
            let safe = name.unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
            }
            let trimmed = String(safe).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return String(trimmed.prefix(96)) }
        }
        return NSLocalizedString("未知应用", comment: "Fallback for unnamed apps")
    }
}

/// Transient UI data, deliberately excluded from preferences and the journal.
public struct AppMatch: Equatable, Identifiable, Sendable {
    public enum Kind: Int, Sendable { case target, controller, host }
    public enum Evidence: Sendable { case identifier, name, caseVariant }
    public let kind: Kind
    public let evidence: Evidence
    public let bundleID: String?
    public let name: String
    public fileprivate(set) var isActive: Bool
    public fileprivate(set) var instances: Int = 1
    public var id: String { "\(kind.rawValue)/" + (bundleID.map { "id/" + $0 } ?? "name/" + name) }
}

public struct Observation: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case unavailable, noMatch, agentOnly, targetOnly, coexistence, targetInFront
    }

    private static let helperNames = GuardPair.controllerNames.union(["codex computer use"])
    private static let hostNames: Set<String> = ["codex", "chatgpt"]

    public private(set) var state: State = .unavailable
    public private(set) var targetCount = 0
    public private(set) var unverifiedTargetCount = 0
    public private(set) var agentCount = 0
    public private(set) var hostOnlyCount = 0
    public private(set) var matches: [AppMatch] = []

    public var conflict: Bool { state == .coexistence || state == .targetInFront }
    public var hostOnly: Bool { agentCount == 0 && hostOnlyCount > 0 }

    public init() {}

    public init(_ apps: [AppInfo], policy: Policy, binding: ControllerBinding? = nil) {
        guard !apps.isEmpty else { return }
        let binding = binding?.valid == true ? binding : nil
        let targets = policy.identifiers(.deny)
        let observers = policy.identifiers(.observer)
        let folded = Set(targets.map { $0.lowercased() })
        var grouped: [String: AppMatch] = [:]
        var active = false
        for app in apps {
            let id = app.bundleID ?? ""
            // A single process cannot create a conflict with itself. A known
            // identity must not disappear because of a stale or imported role.
            let kind: AppMatch.Kind
            let evidence: AppMatch.Evidence
            if id.lowercased() == Policy.exampleID.lowercased() ||
                id.lowercased() == binding?.chat.identifier.lowercased() {
                kind = .target
                evidence = targets.contains(id) ? .identifier : (folded.contains(id.lowercased()) ? .caseVariant : .name)
            } else if id.lowercased() == binding?.identifier.lowercased() ||
                        app.hasName(in: GuardPair.controllerNames) {
                kind = .controller
                evidence = observers.contains(id) || binding?.identifier == id ? .identifier : .name
            } else if targets.contains(id) {
                kind = .target
                evidence = .identifier
            } else if observers.contains(id) {
                kind = .controller
                evidence = .identifier
            } else if folded.contains(id.lowercased()) {
                kind = .target
                evidence = .caseVariant
            } else if app.hasName(in: GuardPair.weChatNames) {
                kind = .target
                evidence = .name
            } else if app.hasName(in: Self.helperNames) {
                kind = .controller
                evidence = .name
            } else if app.hasName(in: Self.hostNames) || GuardPair.hostIDs.contains(id.lowercased()) {
                kind = .host
                evidence = .name
            } else {
                continue
            }

            switch kind {
            case .target:
                targetCount += 1
                if evidence != .identifier { unverifiedTargetCount += 1 }
                active = active || app.isActive
            case .controller: agentCount += 1
            case .host: hostOnlyCount += 1
            }

            let row = AppMatch(kind: kind, evidence: evidence,
                               bundleID: id.isEmpty ? nil : id, name: app.displayName,
                               isActive: app.isActive)
            if var existing = grouped[row.id] {
                existing.instances += 1
                existing.isActive = existing.isActive || app.isActive
                grouped[row.id] = existing
            } else {
                grouped[row.id] = row
            }
        }
        matches = grouped.values.sorted {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            if $0.isActive != $1.isActive { return $0.isActive }
            return $0.id < $1.id
        }
        switch (targetCount > 0, agentCount + hostOnlyCount > 0) {
        case (true, true): state = active ? .targetInFront : .coexistence
        case (true, false): state = .targetOnly
        case (false, true): state = .agentOnly
        case (false, false): state = .noMatch
        }
    }

    public func shouldAlert(after previous: Observation) -> Bool {
        guard conflict else { return false }
        if !previous.conflict { return true }
        // A second target or a newly visible helper can join a session
        // without changing its overall state. Repeated instances and
        // workspace refreshes of the same application need no second alert.
        let known = Set(previous.matches.map(\.id))
        let active = Set(previous.matches.filter { $0.isActive && $0.kind == .target }.map(\.id))
        return matches.contains {
            ($0.kind != .host && !known.contains($0.id)) ||
            ($0.kind == .target && $0.isActive && !active.contains($0.id))
        }
    }
}
