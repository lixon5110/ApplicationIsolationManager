import AppKit
import Combine

/// The window server draws the macOS 26 preference toolbar, including glass,
/// selection, inactive-window styling and the user's accessibility settings.
@MainActor
final class PageToolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "AIM.Management")
    private let model: DesktopModel
    private var selection: AnyCancellable?

    init(window: NSWindow, model: DesktopModel) {
        self.model = model
        super.init()
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
        window.toolbarStyle = .preference
        window.titleVisibility = .hidden
        window.toolbar = toolbar
        select(model.page)
        selection = model.$page.removeDuplicates().sink { [weak self] page in
            self?.select(page)
        }
    }

    private func select(_ page: ManagerPage) {
        toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(page.rawValue)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let page = ManagerPage(rawValue: identifier.rawValue) else { return nil }
        let result = NSToolbarItem(itemIdentifier: identifier)
        result.label = page.title
        result.paletteLabel = page.title
        result.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.title)
        result.toolTip = page.title
        result.target = self
        result.action = #selector(choose(_:))
        return result
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        ManagerPage.allCases.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + toolbarSelectableItemIdentifiers(toolbar) + [.flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    @objc private func choose(_ sender: NSToolbarItem) {
        guard let page = ManagerPage(rawValue: sender.itemIdentifier.rawValue) else { return }
        if !model.navigate(.page(page)) { select(model.page) }
    }
}
