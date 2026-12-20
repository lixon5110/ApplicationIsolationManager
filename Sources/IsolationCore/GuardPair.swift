import Foundation

public enum GuardMode: String, Sendable, CaseIterable {
    case observe, remind, quit
}

/// Consent belongs to two particular local installations. It is never part of
/// an imported policy, activity log or diagnosis. Codable input is untrusted.
public struct SignedApp: Equatable, Sendable, Codable {
    public let identifier: String
    public let executable: String
    public let team: String
    public let path: String

    public init(identifier: String, executable: String, team: String, path: String) {
        self.identifier = identifier
        self.executable = executable
        self.team = team
        self.path = path
    }

    private var valid: Bool {
        let folded = identifier.lowercased()
        guard Policy.validID(identifier),
              !GuardPair.hostIDs.contains(folded),
              !["com.apple.", "local.aim."].contains(where: folded.hasPrefix),
              team.utf8.count == 10, team.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) }),
              path.hasPrefix("/"), path.utf8.count <= 4096,
              path.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
                      && $0.properties.generalCategory != .format
              }) else { return false }
        let parts = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard let last = parts.last, last.count > 4, last.lowercased().hasSuffix(".app") else { return false }
        return parts.dropLast().allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".." && !$0.lowercased().hasSuffix(".app")
        }
    }

    public var validWeChat: Bool {
        valid && GuardPair.weChatNames.contains(executable.lowercased())
            && !identifier.lowercased().contains("skydive")
    }

    public var validController: Bool {
        let name = identifier.lowercased()
        return valid && GuardPair.controllerNames.contains(executable.lowercased())
            && !name.hasPrefix("com.tencent.") && !name.contains("wechat") && !name.contains("weixin")
    }
}

public struct ControllerBinding: Equatable, Sendable, Codable {
    public let chat: SignedApp
    public let controller: SignedApp

    public init?(chat: SignedApp, controller: SignedApp) {
        self.chat = chat
        self.controller = controller
        guard valid else { return nil }
    }

    public var identifier: String { controller.identifier }
    public var executable: String { controller.executable }
    public var team: String { controller.team }
    public var valid: Bool {
        chat.validWeChat && controller.validController
            && chat.identifier.lowercased() != controller.identifier.lowercased()
            && chat.path.lowercased() != controller.path.lowercased()
            && chat.team != controller.team
    }
}

/// Never serialize process IDs or use a text match as a quit target.
public struct ControllerInstance: Equatable, Sendable {
    public let processID: Int32
    public let launched: Date
    public let chatPID: Int32
    public let chatLaunched: Date
}

public struct GuardPair: Sendable {
    static let controllerNames: Set<String> = ["skydive", "skydivehelper", "skydive helper"]
    static let weChatNames: Set<String> = ["wechat", "weixin", "微信"]
    static let hostIDs: Set<String> = ["com.openai.chatgpt", "com.openai.codex", "com.openai.chat"]

    public enum Fallback: Equatable, Sendable {
        case instruction, unverifiedChat, unbound, ambiguous, rejected, notConfirmed, cooldown, preview
        case hostOnly, related, changed, inactive
    }

    public enum Plan: Equatable, Sendable {
        case idle, prompt(Fallback), quit(ControllerBinding, ControllerInstance)
    }

    /// Used only for in-memory alert deduplication. No paths or window metadata.
    public struct Key: Hashable, Sendable {
        let id: String
        let pid: Int32?
        let start: Date?

        /// Missing metadata is common early in a launch. Remember an observed
        /// start date and rearm only after observing a different generation.
        public func reconciling(_ previous: Set<Self>) -> (key: Self, isNew: Bool) {
            guard let pid, pid > 1, let old = previous.first(where: { $0.pid == pid }) else {
                return (self, !previous.contains(self))
            }
            guard let start else { return (old, false) }
            return (self, old.start != nil && old.start != start)
        }
    }

    public let overlap: Bool
    public let hasExactChat: Bool
    public let chatInFront: Bool
    public let riskKeys: Set<Key>
    public let hostKeys: Set<Key>
    public let controllers: [AppInfo]
    public let chats: [AppInfo]
    private let related: Bool
    private let hostOnly: Bool

    public init(_ apps: [AppInfo], policy: Policy, binding: ControllerBinding? = nil) {
        let binding = binding?.valid == true ? binding : nil
        let denied = policy.identifiers(.deny)
        let observed = policy.identifiers(.observer)
        var targets = [AppInfo]()
        var candidates = [AppInfo]()
        var keys = Set<Key>(), hosts = Set<Key>()
        var otherTarget = false, otherController = false
        for app in apps {
            let id = app.bundleID ?? ""
            let folded = id.lowercased()
            let key = Key(id: app.bundleID ?? app.executable ?? app.name ?? "",
                          pid: app.processID, start: app.launchDate)
            if folded == Policy.exampleID.lowercased() || folded == binding?.chat.identifier.lowercased() {
                targets.append(app)
            } else if folded == binding?.identifier.lowercased() || app.hasName(in: Self.controllerNames) {
                candidates.append(app)
            } else if app.hasName(in: Self.weChatNames) {
                targets.append(app)
            } else if app.hasName(in: ["codex computer use"]) || observed.contains(id) {
                otherController = true
            } else if Self.hostIDs.contains(folded) || app.hasName(in: ["codex", "chatgpt"]) {
                hosts.insert(key)
                continue
            } else if denied.contains(id) {
                otherTarget = true
            } else { continue }
            keys.insert(key)
        }
        chats = targets
        controllers = candidates
        riskKeys = keys
        hostKeys = hosts
        hasExactChat = targets.contains { denied.contains($0.bundleID ?? "") }
        overlap = !targets.isEmpty && !candidates.isEmpty
        chatInFront = targets.contains { $0.isActive }
        hostOnly = !targets.isEmpty && !hosts.isEmpty
        related = (!targets.isEmpty || otherTarget) && (otherController || !candidates.isEmpty)
    }

    public func plan(mode: GuardMode, binding: ControllerBinding?, includeHosts: Bool = false) -> Plan {
        guard mode != .observe else { return .idle }
        guard overlap else {
            if related { return .prompt(.related) }
            return includeHosts && hostOnly ? .prompt(.hostOnly) : .idle
        }
        guard mode == .quit else { return .prompt(.instruction) }
        guard hasExactChat else { return .prompt(.unverifiedChat) }
        guard let binding, binding.valid else { return .prompt(.unbound) }
        guard controllers.count == 1, chats.count == 1, let app = controllers.first, let chat = chats.first,
              app.bundleID == binding.identifier, chat.bundleID == binding.chat.identifier else {
            return .prompt(.ambiguous)
        }
        guard app.executable == binding.executable, chat.executable == binding.chat.executable else {
            return .prompt(.changed)
        }
        guard let pid = app.processID, pid > 1, let launched = app.launchDate,
              let chatPID = chat.processID, chatPID > 1, chatPID != pid, let chatLaunched = chat.launchDate
        else { return .prompt(.ambiguous) }
        return .quit(binding, ControllerInstance(processID: pid, launched: launched,
                                                 chatPID: chatPID, chatLaunched: chatLaunched))
    }
}
