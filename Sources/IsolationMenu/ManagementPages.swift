import IsolationCore
import SwiftUI

struct ExportView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Computer Use").font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    SupportingText(text: model.policy.restrictOthers
                                   ? "其他应用默认拒绝。只有允许例外可继续审批。"
                                   : "只导出拒绝项，其他应用沿用原有审批。")
                }
                Spacer()
                Toggle("严格模式", isOn: Binding(
                    get: { model.policy.restrictOthers }, set: { model.setStrict($0) }
                )).toggleStyle(.switch).fixedSize()
            }
            if let text = try? model.policy.fragment() {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("配置片段").font(.headline)
                        Spacer()
                        Button("复制全部") { model.copyPolicy() }
                            .help("复制应用标识符和规则到系统剪贴板，可能同步到其他设备")
                        Button("另存为…") { model.exportPolicy() }
                    }.padding(.horizontal, 16).frame(minHeight: 44)
                    Divider()
                    ScrollView {
                        Text(verbatim: text)
                            .font(.system(.callout, design: .monospaced))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                    .defaultScrollAnchor(.topLeading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .background(Ink.content, in: RoundedRectangle(cornerRadius: 10))
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(model.reviewLabel).font(.headline)
                            if let time = model.review?.time {
                                Text(time, format: .dateTime.month().day().hour().minute())
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        if let addition = model.review?.report.addition {
                            SupportingText(text: addition.placement == .endOfFile
                                           ? "请备份配置。把缺失项另起一行粘贴到文件末尾，保存后再核对。"
                                           : "请备份配置。把缺失项放在 [computer_use.macos.bundle_ids] 标题下一行，保存后再核对。",
                                           warning: true)
                            Button("复制缺失项") { model.copyAddition() }
                                .buttonStyle(.link).help("只复制所需的拒绝规则到系统剪贴板")
                        } else {
                            SupportingText(text: model.review?.result.message ??
                                           "选择正在使用的 config.toml，检查还缺哪些规则。助手不会改写文件。",
                                           warning: model.reviewNeedsAttention)
                        }
                    }
                    Spacer(minLength: 0)
                    if model.checkingFile { ProgressView().controlSize(.small) }
                    Button("核对配置文件…") { model.chooseConfiguration() }
                        .modifier(ProminentAction()).controlSize(.large)
                        .disabled(model.checkingFile)
                }
            } else {
                VStack(spacing: 4) {
                    EmptySection(symbol: "doc.badge.plus", title: "规则还不完整",
                                 caption: model.policy.identifiers(.deny).isEmpty
                                 ? "请先添加一个拒绝访问的应用。" : "严格模式需要至少一个允许例外。")
                    Button("管理应用") { model.navigate(.page(.rules)) }.modifier(ProminentAction())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            SupportingText(text: "文件内容一致也无法证明客户端已加载规则，或 Skydive 已停止读屏和控制。")
        }
        .padding(24)
    }
}

extension ConfigurationCheck {
    var message: String {
        switch self {
        case .matches: "核对时，所选文件包含预期规则。修改文件后请重新核对。"
        case .missingRule: "缺少精确匹配的规则。请核对应用标识符和大小写。"
        case .differentRule: "配置中的访问决定与本地规则不同，请核对 deny 和 allow。"
        case .differentDefault: "默认访问范围与所选模式不同，可能影响其他应用。"
        case .extraAllowedApp: "文件里还有其他允许项，请检查严格模式例外。"
        case .invalidFile: "无法解析 TOML。请检查重复的表、标识符、引号和规则值。"
        case .incompletePolicy: "请先补全本地规则，再核对文件。"
        case .wrongFile: "请选择名为 config.toml 的普通文件。不能用导出片段或符号链接核对。"
        case .tooLarge: "文件大于 1 MiB，已停止核对。"
        case .unreadable: "无法读取所选文件，请确认文件仍存在并有读取权限。"
        }
    }
}
