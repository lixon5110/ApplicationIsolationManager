import Foundation

/// In-memory only. A contiguous period is counted once, including foreground changes.
public struct Session: Equatable, Sendable {
    public private(set) var count = 0
    public private(set) var since: Date?
    public private(set) var mutedUntil: Date?

    public init() {}

    public mutating func update(conflict: Bool, at now: Date) {
        if conflict && since == nil {
            since = now
            count += 1
        } else if !conflict {
            since = nil
        }
    }

    public func elapsed(at now: Date) -> Int {
        guard let since else { return 0 }
        return max(0, Int(now.timeIntervalSince(since)))
    }

    public mutating func silence(forMinutes minutes: Int, at now: Date) {
        mutedUntil = minutes > 0 ? now.addingTimeInterval(TimeInterval(minutes) * 60) : nil
    }

    public func isMuted(at now: Date) -> Bool {
        guard let deadline = mutedUntil else { return false }
        return deadline > now
    }

    @discardableResult
    public mutating func expireMute(at now: Date) -> Bool {
        guard mutedUntil != nil, !isMuted(at: now) else { return false }
        mutedUntil = nil
        return true
    }
}

public enum Event: Equatable, Sendable {
    public enum Category: CaseIterable, Sendable { case activity, warning, settings }

    case state(Observation.State), possibleTarget, restoredDefaults, badArchive
    case policyChanged, rejectedRule, invalidBundle, saveFailed, exported, exportFailed
    case loginChanged, approvalNeeded, loginFailed
    case muted, resumed, controllerAppeared, controllerGone, clipboardFailed, fileMatched, fileMismatch
    case riskChanged, fileChanged, backupSaved, backupRejected, backupRestored, restoreUndone
    case guardChanged, guardPrompt, quitRequested, quitNotConfirmed, controllerNoLongerListed, bindingRejected

    public var category: Category {
        switch self {
        case .state(.targetInFront), .state(.coexistence), .state(.unavailable), .controllerAppeared,
             .possibleTarget, .badArchive, .rejectedRule, .invalidBundle, .saveFailed, .exportFailed,
             .approvalNeeded, .loginFailed, .clipboardFailed, .fileMismatch,
             .riskChanged, .fileChanged, .backupRejected, .guardPrompt, .quitNotConfirmed, .bindingRejected: .warning
        case .controllerNoLongerListed: .activity
        case .state, .controllerGone: .activity
        default: .settings
        }
    }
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

    public func filtered(by category: Event.Category?) -> [Entry] {
        guard let category else { return entries }
        return entries.filter { $0.event.category == category }
    }

    public mutating func clear() { entries.removeAll() }
}
