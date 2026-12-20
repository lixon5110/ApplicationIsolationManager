import AppKit
import Combine
import IsolationCore

@MainActor
final class GuardModel: ObservableObject {
    typealias Request = @MainActor (ControllerBinding, ControllerInstance) -> Bool
    typealias Reason = GuardPair.Fallback
    private let settings: UserDefaults
    private let request: Request
    private let uptime: @MainActor () -> TimeInterval
    private var previousPlan = GuardPair.Plan.idle
    private var priorKeys = Set<GuardPair.Key>()
    private var wasInFront = false
    private var lastReminder: TimeInterval?
    private var lastRequest: TimeInterval?
    private var awaiting: ControllerInstance?
    private var timeout: Task<Void, Never>?
    private let timeoutInterval: TimeInterval
    private let modeKey = "guard.mode.v1"
    private let bindingKey = "guard.selected-pair.v2"
    private let oldKey = "guard.selected-app.v1"
    private let rebindKey = "guard.rebind.v2"
    private let hostKey = "guard.host-reminders.v1"
    private let frontKey = "guard.front-reminders.v1"

    /// A rejected, ambiguous or unconfirmed controller stays manual for the
    /// lifetime of that instance. Never send another request after a timer.
    private struct Hold {
        let launch: Date?
        let reason: Reason
    }
    private var held: [Int32: Hold] = [:]

    let canQuit: Bool
    @Published private(set) var mode: GuardMode = .remind
    @Published private(set) var binding: ControllerBinding?
    @Published private(set) var prompt: Reason?
    @Published private(set) var attention: Reason?
    @Published private(set) var requested = false
    @Published private(set) var overlap = false
    @Published private(set) var isPaused = false
    @Published private(set) var needsRebind = false
    @Published private(set) var hostReminders = false
    @Published private(set) var frontReminders = false
    var refresh: (() -> Void)?
    var log: ((IsolationCore.Event) -> Void)?

    init(settings: UserDefaults, canQuit: Bool = SkydiveQuit.available,
         timeoutInterval: TimeInterval = 5,
         uptime: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         request: @escaping Request = SkydiveQuit.request) {
        self.settings = settings
        self.canQuit = canQuit
        self.request = request
        self.uptime = uptime
        self.timeoutInterval = timeoutInterval
        hostReminders = settings.bool(forKey: hostKey)
        frontReminders = settings.bool(forKey: frontKey)
        let saved = GuardMode(rawValue: settings.string(forKey: modeKey) ?? "") ?? .remind
        if canQuit, saved == .quit, let data = settings.data(forKey: bindingKey), data.count <= 32768,
           let selected = try? JSONDecoder().decode(ControllerBinding.self, from: data), selected.valid {
            binding = selected
            mode = .quit
        } else {
            mode = saved == .quit ? .remind : saved
            needsRebind = canQuit && (saved == .quit || settings.bool(forKey: rebindKey))
            if canQuit {
                settings.removeObject(forKey: bindingKey)
                settings.set(mode.rawValue, forKey: modeKey)
                settings.set(needsRebind, forKey: rebindKey)
            }
        }
        settings.removeObject(forKey: oldKey)
    }

    /// Only a user-confirmed, validated selection can enable auto quit.
    func configure(_ next: GuardMode, selected: ControllerBinding? = nil) {
        if next == .quit {
            guard canQuit, !isPaused, let selected, selected.valid,
                  let data = try? JSONEncoder().encode(selected) else { return }
            settings.set(data, forKey: bindingKey)
            guard settings.data(forKey: bindingKey) == data else { revoke(); return }
            binding = selected
        } else {
            settings.removeObject(forKey: bindingKey)
            binding = nil
        }
        needsRebind = false
        settings.removeObject(forKey: rebindKey)
        mode = next
        settings.set(next.rawValue, forKey: modeKey)
        resetEpisode()
        log?(.guardChanged)
        refresh?()
    }

    /// Called before a policy refresh. Undo, imports and resets must never
    /// silently grant authority to close an app.
    func revoke() {
        mode = .remind
        binding = nil
        needsRebind = canQuit
        settings.set(GuardMode.remind.rawValue, forKey: modeKey)
        settings.removeObject(forKey: bindingKey)
        settings.set(needsRebind, forKey: rebindKey)
        resetEpisode()
        log?(.guardChanged)
    }

    func setHostReminders(_ enabled: Bool) {
        guard hostReminders != enabled else { return }
        hostReminders = enabled
        settings.set(enabled, forKey: hostKey)
        refresh?()
    }

    func setFrontReminders(_ enabled: Bool) {
        guard frontReminders != enabled else { return }
        frontReminders = enabled
        settings.set(enabled, forKey: frontKey)
        refresh?()
    }

