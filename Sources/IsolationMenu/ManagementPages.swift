import SwiftUI
import ServiceManagement
import IsolationCore

struct ExportView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(title: "策略导出", caption: "为支持按应用限制的 Computer Use 版本生成 TOML 片段。")
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.policy.restrictOthers ? "严格模式" : "普通模式").font(.headline)
                    Text(model.policy.restrictOthers
                         ? "默认拒绝其他应用。允许例外仍需通过常规审批。"
                         : "只导出拒绝目标，保留其他应用原有的审批流程。")
                        .font(.callout).foregroundStyle(Ink.subtle).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("严格模式", isOn: Binding(
                    get: { model.policy.restrictOthers }, set: { model.setStrict($0) }
                ))
                .labelsHidden().toggleStyle(.switch)
                .accessibilityLabel("严格模式，拒绝未列入允许名单的应用")
            }
            .padding(15).surface()

            if let text = try? model.policy.fragment() {
                VStack(spacing: 0) {
                    HStack(spacing: 7) {
                        Image(systemName: "doc.text").accessibilityHidden(true)
                        Text("aim-computer-use.toml").font(.system(.callout, design: .monospaced))
                        Spacer()
                        Text("预览 · 未自动应用").font(.callout)
                    }
                    .foregroundStyle(Ink.subtle).padding(.horizontal, 14).frame(height: 36)
                    Separator()
                    ScrollView([.horizontal, .vertical]) {
                        Text(verbatim: text)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(Ink.title).lineSpacing(5)
                            .textSelection(.enabled)
                            .padding(15)
                    }
                    .defaultScrollAnchor(.topLeading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .surface()
                HStack(spacing: 12) {
                    Button { model.exportPolicy() } label: {
                        Label("导出新文件…", systemImage: "square.and.arrow.up")
                    }
                    .modifier(ProminentAction())
                    Button { model.copyPolicy() } label: {
                        Label("复制片段", systemImage: "doc.on.doc")
                    }
                    .modifier(SecondaryAction()).controlSize(.large)
                    .help("把规则写入系统剪贴板，可能同步到其他设备")
                }
            } else {
                VStack(spacing: 0) {
                    EmptySection(symbol: "doc.badge.plus", title: "名单尚未完整",
                                 caption: model.policy.identifiers(.deny).isEmpty
                                 ? "请先添加至少一个拒绝目标。" : "严格模式还需要至少一个允许例外。")
                    Button("前往应用名单") { model.page = .rules }
                        .modifier(ProminentAction()).padding(.bottom, 20)
                }.surface()
            }
            PrivacyNote(message: "请备份并手动合并到 config.toml。尚未确认 Skydive 的实时画面遵循此规则。",
                        tint: Ink.amber, symbol: "exclamationmark.triangle")
        }
    }
}

struct JournalView: View {
    @ObservedObject var model: DesktopModel
    @State private var category: IsolationCore.Event.Category?
    @State private var confirming = false

    var body: some View {
        let entries = model.journal.filtered(by: category)
        VStack(alignment: .leading, spacing: 14) {
            PageTitle(title: "事件日志", caption: "仅保留本次运行的最近 100 条记录。退出时自动清空。")
            HStack(spacing: 12) {
                Picker("事件类型", selection: $category) {
                    Text("全部").tag(nil as IsolationCore.Event.Category?)
                    ForEach(IsolationCore.Event.Category.allCases, id: \.self) { item in
                        Text(item.title).tag(Optional(item))
                    }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                Button { model.exportJournal(category) } label: {
                    Label("导出所选", systemImage: "square.and.arrow.up")
                }
                .modifier(SecondaryAction())
                .help("导出当前筛选结果，不含应用名称和标识符")
                .disabled(entries.isEmpty)
                Button("清空全部") { confirming = true }.disabled(model.journal.entries.isEmpty)
                    .confirmationDialog("清空所有类别的日志？本次共存计数将保留。", isPresented: $confirming) {
                        Button("清空所有日志", role: .destructive) { model.clearJournal() }
                        Button("取消", role: .cancel) {}
                    }
            }
            Group {
                if entries.isEmpty {
                    EmptySection(symbol: "clock", title: "暂无对应事件", caption: "符合条件的记录会在这里出现。")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(entries) { entry in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Label(entry.event.category.title, systemImage: entry.event.category.symbol)
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(entry.event.category.ink)
                                        .frame(width: 65, alignment: .leading)
                                    Text(entry.event.summary).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text(entry.time, format: .dateTime.hour().minute().second())
                                        .font(.callout.monospacedDigit()).foregroundStyle(Ink.subtle).fixedSize()
                                }
                                .padding(.horizontal, 15).padding(.vertical, 13)
                                .accessibilityElement(children: .combine)
                                Separator().padding(.leading, 15)
                            }
                        }
                    }
                }
            }
            .surface()
            PrivacyNote(message: "共 \(entries.count) 条 · 不记录应用名称、窗口标题、聊天内容和按键。")
        }
    }
}

