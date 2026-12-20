import AppKit
import Combine
import SwiftUI
import IsolationCore

struct ManagerView: View {
    static let minimumSize = NSSize(width: 656, height: 396)
    static let initialSize = NSSize(width: 764, height: 510)

    @ObservedObject var model: DesktopModel
    var version: String? = ["local.aim.Manager", "local.aim.Manager.AutoQuit"].contains(Bundle.main.bundleIdentifier ?? "")
        ? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String : nil
    @State private var showReset = false

    var body: some View {
        VStack(spacing: 0) {
            if model.damagedPreferences {
                HStack {
                    SupportingText(text: String(localized: "本地规则损坏，暂停编辑和导出。重置会覆盖原规则。"), warning: true)
                    Button("重置…") { showReset = true }
                }
                .padding(12)
                .confirmationDialog("用示例配置覆盖无法读取的本地规则？", isPresented: $showReset) {
                    Button("重置本地规则", role: .destructive) { model.resetPreferences() }
                    Button("取消", role: .cancel) {}
                }
                Divider()
            }
            Group {
                switch model.page {
                case .rules: RulesView(model: model).disabled(model.damagedPreferences)
                case .export: ExportView(model: model).disabled(model.damagedPreferences)
                case .preferences: OptionsView(model: model, version: version)
                case .journal: JournalView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let message = model.notice {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "info.circle").accessibilityHidden(true)
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if model.lastRemoval != nil, model.page == .rules {
                        Button("撤销移除") { model.undoRemoval() }
                    }
                    if model.lastRestore != nil, model.page == .preferences {
                        Button("撤销恢复") { model.undoRestore() }
                    }
                    SymbolButton(symbol: "xmark", name: String(localized: "收起提示"), size: 24) { model.notice = nil }
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
        .background(Ink.canvas)
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .sheet(isPresented: $model.showPreflight) {
            PreflightView(model: model)
        }
        .sheet(item: $model.draft) { draft in
            RuleSheet(model: model, draft: draft)
        }
        .sheet(item: $model.pendingRestore) { plan in
            RestoreSheet(model: model, plan: plan)
        }
        .alert(item: $model.removing) { rule in
            Alert(title: Text("移除这条本地规则？"), message: Text(rule.id + "\n" + String(localized: "不会改动已导出的配置。")),
                  primaryButton: .destructive(Text("移除")) { model.remove(rule.id) },
                  secondaryButton: .cancel(Text("取消")))
        }
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }
}

struct EmptySection: View {
    let symbol: String
    let title: String
    let caption: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(caption).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(16)
    }
}
