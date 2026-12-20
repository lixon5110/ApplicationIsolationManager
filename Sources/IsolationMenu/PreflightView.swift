import Foundation
import IsolationCore
import SwiftUI

/// A point-in-time description of local evidence. The result keeps no app names,
/// paths or identifiers and has no “safe” state.
struct PreflightReport {
    struct GuardState {
        var binding: ControllerBinding?
        var attention: GuardPair.Fallback?
        var requested = false
        var verifying = false
        var paused = false
        var overlap = false
        var needsRebind = false
    }

    enum Control { case unavailable, pending, verifying, unresolved, candidate, watched, host, unseen }
    enum Target { case damaged, conflicting, missing, unverified, selected, bound }
    enum File { case incomplete, checking, expired, unchecked, allowed, different, unverified, denied }

    let control: Control
    let target: Target
    let file: File
    let needsRebind: Bool
    let masked: Bool

    init(snapshot: IsolationCore.Observation, policy: Policy, confirmedIDs: Set<String>,
         state: GuardState = .init(), review: ConfigurationReview? = nil,
         checking: Bool = false, expired: Bool = false, damaged: Bool = false, masked: Bool = false) {
        self.masked = masked
        needsRebind = state.needsRebind
        if state.paused || snapshot.state == .unavailable || state.attention == .inactive {
            control = .unavailable
        } else if state.verifying {
            control = .verifying
        } else if state.requested {
            control = .pending
        } else if let reason = state.attention, reason != .hostOnly && reason != .related {
            control = .unresolved
        } else if state.overlap || snapshot.matches.contains(where: { item in
            item.kind == .controller && (item.bundleID != nil && item.bundleID == state.binding?.identifier ||
                ["skydive", "skydivehelper", "skydive helper"].contains(item.name.lowercased()))
        }) {
            control = .candidate
        } else if snapshot.agentCount > 0 || state.attention == .related {
            control = .watched
        } else if snapshot.hostOnly || state.attention == .hostOnly {
            control = .host
        } else {
            control = .unseen
        }

        // The chooser also confirms unrelated apps. Never infer the chat from
        // the first deny entry, a filename alone or a successful file check.
        let denied = policy.identifiers(.deny)
        let bound = state.binding.flatMap { $0.valid ? $0.chat.identifier : nil }
        var candidates = confirmedIDs.filter { $0.lowercased() == Policy.exampleID.lowercased() }
        if let bound { candidates.insert(bound) }
        for item in snapshot.matches where item.kind == .target {
            guard let id = item.bundleID else { continue }
            if id.lowercased() == Policy.exampleID.lowercased() ||
                ["wechat", "weixin", "微信"].contains(item.name.lowercased()) {
                candidates.insert(id)
            }
        }
        let id = candidates.count == 1 ? candidates.first : nil
        if damaged {
            target = .damaged
        } else if denied.isEmpty || id.map({ !denied.contains($0) }) == true {
            target = .missing
        } else if candidates.count > 1 || snapshot.unverifiedTargetCount > 0 {
            target = .conflicting
        } else if let id, id == bound {
            target = .bound
        } else if let id, confirmedIDs.contains(id) {
            target = .selected
        } else {
            target = .unverified
        }

        if damaged || denied.isEmpty || (policy.restrictOthers && policy.identifiers(.allow).isEmpty) {
            file = .incomplete
        } else if checking {
            file = .checking
        } else if expired {
            file = .expired
        } else if let review {
            if review.findings.contains(where: { $0.rule.role == .deny && $0.actual == .allow }) {
                file = .allowed
            } else if review.result != .matches || review.findings.map(\.rule) != policy.exportedRules {
                file = .different
            } else if (target == .bound || target == .selected),
                      review.findings.contains(where: { $0.id == id && $0.actual == .deny && $0.status == .matches }) {
                file = .denied
            } else {
                file = .unverified
            }
        } else {
            file = .unchecked
        }
    }

    var title: String {
        masked ? String(localized: "打开敏感应用前检查") : String(localized: "打开微信前检查")
    }

    var controlText: String {
        switch control {
        case .verifying: String(localized: "正在核实两个应用，尚未发送退出请求。")
        case .unavailable: String(localized: "暂时无法获取应用状态，请手动检查。")
        case .pending: String(localized: "已请求退出，尚未确认。请先停止控制。")
        case .unresolved: String(localized: "无法确认退出，请手动停止控制。")
        case .candidate: String(localized: "控制端可能正在运行，请先停止当前操作。")
        case .watched: String(localized: "观察对象正在运行，无法判断是否在操作。")
        case .host: String(localized: "仅发现宿主，无法确认控制端是否在操作。")
        case .unseen: String(localized: "未发现控制端，后台助手可能不可见。")
        }
    }

