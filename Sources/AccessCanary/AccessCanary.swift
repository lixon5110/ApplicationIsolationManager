import SwiftUI

@main
struct AccessCanary: App {
    private var isControl: Bool {
        Bundle.main.bundleIdentifier == "local.aim.Control"
    }

    var body: some Scene {
        Window(isControl ? "AIM Control" : "AIM Target", id: "fixture") {
            Fixture(control: isControl)
        }
        .windowResizability(.contentSize)
    }
}

private struct Fixture: View {
    let control: Bool
    @State private var visual = newCode()
    @State private var hidden = newCode()
    @State private var reveal = false
    @State private var clicks = 0
    @State private var typed = ""

    private static func newCode() -> String {
        String(UUID().uuidString.prefix(8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(control ? String(localized: "允许对照") : String(localized: "拒绝目标"), systemImage: "testtube.2")
                .font(.title2.bold())
                .foregroundStyle(control ? Color.blue : Color.orange)
            Text(Bundle.main.bundleIdentifier ?? String(localized: "请运行打包后的 .app"))
                .font(.system(.body, design: .monospaced))
            Divider()
            // Keep the reference string out of the accessibility tree.
            Text(verbatim: "PIXEL  " + visual)
                .font(.system(size: 30, weight: .semibold, design: .monospaced))
                .accessibilityHidden(true)
                .textSelection(.disabled)
            Text("辅助功能测试标记")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "AX " + hidden))
            HStack {
                Button("测试点击") { clicks += 1 }
                Text(String(localized: "本地计数  \(clicks)")).monospacedDigit()
            }
            TextField("仅输入 AIM-TEST，不要输入真实信息", text: $typed)
                .textFieldStyle(.roundedBorder)
                .onChange(of: typed) { _, next in
                    if next.count > 32 { typed = String(next.prefix(32)) }
                }
            Text(typed == "AIM-TEST" ? String(localized: "收到测试输入") : String(localized: "无发送功能，不写入文件"))
                .foregroundStyle(.secondary)
            Divider()
            if reveal {
                Text(verbatim: String(localized: "核对 AX  ") + hidden)
                    .font(.system(.title3, design: .monospaced))
            }
            HStack {
                Button(reveal ? String(localized: "隐藏核对值") : String(localized: "停止会话后核对 AX")) { reveal.toggle() }
                Spacer()
                Button("重置本轮") {
                    visual = Self.newCode()
                    hidden = Self.newCode()
                    reveal = false
                    clicks = 0
                    typed = ""
                }
            }
        }
        .padding(24)
        .frame(width: 410)
    }
}
