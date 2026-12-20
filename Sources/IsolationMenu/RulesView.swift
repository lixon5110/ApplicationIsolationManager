import IsolationCore
import SwiftUI

struct RulesView: View {
    @ObservedObject var model: DesktopModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("搜索应用或标识符", text: $model.query)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("搜索应用或标识符")
                        .focused($searchFocused)
                        .onExitCommand { model.query = ""; searchFocused = false }
                    Menu {
                        Picker("选择类别", selection: $model.roleFilter) {
                            Text("全部应用").tag(nil as Role?)
                            ForEach(Role.allCases, id: \.self) { role in
                                Text(role.label).tag(Optional(role))
                            }
                        }.pickerStyle(.inline)
                    } label: {
                        Image(systemName: model.roleFilter == nil
                              ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                            .font(.system(size: 16))
                    }
                    .fixedSize()
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .accessibilityLabel("筛选应用")
                    .help(model.roleFilter?.label ?? String(localized: "筛选应用"))
                }
                .padding(12)
                if model.filteredRules.isEmpty {
                    Spacer()
                    Text(model.policy.rules.isEmpty ? String(localized: "尚未添加应用") : String(localized: "没有匹配的应用"))
                        .foregroundStyle(.secondary)
                    if !model.policy.rules.isEmpty {
                        Button("清除筛选") { model.select(model.policy.rules.first?.id) }
                            .buttonStyle(.link).padding(.top, 8)
                    }
                    Spacer()
                } else {
                    appList
                }
                Divider()
                HStack(spacing: 4) {
                    SymbolButton(symbol: "plus", name: String(localized: "添加应用")) { model.beginAdding() }
                        .keyboardShortcut("n", modifiers: .command)
                    SymbolButton(symbol: "minus", name: String(localized: "移除所选规则")) { model.removing = selected }
                        .disabled(selected == nil)
                    Spacer()
                    Text(String(localized: "\(model.filteredRules.count) 个应用")).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
            }
            .frame(minWidth: 196, idealWidth: 224, maxWidth: 240)
            .onChange(of: model.findRevision) { _, _ in searchFocused = true }
            .onChange(of: model.filteredRules, initial: true) { _, items in
                if !items.contains(where: { $0.id == model.selectedID }) {
                    model.selectedID = items.first?.id
                }
            }

            Group {
                if let selected {
                    RuleInspector(model: model, rule: selected).id(selected.id)
                } else {
                    VStack(spacing: 4) {
                        EmptySection(symbol: "macwindow.badge.plus", title: String(localized: "选择一个应用"),
                                     caption: String(localized: "从左侧选择应用，或从本机添加新的访问规则。"))
                        Button("添加应用…") { model.beginAdding() }.modifier(ProminentAction())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
            .background(Ink.content)
        }
    }

    private var selected: Rule? {
        model.filteredRules.first { $0.id == model.selectedID }
    }

    private var appList: some View {
        ScrollViewReader { proxy in
            List(selection: $model.selectedID) {
                ForEach(Role.allCases, id: \.self) { role in
                    let items = model.filteredRules.filter { $0.role == role }
                    if !items.isEmpty {
                        Section(role.label) {
                            ForEach(items) { item in
                                HStack(spacing: 8) {
                                    AppArtwork(id: item.id, role: item.role, size: 24)
                                    Text(verbatim: model.matchName(for: item) ?? item.id)
                                        .lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 0)
                                    if model.choices.contains(item.id) {
                                        Image(systemName: "circle.fill").font(.system(size: 6))
                                            .accessibilityLabel("运行中")
                                    }
                                }
                                .frame(minHeight: 32)
                                .tag(item.id)
                                .help(item.id)
                                .contextMenu {
                                    Button("编辑规则…") { model.draft = RuleDraft(original: item) }
                                    Button("移除…", role: .destructive) { model.removing = item }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .onChange(of: model.selectedID, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
            }
            .onDeleteCommand { model.removing = selected }
        }
    }
}

private struct RuleInspector: View {
    @ObservedObject var model: DesktopModel
    let rule: Rule

    private var activity: String {
        guard model.snapshot.state != .unavailable else { return String(localized: "状态未知") }
        guard model.choices.contains(rule.id) else { return String(localized: "未发现运行实例") }
        return model.snapshot.matches.contains(where: { $0.bundleID == rule.id && $0.isActive })
            ? String(localized: "在前台") : String(localized: "运行中")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    AppArtwork(id: rule.id, role: rule.role, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: model.matchName(for: rule) ?? rule.id)
                            .font(.title2.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                            .accessibilityAddTraits(.isHeader)
                        if model.matchName(for: rule) != nil {
                            Text(verbatim: rule.id).font(.callout).foregroundStyle(.secondary)
                                .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("编辑…") { model.draft = RuleDraft(original: rule) }
                        .modifier(SecondaryAction())
                        .keyboardShortcut("e", modifiers: .command)
                }
                Divider()
                HStack {
                    Text("运行状态")
                    Spacer()
                    if model.choices.contains(rule.id) {
                        Circle().fill(Ink.running).frame(width: 6, height: 6).accessibilityHidden(true)
                    }
                    Text(activity).foregroundStyle(.secondary)
                }
                HStack {
                    Text("本地规则")
                    Spacer()
                    Label(rule.role.label, systemImage: rule.role.symbol)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Text("应用标识符")
                    Spacer()
                    if model.confirmedIDs.contains(rule.id) {
                        Text("与所选应用一致").foregroundStyle(.secondary)
                    } else if rule.id == Policy.exampleID {
                        Text("待核对").foregroundStyle(Ink.warning)
                    }
                    Button(model.confirmedIDs.contains(rule.id) ? String(localized: "重新核对…") :
                           (rule.id == Policy.exampleID ? String(localized: "选择本机微信…") : String(localized: "选择应用…"))) {
                        model.compareInstalledApp(with: rule)
                    }.modifier(SecondaryAction())
                }
                Divider()
                if rule.role == .observer {
                    SupportingText(text: String(localized: "只用于识别同时运行的控制端。观察对象不会写入配置文件。"))
                } else {
                    Button {
                        model.navigate(.page(.export))
                    } label: {
                        HStack {
                            Text("Computer Use 配置")
                            Spacer()
                            Text(model.fileLabel(for: rule))
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.link)
                    SupportingText(text: String(localized: "本地规则需要合并到配置文件。Skydive 能否读取画面或操作此应用，仍需单独验证。"))
                }
                if let warning = model.warning { SupportingText(text: warning, warning: true) }
            }
            .padding(28)
        }
    }
}
