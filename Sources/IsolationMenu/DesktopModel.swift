import AppKit
import Combine
import IsolationCore
import ServiceManagement
import UniformTypeIdentifiers

typealias Snapshot = IsolationCore.Observation

@MainActor
final class DesktopModel: ObservableObject {
    @Published private(set) var policy = Policy()
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var journal = Journal()
    @Published private(set) var login: SMAppService.Status = .notRegistered
    @Published private(set) var damagedPreferences = false
    @Published private(set) var choices: [String] = []
    @Published var notice: String?

    private let preferences: UserDefaults
    private let storageKey = "application-isolation.policy.v1"
    private var observation: NSKeyValueObservation?
    private var subscriptions = Set<AnyCancellable>()

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        if let stored = preferences.object(forKey: storageKey) {
            if let data = stored as? Data, let restored = try? Policy(decoding: data) {
                policy = restored
            } else {
                damagedPreferences = true
                journal.append(.badArchive)
            }
        }

        let workspace = NSWorkspace.shared
        // didLaunch alone omits background apps and LSUIElement agents.
        observation = workspace.observe(\.runningApplications, options: [.new]) {
            [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        let updates: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in updates {
            workspace.notificationCenter.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in self?.refresh() }
                }
                .store(in: &subscriptions)
        }
        refresh()
    }

    func refresh() {
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let infos = apps.map { app in
            AppInfo(bundleID: app.bundleIdentifier, name: app.localizedName,
                    executable: app.executableURL?.lastPathComponent,
                    isActive: app.processIdentifier == active)
        }
        // Only IDs are offered to the editor. No window enumeration or content inspection.
        let options = Set(infos.compactMap(\.bundleID).filter(Policy.validID)).sorted()
        if options != choices { choices = options }
        let current = Snapshot(infos, policy: policy)
        if current != snapshot {
            if current.state != snapshot.state { journal.append(.state(current.state)) }
            if current.unverifiedTargetCount > 0 && snapshot.unverifiedTargetCount == 0 {
                journal.append(.possibleTarget)
            }
            let alert = current.shouldAlert(after: snapshot)
            snapshot = current
            if alert && policy.audibleAlert { NSSound.beep() }
        }
        let status = SMAppService.mainApp.status
        if login != status {
            login = status
            if status == .requiresApproval { journal.append(.approvalNeeded) }
        }
    }

    private func save(_ next: Policy, reset: Bool = false) {
        guard !damagedPreferences || reset else { return }
        do {
            let data = try next.encoded()
            preferences.set(data, forKey: storageKey)
            guard preferences.data(forKey: storageKey) == data else {
                throw CocoaError(.fileWriteUnknown)
            }
            policy = next
            damagedPreferences = false
            journal.append(reset ? .restoredDefaults : .policyChanged)
            notice = "已保存到本机。外部配置未修改。"
            refresh()
        } catch {
            notice = "无法保存规则。请查看本机存储状态。"
            journal.append(.saveFailed)
        }
    }

    func clearJournal() { journal.clear() }

    func resetPreferences() { save(Policy(), reset: true) }

    func chooseApp() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "从应用包读取 Bundle ID"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let id = Bundle(url: url)?.bundleIdentifier, Policy.validID(id) else {
            notice = "无法读取可用的 Bundle ID。请核对应用或手动输入。"
            journal.append(.invalidBundle)
            return nil
        }
        return id
    }

    func addRule(_ id: String, role: Role) -> Bool {
        var updated = policy
        do {
            try updated.add(Rule(id.trimmingCharacters(in: .whitespacesAndNewlines), role))
            save(updated)
            return policy == updated
        } catch {
            journal.append(.rejectedRule)
            notice = (error as? PolicyError) == .duplicate
                ? "该标识符已在列表中。更换类别前请先移除原规则。"
                : "请输入完整 Bundle ID，例如 com.example.App。只接受字母、数字、点号和连字符。"
            return false
        }
    }

    func remove(_ id: String) {
        var updated = policy
        updated.remove(id)
        save(updated)
    }

    func setStrict(_ enabled: Bool) {
        var updated = policy
        updated.restrictOthers = enabled
        save(updated)
    }

    func setSound(_ enabled: Bool) {
        var updated = policy
        updated.audibleAlert = enabled
        save(updated)
    }

    func setLogin(_ enable: Bool) {
        defer { refresh() }
        do {
            let service = SMAppService.mainApp
            if enable {
                try service.register()
            } else {
                try service.unregister()
            }
            journal.append(.loginChanged)
            notice = nil
        } catch {
            journal.append(.loginFailed)
            notice = "登录项未成功更改。请确认应用安装位置、签名及系统审批状态。"
        }
    }

    func exportPolicy() {
        guard !damagedPreferences else { return }
        let panel = NSSavePanel()
        panel.title = "导出 Computer Use 规则片段"
        panel.prompt = "新建文件"
        panel.nameFieldStringValue = "aim-computer-use.toml"
        panel.message = "请新建 .toml 文件。不会覆盖现有配置，也不会自动应用。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try policy.export(to: url)
            journal.append(.exported)
            notice = "已导出片段。请核对并合并，再重启客户端验证。"
        } catch {
            journal.append(.exportFailed)
            notice = "未能导出。请使用新的 .toml 文件名，避开 config.toml 和 requirements.toml。"
        }
    }
}
