import AppKit
import Combine
import IsolationCore
import ServiceManagement
import UniformTypeIdentifiers

typealias Snapshot = IsolationCore.Observation

@MainActor
final class DesktopModel: ObservableObject {
    let weChatGuard: GuardModel
    @Published private(set) var policy = Policy()
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var journal = Journal()
    @Published private(set) var session = Session()
    @Published private(set) var login: SMAppService.Status = .notRegistered
    @Published private(set) var damagedPreferences = false
    @Published private(set) var choices: [String] = []
    @Published private(set) var showStatusText: Bool
    @Published private(set) var maskNames: Bool
    @Published private(set) var preferGlass: Bool
    @Published var page: ManagerPage = .rules
    @Published var showPreflight = false
    @Published var notice: String?
    @Published var selectedID: String?
    @Published var query = ""
    @Published var findRevision = 0
    @Published private(set) var confirmedIDs = Set<String>()
    @Published var roleFilter: Role?
    @Published var journalFilter: IsolationCore.Event.Category?
    @Published var draft: RuleDraft?
    @Published var removing: Rule?
    @Published private(set) var lastRemoval: Rule?
    @Published private(set) var review: FileReview?
    @Published private(set) var checkingFile = false
    @Published private(set) var reviewExpiry: ReviewExpiry?
    @Published var pendingRestore: RuleRestore?
    @Published private(set) var lastRestore: RuleRestore?
    @Published private(set) var readingBackup = false
    private var fileWatch: ConfigurationWatch?
    private var expiryTask: Task<Void, Never>?
    private var copiedSuggestionNotice: String?
    private var reviewRevision = UUID()

    private let preferences: UserDefaults
    private let storageKey = "application-isolation.policy.v1"
    private let readApps: @MainActor () -> [AppInfo]
    private let now: @MainActor () -> Date
    private let playSound: @MainActor () -> Void
    private var observation: NSKeyValueObservation?
    private var subscriptions = Set<AnyCancellable>()
    private var resumeTask: Task<Void, Never>?
    private var rescanTask: Task<Void, Never>?
    private var sleeping = false
    private var screensAsleep = false
    private var inactiveSession = false

    init(preferences: UserDefaults = .standard,
         readApps: (@MainActor () -> [AppInfo])? = nil,
         now: @escaping @MainActor () -> Date = { Date() },
         guardController: GuardModel? = nil,
         playSound: @escaping @MainActor () -> Void = { NSSound.beep() }) {
        self.weChatGuard = guardController ?? GuardModel(settings: preferences)
        self.preferences = preferences
        self.readApps = readApps ?? { DesktopModel.desktopApps() }
        self.now = now
        self.playSound = playSound
        showStatusText = !preferences.bool(forKey: "menu.iconOnly")
        maskNames = preferences.bool(forKey: "menu.maskNames")
        preferGlass = !preferences.bool(forKey: "appearance.solid")
        if let stored = preferences.object(forKey: storageKey) {
            if let data = stored as? Data, let restored = try? Policy(decoding: data) {
                policy = restored
            } else {
                damagedPreferences = true
                journal.append(.badArchive, at: now())
            }
        }
        if let selected = weChatGuard.binding,
           damagedPreferences || preferences.data(forKey: storageKey) == nil ||
               !policy.identifiers(.deny).contains(selected.chat.identifier) {
            weChatGuard.revoke()
        }
        selectedID = policy.rules.first(where: { $0.id == Policy.exampleID })?.id ?? policy.rules.first?.id
        weChatGuard.refresh = { [weak self] in self?.refresh() }
        weChatGuard.hasSavedRule = { [weak self] pair in
            guard let self, !self.damagedPreferences,
                  let data = self.preferences.data(forKey: self.storageKey),
                  let saved = try? Policy(decoding: data) else { return false }
            return self.policy.identifiers(.deny).contains(pair.chat.identifier) &&
                saved.identifiers(.deny).contains(pair.chat.identifier)
        }
        weChatGuard.log = { [weak self] event in
            guard let self else { return }
            self.journal.append(event, at: self.now())
        }
        if readApps == nil { watchDesktop() }
        refresh()
    }

