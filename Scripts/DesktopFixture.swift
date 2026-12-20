import AppKit
import IsolationCore
@testable import IsolationMenu

/// A standalone, non-shipping host for the real accessory app UI. It is
/// launched by Launch Services, since XCTest can keep test windows inactive.
@main
@MainActor
final class DesktopFixture: NSObject, NSApplicationDelegate {
    private var apps = [AppInfo(bundleID: "local.test.Desktop")]
    private let domain = "local.aim.WindowTest." + UUID().uuidString
    private var controller: MenuController?
    private let language = ProcessInfo.processInfo.environment["AIM_FIXTURE_LANGUAGE"] ?? ""

    static func main() {
        guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
              ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { exit(1) }
        let app = NSApplication.shared
        AppDelegate.useAccessoryPolicy()
        let delegate = DesktopFixture()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do {
                try await exercise()
                controller?.stop()
                UserDefaults(suiteName: domain)?.removePersistentDomain(forName: domain)
                NSApp.terminate(nil)
            } catch {
                NSLog("AIM visual fixture failed")
                exit(1)
            }
        }
    }

    private func exercise() async throws {
        guard let settings = UserDefaults(suiteName: domain) else { throw CocoaError(.executableLoad) }
        let model = DesktopModel(preferences: settings, readApps: { [weak self] in self?.apps ?? [] },
                                 playSound: {})
        let shell = MenuController(model: model)
        let english = language == "en"
        guard ["en", "zh-Hans"].contains(language),
              ManagerPage.rules.title == (english ? "Apps" : "应用"),
              model.panelTitle == (english ? "No overlap detected" : "未发现应用共存"),
              model.panelRows.first?.title == (english ? "WeChat" : "微信"),
              shell.item.button?.toolTip?.contains(english ? "Access is not blocked" : "无法强制隔离") == true else {
            NSLog("Unexpected display language in native fixture %@", Bundle.main.preferredLocalizations.joined(separator: ","))
            throw CocoaError(.executableLoad)
        }
        controller = shell
        NSApp.mainMenu = shell.applicationMenu()
        try await Task.sleep(for: .milliseconds(400))
        shell.togglePanel()
        try await Task.sleep(for: .milliseconds(350))
        guard let popover = shell.panel.contentViewController?.view.window, shell.panel.isShown else {
            throw CocoaError(.executableLoad)
        }
        try record(popover, "native-menu")
        apps += [
            AppInfo(bundleID: Policy.exampleID, name: english ? "WeChat" : "微信", isActive: true),
            AppInfo(bundleID: "local.example.Skydive", name: "SkydiveHelper")
        ]
        model.refresh()
        try await Task.sleep(for: .milliseconds(350))
        try record(popover, "native-alert")
        guard let reminder = shell.alerts?.panel, reminder.isVisible,
              reminder.title == (english ? "Skydive, don’t control WeChat" : "Skydive，请勿操作微信"),
              reminder.frame.height >= 165, reminder.styleMask.contains(.nonactivatingPanel)
        else { throw CocoaError(.executableLoad) }
        try record(reminder, "native-reminder")
        model.weChatGuard.dismiss()
        _ = model.addRule("local.example.Skydive", role: .observer)
        model.select(Policy.exampleID)
        shell.show(.rules)
        guard let window = shell.managerWindow else { throw CocoaError(.executableLoad) }
        window.appearance = NSAppearance(named: .aqua)
        try await capture(window, "native-rules")
        window.appearance = NSAppearance(named: .darkAqua)
        try await capture(window, "native-dark")
        window.appearance = NSAppearance(named: .aqua)
        let document = Data("local='fixture'".utf8)
        model.recordReview(ConfigurationCheck.assessment(document, policy: model.policy))
        shell.show(.export)
        try await capture(window, "native-config")
        let conflicting = Data("computer_use.macos.bundle_ids.'com.tencent.xinWeChat'='allow'".utf8)
        model.recordReview(ConfigurationCheck.assessment(conflicting, policy: model.policy))
        guard model.hasAllowedTarget,
              model.reviewLabel == (english ? "Unexpected allow" : "文件中有允许项") else {
            throw CocoaError(.executableLoad)
        }
        try await capture(window, "native-conflict")
        shell.show(.journal)
        try await capture(window, "native-log")
        shell.show(.preferences)
        try await capture(window, "native-general")
        guard shell.alerts?.panel == nil else { throw CocoaError(.executableLoad) }
        shell.open(.preflight)
        try await Task.sleep(for: .milliseconds(700))
        guard model.showPreflight, let checklist = window.attachedSheet, checklist.isVisible else {
            throw CocoaError(.executableLoad)
        }
        try record(checklist, "native-preflight")
        model.showPreflight = false
        try await Task.sleep(for: .milliseconds(500))
        guard window.attachedSheet == nil else { throw CocoaError(.executableLoad) }
        model.weChatGuard.setHostReminders(true)
        apps.removeAll { $0.bundleID == "local.example.Skydive" }
        apps.append(AppInfo(bundleID: "com.openai.chat", name: "ChatGPT"))
        model.refresh()
        try await Task.sleep(for: .milliseconds(400))
        guard let hostAlert = shell.alerts?.panel, hostAlert.isVisible, !hostAlert.isKeyWindow,
              hostAlert.frame.height >= 165, model.weChatGuard.prompt == .hostOnly, !model.weChatGuard.requested else {
            throw CocoaError(.executableLoad)
        }
        try record(hostAlert, "native-host")
        model.weChatGuard.dismiss()
        shell.show(.rules)
        model.query = "no-such-application"
        try await capture(window, "native-empty")
        guard NSApp.activationPolicy() == .accessory else { throw CocoaError(.executableLoad) }
        let result = "Native fixture \(language), isKeyWindow \(window.isKeyWindow), NSApp active \(NSApp.isActive), accessory policy verified\n"
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try result.write(to: root.appendingPathComponent("Artifacts/desktop-check-\(language).txt"),
                         atomically: true, encoding: .utf8)
    }

    private func capture(_ window: NSWindow, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(480))
        guard window.canBecomeKey, window.isVisible,
              window.toolbar?.selectedItemIdentifier?.rawValue == controller?.model.page.rawValue else {
            throw CocoaError(.executableLoad)
        }
        try record(window, name)
    }

    /// Use the host's own content view. The standalone app has no screen
    /// recording permission and must never request access to another window.
    private func record(_ window: NSWindow, _ name: String) throws {
        guard let view = window.contentView, view.bounds.width > 0, view.bounds.height > 0 else {
            throw CocoaError(.executableLoad)
        }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]), data.count > 2_000 else {
            throw CocoaError(.fileWriteUnknown)
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        try data.write(to: root.appendingPathComponent("Artifacts/Views/host-\(language)-\(name).png"))
    }
}
