import AppKit
import Combine
import IsolationCore

@MainActor
final class GuardModel: ObservableObject {
    typealias Request = @MainActor (ControllerBinding, ControllerInstance) -> Bool
    typealias Reason = GuardPair.Fallback
    private let settings: UserDefaults
    private let request: Request
    private var previousPlan = GuardPair.Plan.idle
    private var lastRequest: Date?
    private var awaiting: ControllerInstance?
    private var timeout: Task<Void, Never>?
    private let timeoutInterval: TimeInterval
    private let modeKey = "guard.mode.v1"
    private let bindingKey = "guard.selected-app.v1"

    let canQuit: Bool
    @Published private(set) var mode: GuardMode = .remind
    @Published private(set) var binding: ControllerBinding?
    @Published private(set) var prompt: Reason?
    /// Closing a warning only hides the panel. Keep the failure visible
    /// until the overlap, the selected action or the matching instance changes.
    @Published private(set) var attention: Reason?
    @Published private(set) var requested = false
    @Published private(set) var overlap = false
    var refresh: (() -> Void)?
    var log: ((IsolationCore.Event) -> Void)?

    init(settings: UserDefaults, canQuit: Bool = SkydiveQuit.available,
         timeoutInterval: TimeInterval = 5, request: @escaping Request = SkydiveQuit.request) {
        self.settings = settings
        self.canQuit = canQuit
        self.request = request
        self.timeoutInterval = timeoutInterval
        if canQuit, let data = settings.data(forKey: bindingKey),
           let selected = try? JSONDecoder().decode(ControllerBinding.self, from: data), selected.valid {
            binding = selected
        }
        let saved = GuardMode(rawValue: settings.string(forKey: modeKey) ?? "") ?? .remind
        mode = saved == .quit && binding == nil ? .remind : saved
    }

    /// Only a user-confirmed, validated selection can enable auto quit.
    func configure(_ next: GuardMode, selected: ControllerBinding? = nil) {
        if next == .quit {
            guard canQuit, let selected, selected.valid,
                  let data = try? JSONEncoder().encode(selected) else { return }
            settings.set(data, forKey: bindingKey)
            binding = selected
        } else {
            settings.removeObject(forKey: bindingKey)
            binding = nil
        }
        mode = next
        settings.set(next.rawValue, forKey: modeKey)
        resetEpisode()
        log?(.guardChanged)
        refresh?()
    }

    func update(_ apps: [AppInfo], policy: Policy, now: Date) {
        let pair = GuardPair(apps, policy: policy)
        if overlap != pair.overlap { overlap = pair.overlap }
        let next = pair.plan(mode: mode, binding: binding)
        if let awaiting, !apps.contains(where: { $0.processID == awaiting.processID && $0.launchDate == awaiting.launched }) {
            if !apps.isEmpty { log?(.controllerNoLongerListed) }
            stopWaiting()
        }
        guard next != previousPlan else { return }
        previousPlan = next
        stopWaiting()
        attention = nil
        switch next {
        case .idle:
            prompt = nil
        case .prompt(let reason):
            show(reason)
        case let .quit(target, instance):
            // Prevent a relaunch loop if a host repeatedly respawns a helper.
            if let lastRequest, now.timeIntervalSince(lastRequest) < 30 {
                show(.cooldown)
                return
            }
            lastRequest = now
            prompt = nil
            guard request(target, instance) else {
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
        guard prompt == nil, !requested else { return }
        prompt = .preview
    }

    func dismiss() { prompt = nil }

    private func show(_ reason: Reason) {
        if mode == .quit { attention = reason }
        prompt = reason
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
        attention = nil
        prompt = nil
    }
}