    func setPaused(_ value: Bool) {
        guard isPaused != value else { return }
        if value {
            isPaused = true
            if awaiting != nil {
                stopWaiting()
                previousPlan = .idle
            }
        } else {
            isPaused = false
            refresh?()
        }
    }

    func update(_ apps: [AppInfo], policy: Policy, now _: Date) {
        guard !isPaused else { return }
        guard !apps.isEmpty else {
            // No observations at all is not proof an application exited.
            if mode == .quit, attention != .inactive {
                attention = .inactive
                if overlap { show(.inactive) }
            }
            return
        }
        let pair = GuardPair(apps, policy: policy, binding: binding)
        if overlap != pair.overlap { overlap = pair.overlap }
        let next = pair.plan(mode: mode, binding: binding, includeHosts: hostReminders)
        let keys = next == .prompt(.hostOnly) ? pair.riskKeys.union(pair.hostKeys) : pair.riskKeys
        let front = frontReminders && !wasInFront && pair.chatInFront
            && lastReminder.map { uptime() - $0 >= 15 } == true
        let changed = next != previousPlan || !keys.isSubset(of: priorKeys)
        priorKeys = keys
        wasInFront = pair.chatInFront
        previousPlan = next

        // An incomplete launch date cannot establish a new process generation.
        let unknownController = pair.controllers.contains { ($0.processID ?? 0) <= 1 }
        func present(_ pid: Int32, _ launch: Date?) -> Bool {
            unknownController || apps.contains {
                $0.processID == pid && (launch == nil || $0.launchDate == nil || $0.launchDate == launch)
            }
        }
        // A nonempty but incomplete workspace snapshot can also omit a live
        // process. Keep dated refusals until the PID demonstrably changes
        // generation. One entry per PID, only in memory.
        if !held.isEmpty {
            for app in apps {
                guard let pid = app.processID, let date = app.launchDate,
                      let heldStart = held[pid]?.launch, date > heldStart else { continue }
                held.removeValue(forKey: pid)
            }
            held = held.filter { $0.value.launch != nil || present($0.key, nil) }
        }
        if let awaiting, !present(awaiting.processID, awaiting.launched) {
            log?(.controllerNoLongerListed)
            stopWaiting()
        }
        let recovered = attention == .inactive
        if recovered {
            attention = nil
            if prompt == .inactive { prompt = nil }
        }
        guard changed || front || recovered else { return }
        switch next {
        case .idle:
            stopWaiting()
            attention = nil
            if prompt != .preview { prompt = nil }
        case .prompt(let reason):
            stopWaiting()
            if mode == .quit && pair.overlap {
                for app in pair.controllers {
                    guard let pid = app.processID, pid > 1, held[pid] == nil else { continue }
                    held[pid] = Hold(launch: app.launchDate, reason: reason)
                }
            }
            show(reason)
        case let .quit(target, instance):
            if awaiting == instance { return }
            stopWaiting()
            if let hold = held[instance.processID] {
                show(hold.reason)
                return
            }
            let elapsed = uptime()
            if let lastRequest, elapsed - lastRequest < 30 {
                held[instance.processID] = Hold(launch: instance.launched, reason: .cooldown)
                show(.cooldown)
                return
            }
            lastRequest = elapsed
            prompt = nil
            attention = nil
            held[instance.processID] = Hold(launch: instance.launched, reason: .notConfirmed)
            guard request(target, instance) else {
                held[instance.processID] = Hold(launch: instance.launched, reason: .rejected)
                log?(.quitNotConfirmed)
                show(.rejected)
                return
            }
            requested = true
            awaiting = instance
            log?(.quitRequested)
            timeout = Task { @MainActor [weak self, timeoutInterval] in
                do { try await Task.sleep(for: .seconds(timeoutInterval)) } catch { return }
                guard let self, self.awaiting == instance else { return }
                self.refresh?()
                guard self.awaiting == instance else { return }
                self.stopWaiting()
                self.log?(.quitNotConfirmed)
                self.show(.notConfirmed)
            }
        }
    }

    func preview() {
        guard prompt == nil, !requested, !isPaused else { return }
        prompt = .preview
    }

    func dismiss() { prompt = nil }

    private func show(_ reason: Reason) {
        if mode == .quit { attention = reason }
        guard prompt != reason else { return }
        prompt = reason
        lastReminder = uptime()
        log?(.guardPrompt)
    }

    private func stopWaiting() {
        timeout?.cancel()
        timeout = nil
        awaiting = nil
        if requested { requested = false }
    }

    private func resetEpisode() {
        stopWaiting()
        previousPlan = .idle
        priorKeys = []
        wasInFront = false
        attention = nil
        prompt = nil
    }
}
