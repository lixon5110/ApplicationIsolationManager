import SwiftUI
import ServiceManagement

struct OptionsView: View {
    @ObservedObject var model: DesktopModel
    let version: String?
    @Environment(\.aimGlass) private var glass

    private var loginText: String {
        switch model.login {
        case .enabled: String(localized: "下次登录时启动。")
        case .notRegistered: String(localized: "登录后自动在菜单栏运行。")
        case .requiresApproval: String(localized: "等待系统批准，请检查登录项。")
        case .notFound: String(localized: "系统未找到服务，请先安装完整应用包。")
        @unknown default: String(localized: "无法确认登录项状态。")
        }
    }

    var body: some View {
        Form {
            GuardPreferences(model: model, guardModel: model.weChatGuard)
            Section("菜单栏") {
                Toggle("显示简短状态", isOn: Binding(
                    get: { model.showStatusText }, set: { model.setStatusText($0) }
                ))
                Toggle(isOn: Binding(get: { model.maskNames }, set: { model.setMaskNames($0) })) {
                    Text("隐藏面板中的应用名称和图标")
                    Text("管理窗口、规则文件及复制的内容仍显示标识符。")
                }
                Toggle(isOn: Binding(get: { glass.enabled }, set: { model.setGlass($0) })) {
                    Text("液态玻璃")
                    Text(glass.systemRequiresSolid
                         ? String(localized: "系统已开启降低透明度或增强对比度，当前使用实色。")
                         : String(localized: "用于面板按钮和主要操作。窗口工具栏跟随 macOS 设置。"))
                }.disabled(glass.systemRequiresSolid)
            }
            Section("提醒与启动") {
                Toggle(isOn: Binding(get: { model.policy.audibleAlert }, set: { model.setSound($0) })) {
                    Text("共存时播放提示音")
                    Text("首次共存、新增目标或控制端、切换到目标时提醒。")
                }.disabled(model.damagedPreferences)
                if model.policy.audibleAlert {
                    LabeledContent("定时静音") { AlertMenu(model: model) }
                }
                Toggle(isOn: Binding(
                    get: { model.login == .enabled || model.login == .requiresApproval },
                    set: { model.setLogin($0) }
                )) {
                    Text("登录时自动启动")
                    Text(loginText)
                }
                Button("打开登录项设置…") { SMAppService.openSystemSettingsLoginItems() }
            }
            Section("规则备份") {
                LabeledContent {
                    HStack {
                        Button("备份…") { model.saveBackup() }
                            .disabled((try? model.policy.fragment()) == nil)
                        Button("恢复…") { model.chooseBackup() }
                            .disabled(model.readingBackup)
                    }
                } label: {
                    Text("应用名单与严格模式")
                    Text("仅备份本地规则。恢复前可预览差异。")
                }
                if model.lastRestore != nil {
                    Button("撤销上次恢复") { model.undoRestore() }
                }
            }.disabled(model.damagedPreferences)
            Section("隐私与安全性") {
                LabeledContent {
                    Button("系统设置…") { model.openSystemSettings() }
                } label: {
                    Text("核对辅助功能与录屏权限")
                    Text("需要保密时，先停止控制和屏幕共享。撤销授权会同时影响其他应用。")
                }
                LabeledContent("Skydive 微信守护", value: version ?? String(localized: "开发版本"))
            }
        }
        .toggleStyle(.switch)
        .formStyle(.grouped)
    }
}
