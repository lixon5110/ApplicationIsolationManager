import Foundation
import IsolationCore

enum ManagerPage: String, CaseIterable, Identifiable {
    case rules, export, journal, preferences

    var id: String { rawValue }
    var title: String {
        switch self {
        case .rules: "应用"
        case .export: "配置"
        case .journal: "记录"
        case .preferences: "通用"
        }
    }

    var symbol: String {
        switch self {
        case .rules: "macwindow"
        case .export: "doc.text"
        case .journal: "clock.arrow.circlepath"
        case .preferences: "gearshape"
        }
    }
}

struct MenuStatus: Equatable {
    enum Tone { case quiet, watching, caution, conflict }
    let tone: Tone
    let short: String
    let headline: String
    let detail: String
    var symbol: String {
        switch tone {
        case .quiet: "rectangle.on.rectangle"
        case .watching: "rectangle.on.rectangle.fill"
        case .caution: "questionmark.diamond"
        case .conflict: "exclamationmark.triangle.fill"
        }
    }
}

/// No IDs or original names remain in the panel's rows when masking is enabled.
struct PanelRow: Identifiable, Equatable {
    let id: Int
    let kind: AppMatch.Kind
    let bundleID: String?
    let title: String
    let detail: String
    let activity: String
    let running: Bool
    let showDetail: Bool
    let foreground: Bool
}

extension DesktopModel {
    var panelTitle: String {
        guard !maskNames, policy.identifiers(.deny) == [Policy.exampleID],
              warning == nil, !snapshot.hostOnly else { return status.headline }
        switch snapshot.state {
        case .targetInFront: return "微信在前台"
        case .coexistence: return "微信与控制端同时运行"
        case .targetOnly: return "微信正在运行"
        default: return status.headline
        }
    }

    var reviewLabel: String {
        if damagedPreferences { return "本地规则损坏" }
        if (try? policy.fragment()) == nil { return "待完善" }
        if checkingFile { return "核对中…" }
        if reviewExpiry == .changed { return "文件已变更" }
        if reviewExpiry == .elapsed { return "请重新核对" }
        guard let review else { return "未核对" }
        if hasAllowedTarget { return "文件中有允许项" }
        if review.report.addition != nil { return "缺少拒绝项" }
        return review.result == .matches ? "上次核对一致" : "需要检查"
    }

    var hasAllowedTarget: Bool {
        review?.report.findings.contains { $0.rule.role == .deny && $0.status == .opposite } == true
    }

    func fileLabel(for rule: Rule) -> String {
        if rule.role == .allow && !policy.restrictOthers { return "普通模式不导出" }
        guard let finding = review?.report.findings.first(where: { $0.rule == rule }) else {
            return reviewLabel
        }
        return finding.fileLabel
    }

    var reviewNeedsAttention: Bool {
        damagedPreferences || reviewExpiry != nil || (try? policy.fragment()) == nil ||
            (review != nil && review?.result != .matches)
    }

    var status: MenuStatus {
        if snapshot.conflict {
            if snapshot.hostOnly {
                return .init(tone: .caution, short: "有宿主", headline: "发现可能的控制端",
                             detail: "仅发现宿主，无法确认控制端是否在操作。")
            }
            let front = snapshot.state == .targetInFront
            return .init(tone: .conflict, short: front ? "前台共存" : "共存",
                         headline: front ? "敏感应用在前台" : "检测到同时运行",
                         detail: maskNames ? "请先停止控制操作，并另行确认共享已结束。" : "使用 Skydive 时，1 秒内连按两次 Esc 停止当前操作。请另行确认共享已结束。")
        }
        if snapshot.state == .unavailable {
            return .init(tone: .caution, short: "未知", headline: "无法获取应用状态",
                         detail: "暂时没有应用数据，请刷新后再检查。")
        }
        if let issue = warning {
            return .init(tone: .caution, short: "待核对", headline: "请检查应用名单", detail: issue)
        }
        switch snapshot.state {
        case .targetOnly:
            return .init(tone: .watching, short: "目标", headline: "敏感应用运行中",
                         detail: "尚未发现控制端，部分后台助手可能不可见。")
        case .agentOnly where snapshot.hostOnly:
            return .init(tone: .watching, short: "宿主", headline: "发现宿主应用",
                         detail: "宿主正在运行，无法确认控制端是否在操作。")
        case .agentOnly:
            return .init(tone: .watching, short: "控制端", headline: "发现控制端候选",
                         detail: "当前未发现目标应用。后台助手可能不可见。")
        default:
            return .init(tone: .quiet, short: "待机", headline: "未发现应用共存",
                         detail: "助手仅监测运行状态，无法拦截访问。")
        }
    }

    var warning: String? {
        if damagedPreferences { return "本地规则损坏，暂用示例监测。请重置规则。" }
        if policy.identifiers(.deny).isEmpty { return "尚未添加拒绝目标，请先设置应用名单。" }
        if snapshot.unverifiedTargetCount > 0 { return "目标未匹配精确标识符，请核对应用名单。" }
        if hasAllowedTarget { return "所选文件允许了本地拒绝的应用，请检查配置。" }
        return nil
    }

