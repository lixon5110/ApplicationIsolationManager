import AppKit
import IsolationCore
import SwiftUI

struct QuickPanel: View {
    static let width: CGFloat = 344
    @ObservedObject var model: DesktopModel
    var open: (MenuLink) -> Void
    @Environment(\.aimGlass) private var glass

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if model.status.tone == .conflict || model.status.tone == .caution {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Ink.warning)
                        .accessibilityHidden(true)
                }
                Text(model.panelTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .lineLimit(2)
                Spacer(minLength: 0)
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 0) {
                        SymbolButton(symbol: model.maskNames ? "eye.slash" : "eye",
                                     name: model.maskNames ? String(localized: "显示应用名称") : String(localized: "隐藏应用名称")) {
                            model.setMaskNames(!model.maskNames)
                        }
                        .foregroundStyle(model.maskNames ? Color.accentColor : .primary)
                        options
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .glassEffect(glass.enabled ? .regular : .identity, in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            VStack(alignment: .leading, spacing: 4) {
                SupportingText(text: model.status.detail)
                if model.snapshot.conflict, let warning = model.warning {
                    SupportingText(text: warning, warning: true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .padding(.bottom, 12)
            Divider().padding(.horizontal, 8)
            activeApplications.padding(.vertical, 4)
            Divider().padding(.horizontal, 8)

            GuardStatus(guardModel: model.weChatGuard, masked: model.maskNames) {
                open(.page(.preferences))
            }
            Button { open(.preflight) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checklist").frame(width: 28).accessibilityHidden(true)
                    Text(model.maskNames ? String(localized: "打开前检查") : String(localized: "打开微信前检查"))
                    Spacer()
                    DisclosureMark()
                }.padding(.horizontal, 8).frame(minHeight: 34)
            }
            .buttonStyle(PanelRowStyle())
            Button { open(.page(.export)) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.text").frame(width: 28).accessibilityHidden(true)
                    Text("拒绝规则")
                    Spacer()
                    Text(model.reviewLabel).font(.callout)
                        .foregroundStyle(model.reviewNeedsAttention ? Ink.warning : Color.secondary)
                    DisclosureMark()
                }.padding(.horizontal, 8).frame(minHeight: 36)
            }
            .buttonStyle(PanelRowStyle())
            .padding(.vertical, 4)
            Divider().padding(.horizontal, 8)

            HStack(spacing: 4) {
                AlertMenu(model: model)
                Spacer()
                if let start = model.session.since {
                    Text(start, style: .timer).font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 72, alignment: .trailing)
                        .help("本轮同时运行的时长")
                        .accessibilityLabel("本轮同时运行时长")
                }
                SymbolButton(symbol: "clock.arrow.circlepath", name: String(localized: "查看记录")) {
                    open(.page(.journal))
                }
                SymbolButton(symbol: "gearshape", name: String(localized: "打开设置")) { open(.page(.preferences)) }
            }
            .padding(.horizontal, 8).padding(.top, 8)
        }
        .padding(12)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background { FloatingBackdrop() }
    }

    private var options: some View {
        Menu {
            Button("管理应用…") { open(.page(.rules)) }
            Button("添加拒绝项…") { open(.addTarget) }.disabled(model.damagedPreferences)
            Button("查看提醒…") { open(.reminders) }
            Button("核对配置…") { open(.page(.export)) }
            Divider()
            Button(model.showStatusText ? String(localized: "菜单栏只显示图标") : String(localized: "显示菜单栏状态")) {
                model.setStatusText(!model.showStatusText)
            }
            Button("刷新状态") { model.refresh() }
            Divider()
            Button("退出守护工具") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").fontWeight(.semibold).frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("更多操作")
        .help("更多操作")
    }

    @ViewBuilder private var activeApplications: some View {
        let rows = model.panelRows
        let list = VStack(spacing: 0) {
            ForEach(rows) { row in
                if model.maskNames {
                    LiveRow(row: row, interactive: false)
                        .help("请先显示名称，再打开具体应用")
                } else {
                    Button { open(.application(row)) } label: {
                        LiveRow(row: row, interactive: true)
                    }
                    .buttonStyle(PanelRowStyle())
                    .help(row.title + "，" + row.detail)
                    .accessibilityHint("查看应用详情")
                }
            }
        }
        if rows.count > 4 {
            ScrollView { list }.frame(height: 184)
        } else {
            list
        }
    }
}

private struct LiveRow: View {
    let row: PanelRow
    let interactive: Bool
    var body: some View {
        HStack(spacing: 8) {
            AppArtwork(id: row.bundleID, role: row.kind == .target ? .deny : .observer, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.title).lineLimit(1).truncationMode(.middle)
                    .font(.body.weight(.medium))
                if row.showDetail {
                    Text(row.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if row.running {
                Circle().fill(Ink.running).frame(width: 6, height: 6).accessibilityHidden(true)
            }
            Text(row.activity).font(.callout).fixedSize()
                .foregroundStyle(row.running ? Color.primary : .secondary)
            if interactive { DisclosureMark() }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

private struct DisclosureMark: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            .foregroundStyle(.secondary).accessibilityHidden(true)
    }
}