    private func watchDesktop() {
        let workspace = NSWorkspace.shared
        // Launch notifications alone miss background apps and LSUIElement agents.
        observation = workspace.observe(\.runningApplications, options: [.new]) {
            [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        let updates: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in updates {
            workspace.notificationCenter.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in self?.workspaceChanged(name) }
                }
                .store(in: &subscriptions)
        }
        // Reconcile missed launches and delayed metadata. Notifications remain
        // the fast path. No window inspection, screenshots or input monitoring.
        rescanTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2), tolerance: .milliseconds(200)) } catch { return }
                guard let self else { return }
                if !self.weChatGuard.isPaused { self.refresh() }
            }
        }
    }

    func workspaceChanged(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.screensDidSleepNotification: screensAsleep = true
        case NSWorkspace.screensDidWakeNotification: screensAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification: inactiveSession = true
        case NSWorkspace.sessionDidBecomeActiveNotification: inactiveSession = false
        default: refresh(); return
        }
        let paused = sleeping || screensAsleep || inactiveSession
        if paused { expireReview(.elapsed) }
        weChatGuard.setPaused(paused)
    }

    static func desktopApps(_ running: [NSRunningApplication] = NSWorkspace.shared.runningApplications) -> [AppInfo] {
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return running.compactMap { app in
            guard !app.isTerminated else { return nil }
            return AppInfo(bundleID: app.bundleIdentifier, name: app.localizedName,
                           executable: app.executableURL?.lastPathComponent,
                           isActive: app.processIdentifier == active, processID: app.processIdentifier,
                           launchDate: app.launchDate)
        }
    }

    /// Only requested when the user opens the app chooser.
    func runningOptions() -> [RunningChoice] {
        var options: [String: RunningChoice] = [:]
        for app in readApps() {
            guard let id = app.bundleID, Policy.validID(id) else { continue }
            options[id] = RunningChoice(id: id, name: app.displayName)
        }
        return options.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func refresh() {
        guard !weChatGuard.isPaused else { return }
        let date = now()
        checkDeadline(at: date)
        checkReviewAge(at: date)
        let infos = readApps()
        weChatGuard.update(infos, policy: damagedPreferences ? emptyGuardPolicy : policy, now: date)
        let options = Set(infos.compactMap(\.bundleID).filter(Policy.validID)).sorted()
        if options != choices { choices = options }
        let current = Snapshot(infos, policy: policy, binding: weChatGuard.binding)
        if current != snapshot {
            if current.state != snapshot.state {
                journal.append(.state(current.state), at: date)
            }
            if current.unverifiedTargetCount > 0 && snapshot.unverifiedTargetCount == 0 {
                journal.append(.possibleTarget, at: date)
            }
            if current.conflict && snapshot.conflict && current.hostOnly != snapshot.hostOnly {
                journal.append(current.hostOnly ? .controllerGone : .controllerAppeared, at: date)
            }
            let alert = current.shouldAlert(after: snapshot)
            if alert && snapshot.state == current.state && snapshot.hostOnly == current.hostOnly {
                journal.append(.riskChanged, at: date)
            }
            session.update(conflict: current.conflict, at: date)
            snapshot = current
            if alert && policy.audibleAlert && !session.isMuted(at: date) { playSound() }
        }
        let status = SMAppService.mainApp.status
        if login != status {
            login = status
            if status == .requiresApproval { journal.append(.approvalNeeded, at: date) }
        }
    }

    private var emptyGuardPolicy: Policy {
        var empty = Policy()
        empty.remove(Policy.exampleID)
        return empty
    }

    @discardableResult
    func enableAutoQuit(_ selected: ControllerBinding) -> Bool {
        guard !damagedPreferences, !weChatGuard.isPaused, weChatGuard.canQuit, selected.valid,
              policy.identifiers(.deny).contains(selected.chat.identifier),
              let data = try? policy.encoded() else { return false }
        // The example rule is initially an in-memory default. A saved binding
        // must always have its own recoverable, explicit policy after restart.
        preferences.set(data, forKey: storageKey)
        guard preferences.data(forKey: storageKey) == data else { return false }
        weChatGuard.configure(.quit, selected: selected)
        return weChatGuard.mode == .quit && weChatGuard.binding == selected
    }

    func setMaskNames(_ enabled: Bool) {
        maskNames = enabled
        preferences.set(enabled, forKey: "menu.maskNames")
    }

    func setStatusText(_ enabled: Bool) {
        showStatusText = enabled
        preferences.set(!enabled, forKey: "menu.iconOnly")
    }

    func setGlass(_ enabled: Bool) {
        preferGlass = enabled
        preferences.set(!enabled, forKey: "appearance.solid")
    }

    func setSound(_ enabled: Bool) {
        guard !damagedPreferences else { return }
        var updated = policy
        updated.audibleAlert = enabled
        if save(updated), !enabled, session.mutedUntil != nil { mute(minutes: 0) }
    }

    func mute(minutes: Int) {
        guard [0, 15, 30, 60].contains(minutes), policy.audibleAlert || minutes == 0 else { return }
        let date = now()
        resumeTask?.cancel()
        session.silence(forMinutes: minutes, at: date)
        journal.append(minutes == 0 ? .resumed : .muted, at: date)
        scheduleResume()
    }

    private func scheduleResume() {
        guard let deadline = session.mutedUntil else { return }
        let delay = min(max(deadline.timeIntervalSince(now()), 0.25), 3600)
        resumeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self else { return }
            self.checkDeadline(at: self.now())
            if self.session.mutedUntil != nil { self.scheduleResume() }
        }
    }

    private func checkDeadline(at date: Date) {
        // Wake and clock changes can make the wall clock advance before the timer fires.
        guard session.mutedUntil != nil && !session.isMuted(at: date) else { return }
        session.expireMute(at: date)
        resumeTask?.cancel()
        journal.append(.resumed, at: date)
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
            journal.append(.loginChanged, at: now())
            notice = nil
        } catch {
            journal.append(.loginFailed, at: now())
            notice = String(localized: "登录项更改失败，请核对安装位置、签名及系统审批。")
        }
    }

    @discardableResult
    private func save(_ next: Policy, reset: Bool = false) -> Bool {
        guard !damagedPreferences || reset else { return false }
        do {
            let data = try next.encoded()
            preferences.set(data, forKey: storageKey)
            guard preferences.data(forKey: storageKey) == data else {
                throw CocoaError(.fileWriteUnknown)
            }
            if reset || next.rules != policy.rules || next.restrictOthers != policy.restrictOthers {
                clearReview()
                lastRemoval = nil
                lastRestore = nil
            }
            if reset {
                confirmedIDs.removeAll()
            } else if next.rules != policy.rules {
                for old in policy.rules where !next.rules.contains(old) { confirmedIDs.remove(old.id) }
            }
            if let selected = weChatGuard.binding,
               reset || !next.identifiers(.deny).contains(selected.chat.identifier) {
                weChatGuard.revoke()
            }
            policy = next
            damagedPreferences = false
            journal.append(reset ? .restoredDefaults : .policyChanged, at: now())
            notice = nil
            refresh()
            return true
        } catch {
            notice = String(localized: "无法保存设置，请检查本机存储空间。")
            journal.append(.saveFailed, at: now())
            return false
        }
    }

    func clearJournal() { journal.clear() }

    func resetPreferences() {
        if save(Policy(), reset: true) { select(Policy.exampleID) }
    }

    func setStrict(_ enabled: Bool) {
        var updated = policy
        updated.restrictOthers = enabled
        save(updated)
    }

    func addRule(_ id: String, role: Role, replacing original: String? = nil) -> Bool {
        var updated = policy
        let rule = Rule(id.trimmingCharacters(in: .whitespacesAndNewlines), role)
        do {
            if let original {
                try updated.replace(original, with: rule)
            } else {
                try updated.add(rule)
            }
            guard save(updated) else { return false }
            select(rule.id)
            return true
        } catch {
            journal.append(.rejectedRule, at: now())
            switch error as? PolicyError {
            case .duplicate: notice = String(localized: "该标识符已经在名单中。请编辑现有规则。")
            case .missingOriginal: notice = String(localized: "原规则已被移除，请关闭后重试。")
            default: notice = String(localized: "请输入完整的 Bundle ID，例如 com.example.App。")
            }
            return false
        }
    }

    func remove(_ id: String) {
        guard let item = policy.rules.first(where: { $0.id == id }) else { return }
        var updated = policy
        updated.remove(id)
        if save(updated) {
            lastRemoval = item
            if selectedID == id { selectedID = filteredRules.first?.id }
            notice = String(localized: "已移除本地规则。")
        }
    }

    func undoRemoval() {
        guard let item = lastRemoval else { return }
        if addRule(item.id, role: item.role) { notice = String(localized: "已恢复规则。") }
    }

    func chooseConfiguration() {
        guard !checkingFile, !damagedPreferences, (try? policy.fragment()) != nil else { return }
        let picker = NSOpenPanel()
        picker.title = String(localized: "只读核对 Computer Use 配置")
        picker.prompt = String(localized: "核对文件")
        picker.message = String(localized: "请选择实际使用的 config.toml。按 ⇧⌘G 可前往 ~/.codex/。")
        picker.allowsMultipleSelection = false
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.resolvesAliases = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        Task { await checkConfiguration(url) }
    }

    func checkConfiguration(_ url: URL) async {
        guard !checkingFile, !damagedPreferences else { return }
        clearReview()
        checkingFile = true
        let revision = reviewRevision
        let expected = policy
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            checkingFile = false
        }
        let invalidate: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.reviewRevision == revision else { return }
                self.expireReview(.changed)
            }
        }
        let result = await Task.detached(priority: .userInitiated) {
            ConfigurationCheck.reviewingChanges(at: url, policy: expected, onChange: invalidate)
        }.value
        guard revision == reviewRevision else { return }
        fileWatch = result.watch
        recordReview(result.report)
    }

    func recordReview(_ report: ConfigurationReview) {
        let date = now()
        reviewExpiry = nil
        review = FileReview(report: report, time: date)
        journal.append(report.result == .matches ? .fileMatched : .fileMismatch, at: date)
        expiryTask?.cancel()
        expiryTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(FileReview.lifetime)) } catch { return }
            self?.expireReview(.elapsed)
        }
    }

    private func checkReviewAge(at date: Date) {
        guard let time = review?.time else { return }
        let age = date.timeIntervalSince(time)
        if age < 0 || age >= FileReview.lifetime { expireReview(.elapsed) }
    }

    func expireReview(_ reason: ReviewExpiry) {
        guard review != nil || checkingFile else { return }
        clearReview()
        reviewExpiry = reason
        if reason == .changed { journal.append(.fileChanged, at: now()) }
    }

    func clearReview() {
        expiryTask?.cancel()
        expiryTask = nil
        fileWatch = nil
        review = nil
        reviewExpiry = nil
        reviewRevision = UUID()
        if let copiedSuggestionNotice, notice == copiedSuggestionNotice { notice = nil }
        copiedSuggestionNotice = nil
    }

    func chooseBackup() {
        guard !damagedPreferences, !readingBackup, pendingRestore == nil else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "预览规则备份")
        panel.prompt = String(localized: "查看更改")
        panel.message = String(localized: "选择助手导出的 JSON 文件。确认之前不会更改规则。")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task { await previewBackup(file) }
    }

    func previewBackup(_ file: URL) async {
        guard !readingBackup, !damagedPreferences, pendingRestore == nil, draft == nil, removing == nil else { return }
        readingBackup = true
        let scoped = file.startAccessingSecurityScopedResource()
        defer {
            if scoped { file.stopAccessingSecurityScopedResource() }
            readingBackup = false
        }
        do {
            let backup = try await Task.detached(priority: .userInitiated) {
                try RuleBackup(reading: file)
            }.value
            guard draft == nil, removing == nil else { return }
            let plan = RuleRestore(current: policy, proposed: backup)
            notice = plan.isUnchanged ? String(localized: "备份与当前规则相同。") : nil
            if !plan.isUnchanged { pendingRestore = plan }
        } catch {
            journal.append(.backupRejected, at: now())
            notice = String(localized: "无法导入。请选择完整的规则备份，限 1 MiB、2,048 条规则，不接受符号链接。")
        }
    }

    func restoreRules(_ plan: RuleRestore) {
        guard pendingRestore?.id == plan.id else { return }
        pendingRestore = nil
        guard let next = try? plan.applying(to: policy) else {
            notice = String(localized: "本地规则已更改，请重新预览备份。")
            return
        }
        if save(next) {
            lastRestore = plan
            selectInitialRule()
            journal.append(.backupRestored, at: now())
            notice = String(localized: "已恢复本地规则。请重新核对外部配置。")
        }
    }

    func undoRestore() {
        guard let next = try? lastRestore?.undoing(in: policy), save(next) else { return }
        selectInitialRule()
        journal.append(.restoreUndone, at: now())
        notice = String(localized: "已撤销上次恢复。")
    }

    private func selectInitialRule() {
        select(policy.rules.first(where: { $0.id == Policy.exampleID })?.id ?? policy.rules.first?.id)
    }

    func saveBackup() {
        guard !damagedPreferences, (try? policy.fragment()) != nil else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "备份本地规则")
        panel.prompt = String(localized: "创建备份")
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "AIM-Rules.json"
        panel.message = String(localized: "包含应用标识符、类别和严格模式。请妥善保存此文件。")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try RuleBackup(policy).save(to: file)
            journal.append(.backupSaved, at: now())
            notice = String(localized: "已备份本地规则。")
        } catch {
            journal.append(.exportFailed, at: now())
            notice = String(localized: "备份失败。请使用新文件名并检查规则数量。")
        }
    }
}

