import SwiftUI

struct AlertMenu: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        Menu {
            if model.policy.audibleAlert {
                if model.session.mutedUntil != nil {
                    Button("恢复提示音") { model.mute(minutes: 0) }
                }
                ForEach([15, 30, 60], id: \.self) { minutes in
                    Button(String(localized: "静音 \(minutes) 分钟")) { model.mute(minutes: minutes) }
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
                    Text(String(localized: "静音至 \(deadline.formatted(date: .omitted, time: .shortened))"))
                } else {
                    Text(model.policy.audibleAlert ? String(localized: "提示音已开") : String(localized: "提示音已关"))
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