    var panelRows: [PanelRow] {
        var rows: [PanelRow] = []
        let groups: [(AppMatch.Kind, String)] = [(.target, "目标应用"), (.controller, "控制端"), (.host, "宿主应用")]
        for (kind, label) in groups {
            let items = snapshot.matches.filter { $0.kind == kind }
            if items.isEmpty {
                if kind == .host { continue }
                let ids = policy.identifiers(kind == .target ? .deny : .observer)
                let first = ids.sorted().first
                let title: String
                if maskNames { title = label }
                else if ids.count > 1 { title = "\(label) · \(ids.count) 项" }
                else if kind == .target && first == Policy.exampleID { title = "微信" }
                else if let first { title = first }
                else { title = kind == .controller ? "Skydive" : label }
                let unknown = snapshot.state == .unavailable
                let unset = kind == .target && ids.isEmpty
                rows.append(.init(id: rows.count, kind: kind,
                                  bundleID: !maskNames && ids.count == 1 ? first : nil, title: title,
                                  detail: kind == .target ? "拒绝目标" : "控制端候选",
                                  activity: unknown ? "未知" : (unset ? "未设置" : "未发现"),
                                  running: false, showDetail: false, foreground: false))
                continue
            }
            for (index, item) in items.enumerated() {
                let name = maskNames ? label + (items.count > 1 ? " \(index + 1)" : "") : item.name
                let detail: String
                switch kind {
                case .target: detail = item.evidence == .identifier ? "拒绝目标" : "标识待核对"
                case .controller: detail = item.evidence == .identifier ? "观察名单" : "控制端候选"
                case .host: detail = "可能的宿主"
                }
                rows.append(.init(id: rows.count, kind: kind,
                                  bundleID: maskNames ? nil : item.bundleID, title: name,
                                  detail: detail + (item.instances > 1 ? " · \(item.instances) 个实例" : ""),
                                  activity: item.isActive ? "前台" : "运行中",
                                  running: true, showDetail: kind == .host || item.instances > 1 ||
                                      (kind == .target && item.evidence != .identifier), foreground: item.isActive))
            }
        }
        return rows
    }
}

extension Role {
    var label: String {
        switch self {
        case .deny: "拒绝访问"
        case .allow: "允许例外"
        case .observer: "仅观察"
        }
    }
    var symbol: String {
        switch self {
        case .deny: "minus.circle.fill"
        case .allow: "checkmark.circle.fill"
        case .observer: "eye.fill"
        }
    }
}

extension Snapshot.State {
    var title: String {
        switch self {
        case .unavailable: "无法获取应用状态"
        case .noMatch: "未发现匹配应用"
        case .agentOnly: "发现控制端候选或宿主"
        case .targetOnly: "目标应用正在运行"
        case .coexistence: "目标与控制端候选或宿主共存"
        case .targetInFront: "共存期间，目标应用切到前台"
        }
    }
}

extension IsolationCore.Event.Category {
    var title: String {
        switch self {
        case .activity: "动态"
        case .warning: "提醒"
        case .settings: "设置"
        }
    }
}

extension IsolationCore.Event {
    var summary: String {
        switch self {
        case .state(let state): state.title
        case .possibleTarget: "发现未匹配精确标识符的目标"
        case .restoredDefaults: "已重置本地规则"
        case .badArchive: "规则读取失败，导出已停用"
        case .policyChanged: "已保存本地设置"
        case .invalidBundle: "所选应用缺少可用的标识符"
        case .rejectedRule: "标识符格式错误或与现有规则冲突"
        case .saveFailed: "本地设置保存失败"
        case .exported: "已导出规则片段，未自动应用"
        case .exportFailed: "文件名不合适、已存在或不可写"
        case .loginChanged: "登录项登记已更改"
        case .approvalNeeded: "登录项等待系统批准"
        case .loginFailed: "登录项更改失败"
        case .muted: "提示音已临时静音"
        case .resumed: "临时静音已结束"
        case .controllerAppeared: "共存期间发现控制端候选"
        case .controllerGone: "控制端候选不再可见，仍有宿主"
        case .clipboardFailed: "无法复制规则片段"
        case .fileMatched: "所选文件与本地规则一致"
        case .fileMismatch: "配置文件需要检查"
        case .riskChanged: "共存期间新增目标、控制端或切换了前台目标"
        case .fileChanged: "所选文件发生变化，核对结果已清除"
        case .backupSaved: "已备份本地规则"
        case .backupRejected: "无法读取有效规则备份"
        case .backupRestored: "已从备份恢复本地规则"
        case .restoreUndone: "已撤销规则恢复"
        }
    }
}

extension ConfigurationReview.Finding {
    var fileLabel: String {
        switch status {
        case .missing: "缺少规则"
        case .spelling: "大小写不符"
        case .matches, .opposite: actual == .deny ? "文件中为 deny" : "文件中为 allow"
        }
    }
}
