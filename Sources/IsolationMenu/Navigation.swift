import Foundation
import IsolationCore

enum MenuLink {
    case page(ManagerPage)
    case application(PanelRow)
    case reminders
    case preflight
    case addTarget
}

struct RuleDraft: Identifiable {
    let id = UUID()
    let original: Rule?
    let initialID: String
    let role: Role

    init(original: Rule? = nil, candidate: String = "", role: Role = .deny) {
        self.original = original
        initialID = candidate.isEmpty ? original?.id ?? "" : candidate
        self.role = original?.role ?? role
    }

    enum Validation: Equatable {
        case empty, invalid, duplicate, unchanged, ready
    }

    func dropsDenial(_ input: String, role: Role) -> Bool {
        guard let original, original.role == .deny else { return false }
        return role != .deny || input.trimmingCharacters(in: .whitespacesAndNewlines) != original.id
    }

    func validate(_ input: String, role: Role, against policy: Policy) -> Validation {
        let id = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return .empty }
        guard Policy.validID(id) else { return .invalid }
        if original == Rule(id, role) { return .unchanged }
        if policy.rules.contains(where: { $0.id != original?.id && $0.id.lowercased() == id.lowercased() }) {
            return .duplicate
        }
        return .ready
    }
}

enum ReviewExpiry { case changed, elapsed }

struct FileReview: Equatable {
    static let lifetime: TimeInterval = 600
    let report: ConfigurationReview
    let time: Date
    var result: ConfigurationCheck { report.result }
}

extension DesktopModel {
    var selectedRule: Rule? {
        policy.rules.first { $0.id == selectedID }
    }

    func select(_ id: String?) {
        selectedID = id
        query = ""
        roleFilter = nil
    }

    @discardableResult
    func navigate(_ destination: MenuLink) -> Bool {
        // An editor belongs to the shared manager window. A second command
        // should bring it forward without losing the original draft.
        guard draft == nil, removing == nil, pendingRestore == nil, !showPreflight else { return false }
        notice = nil
        switch destination {
        case .page(let next):
            page = next
            if next == .journal { journalFilter = nil }
        case .reminders:
            journalFilter = .warning
            page = .journal
        case .preflight:
            showPreflight = true
        case .addTarget:
            page = .rules
            if !damagedPreferences { draft = RuleDraft() }
        case .application(let row):
            page = .rules
            guard !damagedPreferences, !maskNames else { break }
            if let id = row.bundleID,
               let existing = policy.rules.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
                select(existing.id)
                if existing.id != id { notice = String(localized: "运行中的标识符大小写不同，请按本机应用重新核对。") }
            } else if row.kind == .host {
                notice = String(localized: "仅检测到宿主。无法据此确认 Skydive 正在操作。")
                page = .journal
                journalFilter = nil
            } else {
                let role: Role = row.kind == .target ? .deny : .observer
                if !row.running && !policy.identifiers(role).isEmpty {
                    select(policy.rules.first(where: { $0.role == role })?.id)
                    roleFilter = role
                } else {
                    draft = RuleDraft(candidate: row.bundleID ?? "", role: role)
                }
            }
        }
        return true
    }

    func beginAdding() {
        guard !damagedPreferences, draft == nil, pendingRestore == nil else { return }
        draft = RuleDraft(role: roleFilter ?? .deny)
    }

    func matchName(for rule: Rule) -> String? {
        if let name = snapshot.matches.first(where: { $0.bundleID == rule.id })?.name,
           name != rule.id { return name }
        return rule.id == Policy.exampleID ? String(localized: "微信") : nil
    }

    var filteredRules: [Rule] {
        policy.rules.filter {
            (roleFilter == nil || roleFilter == $0.role) && (query.isEmpty ||
                $0.id.localizedCaseInsensitiveContains(query) ||
                matchName(for: $0)?.localizedCaseInsensitiveContains(query) == true)
        }
    }
}
