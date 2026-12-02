import AppKit

/// Turns menu entries into an NSMenu and reports the picked command.
@MainActor
final class BuddyMenuRenderer: NSObject {
    private var _onPick: ((String, Int) -> Void)?

    func menu(for entries: [BuddyMenuEntry], onPick: @escaping (String, Int) -> Void) -> NSMenu {
        let menu = NSMenu()
        fill(menu, with: entries, onPick: onPick)
        return menu
    }

    func fill(_ menu: NSMenu, with entries: [BuddyMenuEntry], onPick: @escaping (String, Int) -> Void) {
        _onPick = onPick
        menu.removeAllItems()
        menu.autoenablesItems = false
        for entry in entries { menu.addItem(item(for: entry)) }
    }

    private func item(for entry: BuddyMenuEntry) -> NSMenuItem {
        if entry.isSeparator { return .separator() }
        let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
        if entry.children.isEmpty {
            item.target = self
            item.action = #selector(picked(_:))
            item.representedObject = [entry.command, entry.value] as [Any]
            item.state = entry.isChecked ? .on : .off
        } else {
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            for child in entry.children { submenu.addItem(self.item(for: child)) }
            item.submenu = submenu
        }
        return item
    }

    @objc private func picked(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? [Any],
              let command = payload.first as? String,
              let value = payload.last as? Int else { return }
        _onPick?(command, value)
    }
}
