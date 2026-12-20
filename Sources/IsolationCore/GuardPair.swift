import Foundation

public enum GuardMode: String, Sendable, CaseIterable {
    case observe, remind, quit
}

/// A binding is selected locally in the Auto Quit edition. It is never part
/// of an imported rules file. The macOS driver must verify its signature again.
public struct ControllerBinding: Equatable, Sendable, Codable {
    public let identifier: String
    public let executable: String
    public let team: String

    public init?(identifier: String, executable: String, team: String) {
        guard Self.isEligible(identifier, executable, team) else { return nil }
        self.identifier = identifier
        self.executable = executable
        self.team = team
    }

    public var valid: Bool { Self.isEligible(identifier, executable, team) }

    private static func isEligible(_ id: String, _ executable: String, _ team: String) -> Bool {
        let name = id.lowercased()
        guard Policy.validID(id), GuardPair.controllerNames.contains(executable.lowercased()),
              !["com.apple.", "com.tencent.", "local.aim."].contains(where: name.hasPrefix),
              !["com.openai.chatgpt", "com.openai.codex", "com.openai.chat"].contains(name),
              !name.contains("wechat"), !name.contains("weixin"),
              team.utf8.count == 10, team.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) })
        else { return false }
        return true
    }
}

/// Only the exact scheduled instance can be considered for an ordinary quit.
/// Never serialize process IDs or use a text match as a quit target.
public struct ControllerInstance: Equatable, Sendable {
    public let processID: Int32
    public let launched: Date
}

public struct GuardPair: Sendable {
    static let controllerNames: Set<String> = ["skydive", "skydivehelper", "skydive helper"]
    static let weChatNames: Set<String> = ["wechat", "weixin", "微信"]

    public enum Fallback: Equatable, Sendable {
        case instruction, unverifiedChat, unbound, ambiguous, rejected, notConfirmed, cooldown, preview
    }

    public enum Plan: Equatable, Sendable {
        case idle, prompt(Fallback), quit(ControllerBinding, ControllerInstance)
    }

    public let overlap: Bool
    public let hasExactChat: Bool
    private let controllers: [AppInfo]

    public init(_ apps: [AppInfo], policy: Policy) {
        let denied = policy.identifiers(.deny)
        var hasChat = false
        var exact = false
        var candidates = [AppInfo]()
        for app in apps {
            let id = app.bundleID ?? ""
            let chat = id.lowercased() == Policy.exampleID.lowercased() || app.hasName(in: Self.weChatNames)
            if chat {
                hasChat = true
                if denied.contains(id) { exact = true }
            } else if app.hasName(in: Self.controllerNames) {
                candidates.append(app)
            }
        }
        controllers = candidates
        hasExactChat = exact
        overlap = hasChat && !candidates.isEmpty
    }

    public func plan(mode: GuardMode, binding: ControllerBinding?) -> Plan {
        guard mode != .observe, overlap else { return .idle }
        guard mode == .quit else { return .prompt(.instruction) }
        guard hasExactChat else { return .prompt(.unverifiedChat) }
        guard let binding, binding.valid else { return .prompt(.unbound) }
        let matches = controllers.filter { $0.bundleID == binding.identifier }
        guard matches.count == 1, let app = matches.first, app.executable == binding.executable,
              let pid = app.processID, pid > 1, let launched = app.launchDate else {
            return .prompt(.ambiguous)
        }
        return .quit(binding, ControllerInstance(processID: pid, launched: launched))
    }
}
