import SwiftUI
import IsolationCore
import AppKit

struct QuickPanel: View {
    static let width: CGFloat = 384
    @ObservedObject var model: DesktopModel
    var open: (ManagerPage) -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                BrandMark().frame(width: 29, height: 29).padding(.trailing, 4)
                Text("应用隔离助手").font(.headline)
                Spacer()
                SmallAction(symbol: model.maskNames ? "eye.slash.fill" : "eye",
                            name: model.maskNames ? "显示面板应用名称" : "遮挡面板应用名称",
                            selected: model.maskNames) { model.setMaskNames(!model.maskNames) }
                SmallAction(symbol: "arrow.clockwise", name: "刷新状态") { model.refresh() }
                SmallAction(symbol: "gearshape", name: "偏好设置") { open(.preferences) }
            }
            StatusBanner(status: model.status, session: model.session)
            if model.snapshot.conflict, let message = model.warning {
                PrivacyNote(message: message, tint: Ink.amber, symbol: "exclamationmark.circle")
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("应用状态").font(.headline)
                    Spacer()
                    Button { open(.rules) } label: {
                        HStack(spacing: 5) {
                            Text("管理名单")
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .font(.callout)
                        .padding(.horizontal, 6)
                        .frame(height: 24)
                    }
                    .buttonStyle(UtilityStyle())
                }
                LiveList(rows: model.panelRows)
            }
            RecentActivity(model: model) { open(.journal) }
            Separator()
            HStack(spacing: 9) {
                AlertMenu(model: model)
                Spacer()
                Button { open(.export) } label: {
                    Label("策略导出", systemImage: "square.and.arrow.up")
                        .padding(.horizontal, 6)
                        .frame(height: 30)
                }
                .buttonStyle(UtilityStyle())
                SmallAction(symbol: "power", name: "退出应用隔离助手") { NSApp.terminate(nil) }
            }
        }
        .foregroundStyle(Ink.title)
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 11)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Ink.canvas)
    }
}

private struct StatusBanner: View {
    let status: MenuStatus
    let session: Session

    private var end: Color {
        switch status.tone {
        case .conflict: Color(red: 0.57, green: 0.19, blue: 0.13)
        case .caution: Color(red: 0.45, green: 0.27, blue: 0.12)
        case .watching: Color(red: 0.11, green: 0.32, blue: 0.55)
        case .quiet: Color(red: 0.02, green: 0.36, blue: 0.40)
        }
    }

    private var accent: Color {
        switch status.tone {
        case .conflict, .caution: Color(red: 1.0, green: 0.83, blue: 0.62)
        case .watching: Color(red: 0.65, green: 0.84, blue: 1.0)
        case .quiet: Color(red: 0.53, green: 0.98, blue: 0.87)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: status.symbol).accessibilityHidden(true)
                Text("仅监测 · 不拦截")
                if let began = session.since {
                    Text("·").accessibilityHidden(true)
                    Text(began, style: .timer).monospacedDigit().frame(maxWidth: 89, alignment: .leading)
                        .accessibilityLabel("本轮共存时长")
                }
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(accent)
            Text(status.headline).font(.title2.bold())
            Text(status.detail).font(.callout).foregroundStyle(.white.opacity(0.94))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [Ink.night, end], startPoint: .leading, endPoint: .trailing)
                OrbitArtwork(accent: accent)
                    .frame(width: 134, height: 112)
                    .offset(x: 20, y: -22)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct OrbitArtwork: View {
    let accent: Color
    var body: some View {
        ZStack {
            ForEach([54, 88, 122, 156], id: \.self) { size in
                Circle()
                    .stroke(accent.opacity(0.24), lineWidth: 0.9)
                    .frame(width: CGFloat(size), height: CGFloat(size))
            }
            Circle().fill(accent.opacity(0.18)).frame(width: 28, height: 28)
            Circle().fill(accent).frame(width: 10, height: 10)
            Circle().fill(accent.opacity(0.85)).frame(width: 7, height: 7).offset(x: -37, y: -24)
            Circle().fill(accent.opacity(0.65)).frame(width: 6, height: 6).offset(x: 25, y: 37)
            Circle().fill(accent.opacity(0.5)).frame(width: 5, height: 5).offset(x: -57, y: 21)
        }
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
    }
}

private struct LiveList: View {
    let rows: [PanelRow]
    private var list: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id > 0 { Separator().padding(.leading, 52) }
                LiveRow(row: row)
            }
        }
    }

    var body: some View {
        Group {
            if rows.count > 3 {
                ScrollView { list }.frame(height: 170)
            } else { list }
        }
        .surface()
    }
}

private struct LiveRow: View {
    let row: PanelRow

    private var icon: String {
        switch row.kind {
        case .target: "macwindow"
        case .controller: "cursorarrow.rays"
        case .host: "square.stack.3d.up"
        }
    }

    private var tint: Color {
        switch row.kind {
        case .target: Ink.teal
        case .controller: Ink.blue
        case .host: Ink.amber
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 31, height: 31)
                .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.title).font(.body.weight(.medium))
                    .lineLimit(1).truncationMode(.middle).help(row.title)
                Text(row.detail).font(.caption).foregroundStyle(Ink.subtle)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Circle().fill(row.running ? tint : Ink.subtle.opacity(0.55))
                    .frame(width: 6, height: 6).accessibilityHidden(true)
                Text(row.activity).font(.callout.weight(row.foreground ? .semibold : .regular))
            }
            .foregroundStyle(row.running ? tint : Ink.subtle)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 51)
        .accessibilityElement(children: .combine)
    }
}

private struct RecentActivity: View {
    @ObservedObject var model: DesktopModel
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Text("最近动态").font(.headline).foregroundStyle(Ink.title)
                    Spacer()
                    Text("本次共存 \(model.session.count) 次")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .foregroundStyle(Ink.subtle)
                if model.journal.entries.isEmpty {
                    Text("本次运行暂无事件").foregroundStyle(Ink.subtle)
                } else {
                    ForEach(model.journal.entries.prefix(2)) { entry in
                        HStack(spacing: 8) {
                            Text(entry.time, format: .dateTime.hour().minute().second())
                                .monospacedDigit().foregroundStyle(Ink.subtle)
                            Text(entry.event.summary).lineLimit(1)
                                .foregroundStyle(entry.event.category == .warning ? Ink.amber : Ink.title)
                        }
                    }
                }
            }
            .font(.callout)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(UtilityStyle(tint: Ink.subtle))
        .accessibilityHint("打开事件日志")
    }
}

struct AlertMenu: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        Menu {
            if model.policy.audibleAlert {
                if model.session.mutedUntil != nil {
                    Button("恢复提示音") { model.mute(minutes: 0) }
                }
                ForEach([15, 30, 60], id: \.self) { minutes in
                    Button("静音 \(minutes) 分钟") { model.mute(minutes: minutes) }
                }
                Divider()
                Button("关闭提示音") { model.setSound(false) }
            } else {
                Button("开启提示音") { model.setSound(true) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.policy.audibleAlert && model.session.mutedUntil == nil
                      ? "bell" : "bell.slash")
                if let deadline = model.session.mutedUntil {
                    Text("静音至 \(deadline, style: .time)")
                } else {
                    Text(model.policy.audibleAlert ? "提示音已开" : "提示音已关")
                }
            }
            .font(.callout.weight(.medium))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(model.damagedPreferences)
        .help("设置共存提示音与定时静音")
    }
}
