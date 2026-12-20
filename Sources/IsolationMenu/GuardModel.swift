import AppKit
import Combine
import IsolationCore

@MainActor
final class GuardModel: ObservableObject {
    typealias Request = @MainActor (ControllerBinding, ControllerInstance) -> Bool
    typealias Reason = GuardPair.Fallback
    private let settings: UserDefaults
    typealias DispatchQuit = @MainActor @Sendable () -> Bool
    typealias Prepare = @Sendable (ControllerBinding, ControllerInstance) async -> DispatchQuit?
    private let request: Request?
    private let prepare: Prepare
    private var validation: Task<Void, Never>?
    private var validating: ControllerInstance?
    private var validationDeadline: Task<Void, Never>?
    var hasSavedRule: ((ControllerBinding) -> Bool)?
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
        var launch: Date?
        let reason: Reason
        var attempted: Bool { reason == .rejected || reason == .notConfirmed }
    }
    private var held: [Int32: Hold] = [:]

    let canQuit: Bool
    @Published private(set) var mode: GuardMode = .remind
    @Published private(set) var binding: ControllerBinding?
    @Published private(set) var prompt: Reason?
    @Published private(set) var attention: Reason?
    @Published private(set) var verifying = false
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
         prepare: @escaping Prepare = GuardModel.prepareQuit,
         request: Request? = nil) {
        self.settings = settings
        self.canQuit = canQuit
        self.request = request
        self.prepare = prepare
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
            if selected != binding {
                // Fresh, explicit consent for a different selection can resolve
                // an earlier mismatch. It never clears a dispatched attempt.
                held = held.filter { $0.value.attempted || $0.value.reason == .cooldown }
            }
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
    func revoke(persist: Bool = true) {
        mode = .remind
        binding = nil
        needsRebind = canQuit
        if persist {
            settings.set(GuardMode.remind.rawValue, forKey: modeKey)
            settings.removeObject(forKey: bindingKey)
            settings.set(needsRebind, forKey: rebindKey)
        }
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
            if awaiting != nil || verifying {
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
            if let validating {
                held[validating.processID] = Hold(launch: validating.launched, reason: .ambiguous)
                stopWaiting()
            }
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
        let reconciled = keys.map { $0.reconciling(priorKeys) }
        let changed = next != previousPlan || reconciled.contains(where: { $0.isNew })
        priorKeys = Set(reconciled.map(\.key))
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
                guard let pid = app.processID, let date = app.launchDate, let entry = held[pid] else { continue }
                if let known = entry.launch {
                    if date != known { held.removeValue(forKey: pid) }
                } else {
                    held[pid]?.launch = date
                }
            }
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
            if awaiting == instance || validating == instance { return }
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
            guard authorized(target) else {
                fallBackAfterRevocation()
                return
            }
            prompt = nil
            attention = nil
            if let request {
                // Injected test driver. Production always awaits a signed proof.
                finish(instance, accepted: request(target, instance))
            } else {
                verify(target, instance)
            }
        }
    }

    private func authorized(_ pair: ControllerBinding) -> Bool {
        guard canQuit, !isPaused, mode == .quit, binding == pair,
              settings.string(forKey: modeKey) == GuardMode.quit.rawValue,
              let data = settings.data(forKey: bindingKey), data.count <= 32768,
              let live = try? JSONDecoder().decode(ControllerBinding.self, from: data),
              live.valid, live == pair else { return false }
        return hasSavedRule?(pair) ?? (request != nil || !SkydiveQuit.available)
    }

    private func fallBackAfterRevocation() {
        revoke(persist: false)
        if overlap { show(.unverifiedChat) }
    }

    /// The controller cannot be quit until Security has verified both apps.
    /// Keep expensive signature work off the main run loop so that mode,
    /// sleep, permission and process changes can invalidate pending work.
    private nonisolated static func prepareQuit(_ target: ControllerBinding, _ instance: ControllerInstance)
        async -> DispatchQuit? {
        guard let proof = await Task.detached(priority: .userInitiated, operation: {
            SkydiveQuit.validateGuests(target, instance: instance)
        }).value else { return nil }
        return { @MainActor in SkydiveQuit.requestValidated(proof) }
    }

    private func verify(_ target: ControllerBinding, _ instance: ControllerInstance) {
        validating = instance
        verifying = true
        validation = Task { @MainActor [weak self, prepare] in
            let send = await prepare(target, instance)
            guard !Task.isCancelled, let self, self.validating == instance else { return }
            self.refresh?()
            guard !Task.isCancelled, self.validating == instance,
                  self.previousPlan == .quit(target, instance), !self.isPaused else { return }
            guard self.authorized(target) else {
                self.fallBackAfterRevocation()
                return
            }
            self.clearVerification()
            guard let send else {
                self.validationFailed(instance)
                return
            }
            self.finish(instance, accepted: send())
        }
        validationDeadline = Task { @MainActor [weak self, timeoutInterval] in
            do { try await Task.sleep(for: .seconds(timeoutInterval)) } catch { return }
            guard let self, self.validating == instance else { return }
            self.stopWaiting()
            self.validationFailed(instance)
        }
    }

    private func validationFailed(_ instance: ControllerInstance) {
        // No quit was sent. Rebinding a different, verified installation may
        // resolve a stale path without pretending a request was rejected.
        held[instance.processID] = Hold(launch: instance.launched, reason: .changed)
        log?(.bindingRejected)
        show(.changed)
    }

    private func clearVerification() {
        validationDeadline?.cancel()
        validationDeadline = nil
        validation = nil
        validating = nil
        if verifying { verifying = false }
    }

    private func finish(_ instance: ControllerInstance, accepted: Bool) {
        lastRequest = uptime()
        held[instance.processID] = Hold(launch: instance.launched, reason: accepted ? .notConfirmed : .rejected)
        guard accepted else {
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

    func preview() {
        guard prompt == nil, !requested, !verifying, !isPaused else { return }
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
        validation?.cancel()
        clearVerification()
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