    var targetText: String {
        switch target {
        case .damaged: String(localized: "本地规则无法读取，请先检查应用名单。")
        case .conflicting: String(localized: "发现未核实或不同版本的应用，请核对标识符。")
        case .missing: String(localized: "本地缺少对应的拒绝项，请检查应用名单。")
        case .unverified: String(localized: "请在“应用”中选择本机版本，核实标识符。")
        case .selected: String(localized: "所选应用的标识符与本地拒绝项一致。")
        case .bound: String(localized: "已绑定应用的标识符与本地拒绝项一致。")
        }
    }

    var fileText: String {
        switch file {
        case .incomplete: String(localized: "请先补全本地规则，再核对文件。")
        case .checking: String(localized: "核对中…")
        case .expired: String(localized: "上次核对已失效，请重新选择配置文件。")
        case .unchecked: String(localized: "请核对客户端使用的 config.toml。")
        case .allowed: String(localized: "所选文件允许了本地拒绝的应用，请检查配置。")
        case .different: String(localized: "上次核对没有确认全部预期规则，请查看配置。")
        case .unverified: String(localized: "文件与名单一致，仍需核实本机应用。")
        case .denied: String(localized: "上次核对时，所选文件含对应的 deny。")
        }
    }

    var instructions: [String] {
        [
            String(localized: "点 Stop 或在 1 秒内连按两次 Esc，停止当前操作。"),
            String(localized: "点波形结束语音，再确认屏幕共享已停止。"),
            masked
                ? String(localized: "在设置 → Computer Use 的 Always-allowed apps 中移除敏感应用，再检查 Locked use 是否开启。")
                : String(localized: "在 ChatGPT 设置 → Computer Use 的 Always-allowed apps 中移除微信，再检查 Locked use 是否开启。")
        ]
    }
}

struct PreflightView: View {
    @ObservedObject private var model: DesktopModel
    @ObservedObject private var guardModel: GuardModel
    @Environment(\.dismiss) private var dismiss

    init(model: DesktopModel) {
        self.model = model
        guardModel = model.weChatGuard
    }

    private var report: PreflightReport {
        PreflightReport(snapshot: model.snapshot, policy: model.policy, confirmedIDs: model.confirmedIDs,
                        state: .init(binding: guardModel.binding, attention: guardModel.attention,
                                     requested: guardModel.requested, verifying: guardModel.verifying,
                                     paused: guardModel.isPaused,
                                     overlap: guardModel.overlap, needsRebind: guardModel.needsRebind),
                        review: model.review?.report, checking: model.checkingFile,
                        expired: model.reviewExpiry != nil, damaged: model.damagedPreferences,
                        masked: model.maskNames)
    }

    private func row(_ title: LocalizedStringKey, _ detail: String, warning: Bool) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            Text(detail).foregroundStyle(warning ? Ink.warning : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    var body: some View {
        let check = report
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(check.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { model.refresh() } label: { Label("刷新状态", systemImage: "arrow.clockwise") }
                    .modifier(SecondaryAction()).controlSize(.small)
                    .disabled(guardModel.isPaused)
            }.padding(.horizontal, 22).padding(.vertical, 16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 11) {
                        row("运行状态", check.controlText, warning: check.control != .unseen)
                        row("本地规则", check.targetText, warning: check.target != .bound && check.target != .selected)
                        row("配置文件", check.fileText, warning: check.file != .denied && check.file != .checking)
                        if check.needsRebind {
                            row("自动退出", String(localized: "自动退出已停用，请重新核实绑定。"), warning: true)
                        }
                    }
                    Divider()
                    Text("请手动确认三件事").font(.headline).accessibilityAddTraits(.isHeader)
                    let steps = check.instructions
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                        ForEach(steps.indices, id: \.self) { index in
                            GridRow(alignment: .firstTextBaseline) {
                                Text(verbatim: "\(index + 1).").monospacedDigit().foregroundStyle(.secondary)
                                Text(steps[index]).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                            }.accessibilityElement(children: .combine)
                        }
                    }
                    SupportingText(text: String(localized: "本页无法确认规则已生效、共享已结束或应用已隔离。"))
                }.padding(.horizontal, 22).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button("查看配置") {
                    dismiss()
                    model.page = .export
                }.modifier(SecondaryAction())
                Spacer()
                Button("完成") { dismiss() }.modifier(ProminentAction()).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).padding(.vertical, 14)
        }
        .frame(width: 548, height: 454)
        .background { FloatingBackdrop() }
    }
}
