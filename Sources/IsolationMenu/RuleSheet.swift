import SwiftUI
import IsolationCore

struct RuleSheet: View {
    @ObservedObject var model: DesktopModel
    let draft: RuleDraft
    @Environment(\.dismiss) private var dismiss
    @State private var id: String
    @State private var role: Role
    @State private var error: String?
    @State private var selecting = false
    @State private var discard = false
    @State private var confirmDenialChange = false
    @State private var candidates: [RunningChoice] = []
    @FocusState private var focused: Bool

    init(model: DesktopModel, draft: RuleDraft) {
        self.model = model
        self.draft = draft
        _id = State(initialValue: draft.initialID)
        _role = State(initialValue: draft.role)
    }

    private var dirty: Bool { id != draft.initialID || role != draft.role }
    private func saveRule() {
        if model.addRule(id, role: role, replacing: draft.original?.id) {
            dismiss()
        } else {
            error = model.notice ?? String(localized: "未保存，请核对输入。")
        }
    }

    private var validation: RuleDraft.Validation { draft.validate(id, role: role, against: model.policy) }
    private var explanation: String {
        switch role {
        case .deny: String(localized: "与控制端同时运行时提醒。配置片段将明确拒绝此应用。")
        case .allow: String(localized: "只在严格模式下导出。控制端仍须通过其他审批。")
        case .observer: String(localized: "用于识别控制端。不写入 Computer Use 配置。")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.original == nil ? String(localized: "添加应用") : String(localized: "编辑规则"))
                .font(.title2.weight(.semibold))
            HStack {
                Button("选择应用…") {
                    model.notice = nil
                    if let result = model.chooseApp() { id = result }
                    else if let message = model.notice { error = message }
                }
                Button("从运行列表选取") {
                    candidates = model.runningOptions()
                    selecting = true
                }
                .popover(isPresented: $selecting) {
                    RunningList(candidates: candidates) { result in
                        id = result
                        selecting = false
                    }
                }
                .onChange(of: selecting) { _, visible in if !visible { candidates = [] } }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("应用标识符").font(.headline)
                TextField("Bundle ID", text: $id)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .accessibilityLabel("应用标识符")
                    .onChange(of: id) { _, _ in error = nil }
                if let original = draft.original, id != original.id {
                    SupportingText(text: String(localized: "保存后将替换\(original.id)。"), warning: true)
                }
                if let error {
                    SupportingText(text: error, warning: true)
                } else if validation == .invalid {
                    SupportingText(text: String(localized: "请填写完整标识符，例如 com.example.App。"), warning: true)
                } else if validation == .duplicate {
                    SupportingText(text: String(localized: "名单中已有这个标识符，请编辑现有规则。"), warning: true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Picker("规则", selection: $role) {
                    ForEach(Role.allCases, id: \.self) { item in Text(item.label).tag(item) }
                }
                .labelsHidden().pickerStyle(.segmented)
                .onChange(of: role) { _, _ in error = nil }
                SupportingText(text: explanation)
                if role != .deny, draft.original?.role == .deny || id == Policy.exampleID {
                    SupportingText(text: String(localized: "改变类别后，导出的配置将不再拒绝此应用。"), warning: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button("取消") {
                    if dirty { discard = true } else { dismiss() }
                }
                .keyboardShortcut(.cancelAction)
                .confirmationDialog("放弃未保存的修改？", isPresented: $discard, titleVisibility: .visible) {
                    Button("放弃修改", role: .destructive) { dismiss() }
                    Button("继续编辑", role: .cancel) {}
                }
                Button(draft.original == nil ? String(localized: "添加") : String(localized: "保存")) {
                    if draft.dropsDenial(id, role: role) {
                        confirmDenialChange = true
                    } else {
                        saveRule()
                    }
                }
                .modifier(ProminentAction())
                .disabled(validation != .ready)
                .keyboardShortcut(.defaultAction)
                .confirmationDialog("移除这条拒绝规则？", isPresented: $confirmDenialChange,
                                    titleVisibility: .visible) {
                    Button("确认更改", role: .destructive) { saveRule() }
                    Button("继续编辑", role: .cancel) {}
                } message: {
                    Text("保存后，旧标识符将不再被明确拒绝。已合并的配置不会自动更新。")
                }
            }
        }
        .padding(24).frame(width: 432)
        .background { FloatingBackdrop() }
        .interactiveDismissDisabled(dirty)
        .onAppear { focused = id.isEmpty }
    }
}

private struct RunningList: View {
    let candidates: [RunningChoice]
    let choose: (String) -> Void
    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        let filtered = candidates.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) ||
                $0.id.localizedCaseInsensitiveContains(query)
        }
        VStack(spacing: 8) {
            TextField("搜索运行中的应用", text: $query)
                .textFieldStyle(.roundedBorder).focused($focused)
            if filtered.isEmpty {
                Spacer()
                EmptySection(symbol: "magnifyingglass", title: String(localized: "没有匹配的应用"), caption: String(localized: "请检查名称或手动填写标识符。"))
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { app in
                            Button { choose(app.id) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: app.name).font(.body.weight(.medium))
                                    Text(verbatim: app.id).font(.caption).foregroundStyle(.secondary)
                                }
                                .lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                            }
                            .buttonStyle(PanelRowStyle())
                        }
                    }
                }
            }
        }
        .frame(width: 320, height: 280)
        .padding(12)
        .background { FloatingBackdrop() }
        .onAppear { focused = true }
    }
}