struct OptionsView: View {
    @Environment(\.aimGlass) private var glass
    @ObservedObject var model: DesktopModel

    private var loginText: String {
        switch model.login {
        case .enabled: "已登记，下次登录时启动。"
        case .notRegistered: "在当前用户登录后运行。"
        case .requiresApproval: "等待系统批准，请检查登录项设置。"
        case .notFound: "系统未找到服务，请先安装完整的应用包。"
        @unknown default: "无法确认登录项状态。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            PageTitle(title: "偏好设置", caption: "助手常驻菜单栏，关闭窗口后继续监测。")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        option("menubar.rectangle", "显示菜单栏短状态", "关闭后只显示图标，点击仍可查看详情。",
                               value: model.showStatusText, change: { model.setStatusText($0) })
                        Separator().padding(.leading, 48)
                        option("eye.slash", "遮挡面板名称", "用角色替代应用名称。管理窗口和导出内容仍显示真实标识符。",
                               value: model.maskNames, change: { model.setMaskNames($0) })
                        Separator().padding(.leading, 48)
                        option("drop.halffull", "液态玻璃", glass.systemRequiresSolid
                               ? "系统已开启降低透明度或增强对比度，当前使用实色。"
                               : "在面板工具栏、导航和主要按钮上使用系统玻璃材质。",
                               value: glass.enabled, change: { model.setGlass($0) })
                            .disabled(glass.systemRequiresSolid)
                    }.surface()
                    VStack(spacing: 0) {
                        option("bell", "共存提示音", "检测到共存、风险升级或目标切到前台时提醒。",
                               value: model.policy.audibleAlert, change: { model.setSound($0) })
                            .disabled(model.damagedPreferences)
                        if model.policy.audibleAlert {
                            HStack {
                                Text("定时静音只暂停声音，监测仍会继续。").font(.callout).foregroundStyle(Ink.subtle)
                                Spacer()
                                AlertMenu(model: model)
                            }
                            .padding(.leading, 48).padding(.trailing, 16).padding(.bottom, 12)
                        }
                        Separator().padding(.leading, 48)
                        option("power", "登录时自动启动", loginText,
                               value: model.login == .enabled || model.login == .requiresApproval,
                               change: { model.setLogin($0) })
                        HStack {
                            Button("打开登录项设置…") { SMAppService.openSystemSettingsLoginItems() }
                                .modifier(SecondaryAction())
                            Spacer()
                        }
                        .padding(.leading, 48).padding(.bottom, 13)
                    }.surface()
                    VStack(alignment: .leading, spacing: 10) {
                        PrivacyNote(message: "需要保密时，请先结束 Skydive 会话和共享。可在“隐私与安全性”中核对录屏和辅助功能授权。")
                        Button("打开系统设置…") { model.openSystemSettings() }
                            .modifier(SecondaryAction())
                    }
                    .padding(14).surface()
                }
            }
        }
    }

    private func option(_ icon: String, _ title: String, _ detail: String, value: Bool,
                        change: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Ink.teal).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.callout).foregroundStyle(Ink.subtle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(title, isOn: Binding(get: { value }, set: { change($0) }))
                .toggleStyle(.switch).labelsHidden().accessibilityLabel(title).accessibilityHint(detail)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
    }
}
