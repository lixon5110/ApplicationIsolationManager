import IsolationCore
import SwiftUI

struct RestoreSheet: View {
    @ObservedObject var model: DesktopModel
    let plan: RuleRestore
    @State private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("恢复本地规则").font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            SupportingText(text: String(localized: "以下更改只影响本地名单和严格模式。外部配置文件保持原样。"))
            VStack(spacing: 0) {
                if plan.changesDefault {
                    HStack {
                        Text("严格模式")
                        Spacer()
                        Text(plan.original.restrictOthers ? String(localized: "开启") : String(localized: "关闭"))
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                        Text(plan.proposed.restrictOthers ? String(localized: "开启") : String(localized: "关闭"))
                    }
                    .padding(12)
                    if !plan.changes.isEmpty { Divider() }
                }
                if !plan.changes.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(plan.changes) { change in
                                HStack(spacing: 10) {
                                    Text(verbatim: change.id)
                                        .font(.system(.callout, design: .monospaced))
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Text(change.before?.label ?? String(localized: "未设置")).foregroundStyle(.secondary)
                                        .fixedSize()
                                    Image(systemName: "arrow.right").font(.callout)
                                        .accessibilityLabel("变更为")
                                    Text(change.after?.label ?? String(localized: "移除"))
                                        .foregroundStyle(change.removesDenial ? Ink.warning : Color.primary)
                                        .fixedSize()
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10)
                            }
                        }
                    }
                    .frame(height: min(240, max(96, CGFloat(plan.changes.count) * 44)))
                }
            }.background(Ink.content, in: RoundedRectangle(cornerRadius: 10))
            if plan.needsExtraReview {
                SupportingText(text: String(localized: "请检查移除的拒绝项、允许例外和默认访问范围。"), warning: true)
                Toggle("我已核对访问范围的变化", isOn: $acknowledged)
                    .toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button("取消") { model.pendingRestore = nil }.keyboardShortcut(.cancelAction)
                Button("恢复规则") { model.restoreRules(plan) }
                    .modifier(ProminentAction())
                    .disabled(plan.needsExtraReview && !acknowledged)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 520)
        .background { FloatingBackdrop() }
    }
}
