import Foundation
import IsolationCore

enum ManagerPage: String, CaseIterable, Identifiable {
    case rules, export, journal, preferences

    var id: String { rawValue }
    var title: String {
        switch self {
        case .rules: String(localized: "应用")
        case .export: String(localized: "配置")
        case .journal: String(localized: "记录")
        case .preferences: String(localized: "通用")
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
        case .targetInFront: return String(localized: "微信在前台")
        case .coexistence: return String(localized: "微信与控制端同时运行")
        case .targetOnly: return String(localized: "微信正在运行")
        default: return status.headline
        }
    }

    var reviewLabel: String {
        if damagedPreferences { return String(localized: "本地规则损坏") }
        if (try? policy.fragment()) == nil { return String(localized: "待完善") }
        if checkingFile { return String(localized: "核对中…") }
        if reviewExpiry == .changed { return String(localized: "文件已变更") }
        if reviewExpiry == .elapsed { return String(localized: "请重新核对") }
        guard let review else { return String(localized: "未核对") }
        if hasAllowedTarget { return String(localized: "文件中有允许项") }
        if review.report.addition != nil { return String(localized: "缺少拒绝项") }
        return review.result == .matches ? String(localized: "上次核对一致") : String(localized: "需要检查")
    }

    var hasAllowedTarget: Bool {
        review?.report.findings.contains { $0.rule.role == .deny && $0.status == .opposite } == true
    }

