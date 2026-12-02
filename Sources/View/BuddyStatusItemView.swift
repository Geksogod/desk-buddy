import AppKit

/// Menu-bar icon with the same menu as the buddy. It is the way back when the buddy is hidden.
@MainActor
final class BuddyStatusItemView: NSObject, BuddyMenuHosting, NSMenuDelegate {
    var menuProvider: (() -> [BuddyMenuEntry])?
    var onCommand: ((String, Int) -> Void)?

    private let _menuRenderer: BuddyMenuRenderer
    private let _item: NSStatusItem

    init(menuRenderer: BuddyMenuRenderer) {
        _menuRenderer = menuRenderer
        _item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        let image = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: "Desk Buddy")
        image?.isTemplate = true
        _item.button?.image = image
        _item.button?.toolTip = "Desk Buddy"
        let menu = NSMenu()
        menu.delegate = self
        _item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        _menuRenderer.fill(menu, with: menuProvider?() ?? []) { [weak self] command, value in
            self?.onCommand?(command, value)
        }
    }
}
