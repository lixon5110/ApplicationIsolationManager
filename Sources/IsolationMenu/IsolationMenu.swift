import AppKit
import Combine
import SwiftUI

@main
enum IsolationMenu {
    @MainActor static func main() {
        let app = NSApplication.shared
        // LSUIElement keeps the packaged app out of the Dock before Swift runs.
        // This also covers a developer launch directly from SwiftPM.
        AppDelegate.useAccessoryPolicy()
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MenuController?
    private var owner: InstanceLease?

    static func useAccessoryPolicy() {
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.useAccessoryPolicy()
        if SkydiveQuit.available {
            do {
                owner = try InstanceLease()
            } catch InstanceLease.Failure.busy {
                NSApp.terminate(nil)
                return
            } catch {
                // Failure to establish single ownership disables quit actions.
                owner = nil
            }
        }
        let guardModel = GuardModel(settings: .standard, canQuit: SkydiveQuit.available && owner != nil)
        let controller = MenuController(model: DesktopModel(guardController: guardModel))
        self.controller = controller
        NSApp.mainMenu = controller.applicationMenu()
        if CommandLine.arguments.contains("--settings") { controller.show(.preferences) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Useful on small displays if the menu extra has been pushed behind the notch.
        controller?.show(.rules)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
    }
}

/// AppKit owns the menu item and windows. Both surfaces share a single SwiftUI model.
@MainActor
final class MenuController: NSObject {
    let model: DesktopModel
    let item: NSStatusItem
    let panel = NSPopover()
    private(set) var managerWindow: NSWindow?
    private(set) var pageToolbar: PageToolbar?
    private(set) var alerts: GuardAlerts?
    private var subscription: AnyCancellable?
    private var displayedItem: (state: MenuStatus, text: Bool)?

    init(model: DesktopModel) {
        self.model = model
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        alerts = GuardAlerts(model: model) { [weak self] in self?.show(.preferences) }
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imageScaling = .scaleProportionallyDown
            button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize + 1, weight: .medium)
        }
        updateItem()
        panel.behavior = .transient
        panel.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let quickPanel = QuickPanel(model: model) { [weak self] destination in
            self?.open(destination)
        }
        .modifier(AIMAppearance(model: model))
        .onGeometryChange(for: CGSize.self) { proxy in proxy.size } action: { [weak self] size in
            self?.sizePanel(to: size)
        }
        let hosting = NSHostingController(rootView: quickPanel)
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentViewController = hosting
        sizePanel(to: hosting.view.fittingSize)
        // Updating on the next run loop reads the new published values, not the old ones.
        subscription = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateItem()
        }
    }

    func updateItem() {
        guard let button = item.button else { return }
        let state = model.status
        if displayedItem?.state == state, displayedItem?.text == model.showStatusText { return }
        displayedItem = (state, model.showStatusText)
        let description = String(localized: "应用状态，\(state.headline)。无法强制隔离。")
        let icon = NSImage(systemSymbolName: state.symbol, accessibilityDescription: nil)
        icon?.isTemplate = true
        button.image = icon
        button.imagePosition = model.showStatusText ? .imageLeading : .imageOnly
        button.title = model.showStatusText ? " " + state.short : ""
        button.toolTip = description
        button.setAccessibilityLabel(description)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            panel.performClose(nil)
            let menu = shortcutMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -2), in: sender)
        } else {
            togglePanel()
        }
    }

    private func sizePanel(to size: NSSize) {
        // A new hosting controller can report zero before its first layout.
        // Keep a concrete width and let the view's fixed vertical size drive height.
        guard size.height.isFinite, size.height > 0 else { return }
        let measured = NSSize(width: QuickPanel.width, height: ceil(size.height))
        if panel.contentSize != measured { panel.contentSize = measured }
    }

    func togglePanel() {
        if panel.isShown { panel.performClose(nil); return }
        guard let button = item.button else { return }
        model.refresh()
        panel.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let view = panel.contentViewController?.view { sizePanel(to: view.fittingSize) }
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func show(_ page: ManagerPage) { open(.page(page)) }

    func open(_ destination: MenuLink) {
        panel.performClose(nil)
        AppDelegate.useAccessoryPolicy()
        if let sheet = managerWindow?.attachedSheet {
            NSApp.activate()
            managerWindow?.makeKeyAndOrderFront(nil)
            sheet.makeKeyAndOrderFront(nil)
            return
        }
        model.refresh()
        let window: NSWindow
        if let existing = managerWindow {
            window = existing
        } else {
            let hosting = NSHostingController(rootView: ManagerView(model: model).modifier(AIMAppearance(model: model)))
            window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable, .resizable]
            window.title = String(localized: "Skydive 微信守护")
            pageToolbar = PageToolbar(window: window, model: model)
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.setContentSize(ManagerView.initialSize)
            window.contentMinSize = ManagerView.minimumSize
            window.center()
            managerWindow = window
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        model.navigate(destination)
    }

    /// An accessory app has no visible menu bar of its own. Standard responder
    /// actions let text fields and sheets handle Command shortcuts locally.
    func applicationMenu() -> NSMenu {
        let root = NSMenu()
        let application = NSMenu(title: String(localized: "Skydive 微信守护"))
        root.addItem(withTitle: application.title, action: nil, keyEquivalent: "").submenu = application
        application.addItem(withTitle: String(localized: "偏好设置…"), action: #selector(options), keyEquivalent: ",").target = self
        application.addItem(withTitle: String(localized: "关闭窗口"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        application.addItem(withTitle: String(localized: "退出守护工具"), action: #selector(quit), keyEquivalent: "q").target = self
        let edit = NSMenu(title: String(localized: "编辑"))
        root.addItem(withTitle: edit.title, action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: String(localized: "撤销"), action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: String(localized: "重做"), action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.shift, .command]
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let navigation = NSMenu(title: String(localized: "显示"))
        root.addItem(withTitle: navigation.title, action: nil, keyEquivalent: "").submenu = navigation
        for (index, page) in ManagerPage.allCases.enumerated() {
            let item = navigation.addItem(withTitle: page.title, action: #selector(selectPage(_:)),
                                          keyEquivalent: String(index + 1))
            item.tag = index
            item.target = self
        }
        navigation.addItem(.separator())
        navigation.addItem(withTitle: String(localized: "查找应用…"), action: #selector(findApp), keyEquivalent: "f").target = self
        return root
    }

    func shortcutMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ selector: Selector, enabled: Bool = true) {
            let action = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            action.target = self
            action.isEnabled = enabled
            menu.addItem(action)
        }
        menu.autoenablesItems = false
        add(String(localized: "应用名单…"), #selector(rules))
        add(String(localized: "核对配置…"), #selector(configuration))
        add(String(localized: "事件日志…"), #selector(logs))
        add(String(localized: "偏好设置…"), #selector(options))
        menu.addItem(.separator())
        add(model.maskNames ? String(localized: "显示面板名称") : String(localized: "遮挡面板名称"), #selector(toggleMask))
        add(model.showStatusText ? String(localized: "菜单栏只显示图标") : String(localized: "菜单栏显示简短状态"), #selector(toggleText))
        menu.addItem(.separator())
        add(String(localized: "退出守护工具"), #selector(quit))
        return menu
    }

    @objc private func findApp() {
        guard managerWindow?.attachedSheet == nil, model.draft == nil else { return }
        show(.rules)
        DispatchQueue.main.async { [weak self] in self?.model.findRevision += 1 }
    }

    @objc private func selectPage(_ sender: NSMenuItem) {
        if ManagerPage.allCases.indices.contains(sender.tag) { show(ManagerPage.allCases[sender.tag]) }
    }

    @objc private func rules() { show(.rules) }
    @objc private func configuration() { show(.export) }
    @objc private func logs() { show(.journal) }
    @objc private func options() { show(.preferences) }
    @objc private func toggleMask() { model.setMaskNames(!model.maskNames) }
    @objc private func toggleText() { model.setStatusText(!model.showStatusText) }
    @objc private func quit() { NSApp.terminate(nil) }

    func stop() {
        alerts?.stop()
        alerts = nil
        subscription?.cancel()
        panel.close()
        managerWindow?.close()
        NSStatusBar.system.removeStatusItem(item)
    }
}