    func fileLabel(for rule: Rule) -> String {
        if rule.role == .allow && !policy.restrictOthers { return String(localized: "普通模式不导出") }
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
                return .init(tone: .caution, short: String(localized: "有宿主"), headline: String(localized: "发现可能的控制端"),
                             detail: String(localized: "仅发现宿主，无法确认控制端是否在操作。"))
            }
            let front = snapshot.state == .targetInFront
            return .init(tone: .conflict, short: front ? String(localized: "前台共存") : String(localized: "共存"),
                         headline: front ? String(localized: "敏感应用在前台") : String(localized: "检测到同时运行"),
                         detail: maskNames ? String(localized: "请先停止控制操作，并另行确认共享已结束。") : String(localized: "使用 Skydive 时，1 秒内连按两次 Esc 停止当前操作。请另行确认共享已结束。"))
        }
        if snapshot.state == .unavailable {
            return .init(tone: .caution, short: String(localized: "未知"), headline: String(localized: "无法获取应用状态"),
                         detail: String(localized: "暂时没有应用数据，请刷新后再检查。"))
        }
        if let issue = warning {
            let heading = appWarning == nil ? String(localized: "请核对配置文件") : String(localized: "请检查应用名单")
            return .init(tone: .caution, short: String(localized: "待核对"), headline: heading, detail: issue)
        }
        switch snapshot.state {
        case .targetOnly:
            return .init(tone: .watching, short: String(localized: "目标"), headline: String(localized: "敏感应用运行中"),
                         detail: String(localized: "尚未发现控制端，部分后台助手可能不可见。"))
        case .agentOnly where snapshot.hostOnly:
            return .init(tone: .watching, short: String(localized: "宿主"), headline: String(localized: "发现宿主应用"),
                         detail: String(localized: "宿主正在运行，无法确认控制端是否在操作。"))
        case .agentOnly:
            return .init(tone: .watching, short: String(localized: "控制端"), headline: String(localized: "发现控制端候选"),
                         detail: String(localized: "当前未发现目标应用。后台助手可能不可见。"))
        default:
            return .init(tone: .quiet, short: String(localized: "待机"), headline: String(localized: "未发现应用共存"),
                         detail: String(localized: "后台助手可能不可见，请单独确认共享状态。"))
        }
    }

    private var appWarning: String? {
        if damagedPreferences { return String(localized: "本地规则损坏，暂用示例监测。请重置规则。") }
        if policy.identifiers(.deny).isEmpty { return String(localized: "尚未添加拒绝目标，请先设置应用名单。") }
        if snapshot.unverifiedTargetCount > 0 { return String(localized: "目标未匹配精确标识符，请核对应用名单。") }
        return nil
    }

    var warning: String? {
        if let appWarning { return appWarning }
        if reviewExpiry == .changed { return String(localized: "所选文件已变更，请重新核对拒绝规则。") }
        if hasAllowedTarget { return String(localized: "所选文件允许了本地拒绝的应用，请检查配置。") }
        if let review, review.result != .matches {
            return String(localized: "上次核对没有确认全部预期规则，请查看配置。")
        }
        return nil
    }

    var panelRows: [PanelRow] {
        var rows: [PanelRow] = []
        let groups: [(AppMatch.Kind, String)] = [(.target, String(localized: "目标应用")), (.controller, String(localized: "控制端")), (.host, String(localized: "宿主应用"))]
        for (kind, label) in groups {
            let items = snapshot.matches.filter { $0.kind == kind }
            if items.isEmpty {
                if kind == .host { continue }
                let ids = policy.identifiers(kind == .target ? .deny : .observer)
                let first = ids.sorted().first
                let title: String
                if maskNames { title = label }
                else if ids.count > 1 { title = String(localized: "\(label) · \(ids.count) 项") }
                else if kind == .target && first == Policy.exampleID { title = String(localized: "微信") }
                else if let first { title = first }
                else { title = kind == .controller ? "Skydive" : label }
                let unknown = snapshot.state == .unavailable
                let unset = kind == .target && ids.isEmpty
                rows.append(.init(id: rows.count, kind: kind,
                                  bundleID: !maskNames && ids.count == 1 ? first : nil, title: title,
                                  detail: kind == .target ? String(localized: "拒绝目标") : String(localized: "控制端候选"),
                                  activity: unknown ? String(localized: "未知") : (unset ? String(localized: "未设置") : String(localized: "未发现")),
                                  running: false, showDetail: false, foreground: false))
                continue
            }
            for (index, item) in items.enumerated() {
                let name = maskNames ? label + (items.count > 1 ? " \(index + 1)" : "") : item.name
                let detail: String
                switch kind {
                case .target: detail = item.evidence == .identifier ? String(localized: "拒绝目标") : String(localized: "标识待核对")
                case .controller: detail = item.evidence == .identifier ? String(localized: "观察名单") : String(localized: "控制端候选")
                case .host: detail = String(localized: "可能的宿主")
                }
                rows.append(.init(id: rows.count, kind: kind,
                                  bundleID: maskNames ? nil : item.bundleID, title: name,
                                  detail: detail + (item.instances > 1 ? String(localized: " · \(item.instances) 个实例") : ""),
                                  activity: item.isActive ? String(localized: "前台") : String(localized: "运行中"),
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
        case .deny: String(localized: "拒绝访问")
        case .allow: String(localized: "允许例外")
        case .observer: String(localized: "仅观察")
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
        case .unavailable: String(localized: "无法获取应用状态")
        case .noMatch: String(localized: "未发现匹配应用")
        case .agentOnly: String(localized: "发现控制端候选或宿主")
        case .targetOnly: String(localized: "目标应用正在运行")
        case .coexistence: String(localized: "目标与控制端候选或宿主共存")
        case .targetInFront: String(localized: "共存期间，目标应用切到前台")
        }
    }
}

extension IsolationCore.Event.Category {
    var title: String {
        switch self {
        case .activity: String(localized: "动态")
        case .warning: String(localized: "提醒")
        case .settings: String(localized: "设置")
        }
    }
}

extension IsolationCore.Event {
    var summary: String {
        switch self {
        case .state(let state): state.title
        case .possibleTarget: String(localized: "发现未匹配精确标识符的目标")
        case .restoredDefaults: String(localized: "已重置本地规则")
        case .badArchive: String(localized: "规则读取失败，导出已停用")
        case .policyChanged: String(localized: "已保存本地设置")
        case .invalidBundle: String(localized: "所选应用缺少可用的标识符")
        case .rejectedRule: String(localized: "标识符格式错误或与现有规则冲突")
        case .saveFailed: String(localized: "本地设置保存失败")
        case .exported: String(localized: "已导出规则片段，未自动应用")
        case .exportFailed: String(localized: "文件名不合适、已存在或不可写")
        case .loginChanged: String(localized: "登录项登记已更改")
        case .approvalNeeded: String(localized: "登录项等待系统批准")
        case .loginFailed: String(localized: "登录项更改失败")
        case .muted: String(localized: "提示音已临时静音")
        case .resumed: String(localized: "临时静音已结束")
        case .controllerAppeared: String(localized: "共存期间发现控制端候选")
        case .controllerGone: String(localized: "控制端候选不再可见，仍有宿主")
        case .clipboardFailed: String(localized: "无法复制规则片段")
        case .fileMatched: String(localized: "所选文件与本地规则一致")
        case .fileMismatch: String(localized: "配置文件需要检查")
        case .riskChanged: String(localized: "共存期间新增目标、控制端或切换了前台目标")
        case .fileChanged: String(localized: "所选文件发生变化，核对结果已清除")
        case .backupSaved: String(localized: "已备份本地规则")
        case .backupRejected: String(localized: "无法读取有效规则备份")
        case .backupRestored: String(localized: "已从备份恢复本地规则")
        case .restoreUndone: String(localized: "已撤销规则恢复")
        case .guardChanged: String(localized: "已更改共存处理方式")
        case .guardPrompt: String(localized: "已显示共存提醒")
        case .quitRequested: String(localized: "已向选定应用请求正常退出，等待确认")
        case .quitNotConfirmed: String(localized: "无法确认退出，请手动检查")
        case .controllerNoLongerListed: String(localized: "所选控制端实例不再可见")
        case .bindingRejected: String(localized: "未能核实所选控制端的身份")
        }
    }
}

extension ConfigurationReview.Finding {
    var fileLabel: String {
        switch status {
        case .missing: String(localized: "缺少规则")
        case .spelling: String(localized: "大小写不符")
        case .matches, .opposite: actual == .deny ? String(localized: "文件中为 deny") : String(localized: "文件中为 allow")
        }
    }
}
