import SwiftUI
import AppKit
import IsolationCore

@main
struct IsolationMenu: App {
    @StateObject private var model = DesktopModel()

    var body: some Scene {
        MenuBarExtra {
            QuickPanel(model: model)
        } label: {
            Label(model.snapshot.state.title, systemImage: model.menuSymbol)
        }
        .menuBarExtraStyle(.window)

        Window("应用隔离助手", id: "manager") {
            ManagerView(model: model)
        }
        .defaultSize(width: 660, height: 554)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

extension Snapshot.State {
    var title: String {
        switch self {
        case .unavailable: "无法获取应用状态"
        case .noMatch: "未发现匹配应用"
        case .agentOnly: "发现控制端或宿主"
        case .targetOnly: "目标应用正在运行"
        case .coexistence: "目标与控制端可能同时运行"
        case .targetInFront: "目标在前台，注意屏幕与输入"
        }
    }
}

extension DesktopModel {
    var menuSymbol: String {
        if snapshot.conflict { return "exclamationmark.triangle.fill" }
        if damagedPreferences || snapshot.unverifiedTargetCount > 0 ||
            policy.identifiers(.deny).isEmpty || snapshot.state == .unavailable {
            return "questionmark.diamond"
        }
        return "macwindow.on.rectangle"
    }
}

struct QuickPanel: View {
    @ObservedObject var model: DesktopModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let current = model.snapshot
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("应用隔离助手").font(.headline)
                Spacer()
                Button { model.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("重新检查正在运行的应用")
            }
            Divider()
            Label(current.state.title, systemImage: model.menuSymbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(current.conflict ? Color.orange : Color.primary)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("目标或疑似目标")
                    Spacer()
                    Text("\(current.targetCount)").monospacedDigit()
                }
                GridRow {
                    Text("控制端候选")
                    Spacer()
                    Text("\(current.agentCount)").monospacedDigit()
                }
                GridRow {
                    Text("可能的宿主")
                    Spacer()
                    Text("\(current.hostOnlyCount)").monospacedDigit()
                }
            }
            .foregroundStyle(.secondary)

            if model.damagedPreferences {
                Label("本地配置损坏，暂用示例监测。请在规则页处理。", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
            } else if model.policy.identifiers(.deny).isEmpty {
                Text("没有明确拒绝的应用。").foregroundStyle(.orange)
            }
            if current.unverifiedTargetCount > 0 {
                Text("有目标未匹配精确标识符，请核对微信版本和规则。")
                    .foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("仅监测，无法强制隔离").bold()
                Text(current.conflict
                     ? "处理敏感内容前，先停止 Skydive 并确认已停止共享。当前版本可试一秒内按两次 Esc 停止动作。"
                     : "进程状态无法确认录屏、辅助功能或输入权限。后台助手可能未显示。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Button("规则与日志…") {
                    NSApp.activate()
                    openWindow(id: "manager")
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Button("退出助手") { NSApp.terminate(nil) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 352)
        .onAppear { model.refresh() }
    }
}