struct RunningChoice: Identifiable {
    let id: String
    let name: String
}

extension DesktopModel {
    func chooseApp() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = String(localized: "从应用包读取 Bundle ID")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let id = Bundle(url: url)?.bundleIdentifier, Policy.validID(id) else {
            notice = String(localized: "无法读取可用的 Bundle ID。请核对应用或手动输入。")
            journal.append(.invalidBundle, at: now())
            return nil
        }
        confirmedIDs.insert(id)
        return id
    }

    func compareInstalledApp(with rule: Rule) {
        notice = nil
        guard let identifier = chooseApp() else { return }
        if identifier != rule.id {
            confirmedIDs.remove(rule.id)
            draft = RuleDraft(original: rule, candidate: identifier)
        } else {
            notice = String(localized: "所选应用的 Bundle ID 与本地规则一致。")
        }
    }

    func copyPolicy() {
        guard !damagedPreferences, let text = try? policy.fragment() else { return }
        copyText(text, notice: String(localized: "已复制完整规则片段，尚未写入外部配置。"))
    }

    func copyAddition() {
        checkReviewAge(at: now())
        guard !damagedPreferences, let addition = review?.report.addition else { return }
        let place = addition.placement == .endOfFile ? String(localized: "文件末尾") : String(localized: "已有的应用规则表内")
        let message = String(localized: "已复制缺失项，请粘贴到\(place)。")
        copiedSuggestionNotice = message
        copyText(addition.snippet, notice: message)
    }

    private func copyText(_ text: String, notice message: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(text, forType: .string) {
            notice = message
        } else {
            notice = String(localized: "复制失败，请尝试导出文件。")
            journal.append(.clipboardFailed, at: now())
        }
    }

    func exportPolicy() {
        guard !damagedPreferences, (try? policy.fragment()) != nil else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "导出 Computer Use 规则片段")
        panel.prompt = String(localized: "新建文件")
        panel.nameFieldStringValue = "aim-computer-use.toml"
        panel.message = String(localized: "请新建 .toml 文件。不会覆盖现有配置，也不会自动应用。")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try policy.export(to: url)
            journal.append(.exported, at: now())
            notice = String(localized: "已导出。核对并合并后，请重启客户端验证。")
        } catch {
            journal.append(.exportFailed, at: now())
            notice = String(localized: "导出失败。请使用新的 .toml 文件名，避开 config.toml 和 requirements.toml。")
        }
    }

    func journalText(for category: IsolationCore.Event.Category?) -> String {
        journal.filtered(by: category).reversed().map { entry in
            "\(entry.time.ISO8601Format())\t\(entry.event.summary)"
        }.joined(separator: "\n") + "\n"
    }

    func exportJournal(_ category: IsolationCore.Event.Category?) {
        guard !journal.filtered(by: category).isEmpty else { return }
        let text = journalText(for: category)
        let panel = NSSavePanel()
        panel.title = String(localized: "导出筛选后的事件")
        panel.prompt = String(localized: "新建文件")
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "aim-events.txt"
        panel.message = String(localized: "仅包含 UTC 时间和事件摘要。请保管好导出的本地记录。")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard url.pathExtension.lowercased() == "txt" else { throw CocoaError(.fileWriteInvalidFileName) }
            try Data(text.utf8).write(to: url, options: .withoutOverwriting)
            notice = String(localized: "已将所选事件保存到新文件。")
        } catch {
            journal.append(.exportFailed, at: now())
            notice = String(localized: "保存失败，请使用新的 .txt 文件名。")
        }
    }

    func openSystemSettings() {
        let workspace = NSWorkspace.shared
        if let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.systempreferences"),
           workspace.open(url) { return }
        notice = String(localized: "请从苹果菜单打开系统设置。")
    }
}
