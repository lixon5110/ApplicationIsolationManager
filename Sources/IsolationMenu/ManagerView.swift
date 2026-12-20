import SwiftUI
import Combine
import AppKit
import IsolationCore

struct ManagerView: View {
    static let minimumSize = NSSize(width: 756, height: 540)
    static let initialSize = NSSize(width: 840, height: 582)

    @ObservedObject var model: DesktopModel
    var version: String? = Bundle.main.bundleIdentifier == "local.aim.Manager"
        ? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String : nil
    @State private var showReset = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Ink.line).frame(width: 1)
            VStack(spacing: 0) {
                if model.damagedPreferences {
                    HStack {
                        PrivacyNote(message: "本地规则损坏，已暂停编辑与导出。重置会覆盖原规则。",
                                    tint: Ink.amber, symbol: "exclamationmark.triangle")
                        Button("重置…") { showReset = true }
                    }
                    .padding(.horizontal, 22).padding(.top, 14)
                    .confirmationDialog("用示例配置覆盖无法读取的本地规则？", isPresented: $showReset) {
                        Button("重置本地规则", role: .destructive) { model.resetPreferences() }
                        Button("取消", role: .cancel) {}
                    }
                }
                Group {
                    switch model.page {
                    case .rules: RulesView(model: model).disabled(model.damagedPreferences)
                    case .export: ExportView(model: model).disabled(model.damagedPreferences)
                    case .preferences: OptionsView(model: model)
                    case .journal: JournalView(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 24)
                .padding(.top, 23)
                .padding(.bottom, 16)
                Separator()
                HStack(spacing: 9) {
                    Image(systemName: model.notice == nil ? "lock" : "info.circle").accessibilityHidden(true)
                    Text(model.notice ?? "仅在本机监测，不拦截屏幕读取或输入。")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if model.notice != nil {
                        SmallAction(symbol: "xmark", name: "收起提示") { model.notice = nil }
                    }
                    SmallAction(symbol: "arrow.clockwise", name: "刷新应用状态") {
                        model.notice = nil
                        model.refresh()
                    }
                }
                .foregroundStyle(Ink.subtle)
                .padding(.horizontal, 22)
                .padding(.vertical, 7)
            }
            .background(Ink.canvas)
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .foregroundStyle(Ink.title)
        .modifier(AIMAppearance(preferred: model.preferGlass))
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                BrandMark().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("应用隔离助手").font(.headline)
                    Text(version.map { "v" + $0 } ?? "本机监测")
                        .font(.caption).foregroundStyle(Ink.subtle)
                }
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 23)

            SidebarNavigation(model: model)
            Spacer()
            Separator()
            VStack(alignment: .leading, spacing: 7) {
                Label(model.status.short, systemImage: model.status.symbol)
                    .font(.headline)
                    .foregroundStyle(model.snapshot.conflict || model.warning != nil ? Ink.amber : Ink.teal)
                Text("本次共存 \(model.session.count) 次")
                    .font(.callout).foregroundStyle(Ink.subtle)
            }
            .padding(.horizontal, 10)
            .padding(.top, 12)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 23)
        .frame(width: 182)
        .background { SidebarBackdrop() }
    }
}

private struct SidebarNavigation: View {
    @ObservedObject var model: DesktopModel
    @Environment(\.aimGlass) private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body: some View {
        GlassEffectContainer(spacing: 5) {
            VStack(spacing: 6) {
                ForEach(ManagerPage.allCases) { page in
                    let active = page == model.page
                    Button {
                        guard !active else { return }
                        model.page = page
                        model.notice = nil
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: page.symbol)
                                .frame(width: 20).accessibilityHidden(true)
                            Text(page.title)
                            Spacer()
                            if page == .rules {
                                Text("\(model.policy.rules.count)").font(.callout.monospacedDigit())
                            }
                        }
                        .font(.body.weight(active ? .semibold : .medium))
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .contentShape(Capsule())
                        .background {
                            if active && glass.enabled {
                                Capsule()
                                    .fill(Ink.teal.opacity(0.055))
                                    .glassEffect(.regular.tint(Ink.teal.opacity(0.12)).interactive(), in: Capsule())
                                    .glassEffectID("page", in: selection)
                            }
                        }
                    }
                    .buttonStyle(UtilityStyle(tint: active ? Ink.teal : Ink.title,
                                              selected: active && !glass.enabled))
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
        .animation(reduceMotion || !glass.enabled ? nil : .snappy(duration: 0.25), value: model.page)
    }
}

struct PageTitle: View {
    let title: String
    let caption: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(caption).font(.callout).foregroundStyle(Ink.subtle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SearchBox: View {
    let label: String
    @Binding var query: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ink.subtle).accessibilityHidden(true)
            TextField(label, text: $query)
                .textFieldStyle(.plain).autocorrectionDisabled()
                .accessibilityLabel(label)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Ink.subtle)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 11).frame(height: 34).surface(radius: 9)
    }
}

struct EmptySection: View {
    let symbol: String
    let title: String
    let caption: String
    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.title).foregroundStyle(Ink.teal).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(caption).font(.callout).foregroundStyle(Ink.subtle)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
