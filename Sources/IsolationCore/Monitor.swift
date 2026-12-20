import Foundation

public struct AppInfo: Sendable {
    public let bundleID: String?
    public let name: String?
    public let executable: String?
    public let isActive: Bool

    public init(bundleID: String?, name: String? = nil, executable: String? = nil,
                isActive: Bool = false) {
        self.bundleID = bundleID
        self.name = name
        self.executable = executable
        self.isActive = isActive
    }

    fileprivate func hasName(in names: Set<String>) -> Bool {
        [name, executable].compactMap { $0?.lowercased() }.contains { names.contains($0) }
    }
}

public struct Observation: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case unavailable, noMatch, agentOnly, targetOnly, coexistence, targetInFront
    }

    private static let helperNames: Set<String> = [
        "skydive", "skydivehelper", "skydive helper", "codex computer use"
    ]
    private static let hostNames: Set<String> = ["codex", "chatgpt"]
    private static let weChatNames: Set<String> = ["wechat", "weixin", "微信"]

    public private(set) var state: State = .unavailable
    public private(set) var targetCount = 0
    public private(set) var unverifiedTargetCount = 0
    public private(set) var agentCount = 0
    public private(set) var hostOnlyCount = 0

    public var conflict: Bool { state == .coexistence || state == .targetInFront }

    public init() {}

    public init(_ apps: [AppInfo], policy: Policy) {
        guard !apps.isEmpty else { return }
        let targets = policy.identifiers(.deny)
        let observers = policy.identifiers(.observer)
        let folded = Set(targets.map { $0.lowercased() })
        var active = false
        for app in apps {
            let id = app.bundleID ?? ""
            let exact = targets.contains(id)
            // Near matches can trigger warnings but must never be exported as verified IDs.
            if exact || folded.contains(id.lowercased()) || app.hasName(in: Self.weChatNames) {
                targetCount += 1
                if !exact { unverifiedTargetCount += 1 }
                active = active || app.isActive
            }
            if observers.contains(id) || app.hasName(in: Self.helperNames) {
                agentCount += 1
            } else if app.hasName(in: Self.hostNames) {
                hostOnlyCount += 1
            }
        }
        switch (targetCount > 0, agentCount + hostOnlyCount > 0) {
        case (true, true): state = active ? .targetInFront : .coexistence
        case (true, false): state = .targetOnly
        case (false, true): state = .agentOnly
        case (false, false): state = .noMatch
        }
    }

    public func shouldAlert(after previous: Observation) -> Bool {
        conflict && (!previous.conflict ||
            (state == .targetInFront && previous.state != .targetInFront) ||
            (agentCount > 0 && previous.agentCount == 0))
    }
}

public enum Event: Equatable, Sendable {
    case state(Observation.State), possibleTarget, restoredDefaults, badArchive
    case policyChanged, rejectedRule, invalidBundle, saveFailed, exported, exportFailed
    case loginChanged, approvalNeeded, loginFailed
}

// No arbitrary message strings, app names, process identifiers or window contents.
public struct Journal: Sendable {
    public struct Entry: Identifiable, Sendable {
        public let id = UUID()
        public let time: Date
        public let event: Event
    }

    public private(set) var entries: [Entry] = []
    public static let capacity = 100
    public init() {}

    public mutating func append(_ event: Event, at date: Date = Date()) {
        entries.insert(Entry(time: date, event: event), at: 0)
        if entries.count > Self.capacity { entries.removeLast() }
    }

    public mutating func clear() { entries.removeAll() }
}
