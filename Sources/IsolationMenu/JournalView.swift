import IsolationCore
import SwiftUI

struct JournalView: View {
    @ObservedObject var model: DesktopModel
    @State private var confirming = false

    var body: some View {
        let entries = model.journal.filtered(by: model.journalFilter)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("事件类型", selection: $model.journalFilter) {
                    Text("全部").tag(nil as IsolationCore.Event.Category?)
                    ForEach(IsolationCore.Event.Category.allCases, id: \.self) { item in
                        Text(item.title).tag(Optional(item))
                    }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                Button("导出所选…") { model.exportJournal(model.journalFilter) }
                    .modifier(SecondaryAction()).disabled(entries.isEmpty)
                    .help("仅导出所选类别的时间与事件，不包含应用名称和标识符")
                Button("清空…") { confirming = true }
                    .disabled(model.journal.entries.isEmpty)
                    .confirmationDialog("清空所有类别的记录？本次共存次数将保留。",
                                        isPresented: $confirming, titleVisibility: .visible) {
                        Button("清空记录", role: .destructive) { model.clearJournal() }
                        Button("取消", role: .cancel) {}
                    }
            }.padding(.horizontal, 20).padding(.vertical, 16)
            Divider()
            if entries.isEmpty {
                EmptySection(symbol: "clock", title: String(localized: "没有对应的记录"), caption: String(localized: "符合条件的事件会在这里显示。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(entries) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(entry.time, format: .dateTime.hour().minute().second())
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 96, alignment: .leading)
                        Image(systemName: entry.event.category.symbol)
                            .frame(width: 18)
                            .foregroundStyle(entry.event.category == .warning ? Ink.warning : Color.secondary)
                            .accessibilityLabel(entry.event.category.title)
                        Text(entry.event.summary).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .padding(.vertical, 6).accessibilityElement(children: .combine)
                }.listStyle(.inset)
            }
            Divider()
            HStack {
                Text(String(localized: "本次共存 \(model.session.count) 次"))
                Spacer()
                Text("保留最近 100 条，退出后清空")
            }
            .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.vertical, 12)
        }
    }
}
