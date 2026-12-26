import AppKit

/// The menu bar item: shows the current desktop's name and lists the rest.
final class MenuBarController: NSObject, NSMenuDelegate {
    /// What the menu can ask the app to do.
    struct Actions {
        /// Jump to a desktop.
        let jump: (Desktop) -> Void
        /// Rename a desktop.
        let rename: (Desktop) -> Void
        /// Open the quick switcher.
        let openSwitcher: () -> Void
        /// Open the window grid.
        let openGrid: () -> Void
    }

    /// Longest name shown in the menu bar, so it does not push other items out.
    private static let maxTitleLength = 24

    /// The item in the menu bar.
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    /// Lists desktops and the active one.
    private let desktops: DesktopService
    /// What the menu can ask the app to do.
    private let actions: Actions
    /// Shortcuts that registered. Only these are shown in the menu.
    private let availableShortcuts: Set<String>

    /// Creates the menu bar item.
    init(desktops: DesktopService, availableShortcuts: Set<String>, actions: Actions) {
        self.desktops = desktops
        self.availableShortcuts = availableShortcuts
        self.actions = actions
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.image = NSImage(
            systemSymbolName: "rectangle.on.rectangle",
            accessibilityDescription: "DeskJump"
        )
        statusItem.button?.imagePosition = .imageLeading
        refreshTitle()
        Log.ui.info("Menu bar item ready")
    }

    /// Updates the name in the menu bar.
    func refreshTitle() {
        let name = desktops.activeDesktop()?.name ?? "Full screen"
        let title = name.count > Self.maxTitleLength ? "\(name.prefix(Self.maxTitleLength - 1))…" : name
        guard statusItem.button?.title != title else { return }
        statusItem.button?.title = title
        Log.ui.debug("Menu bar title updated")
    }

    /// Rebuilds the menu each time it opens, so it always matches the real desktops.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let all = desktops.desktops()
        Log.ui.debug("Building the menu with \(all.count) desktops")
        menu.removeAllItems()

        var lastDisplayID: String?
        for desktop in all {
            if desktop.displayID != lastDisplayID {
                menu.addItem(.sectionHeader(title: desktop.displayName))
                lastDisplayID = desktop.displayID
            }
            let shortcut = Shortcut.desktop(desktop.number)
            let item = makeItem(desktop.name, shortcut: shortcut) { [actions] in actions.jump(desktop) }
            item.state = desktop.isVisible ? .on : .off
            menu.addItem(item)
        }
        if all.isEmpty {
            menu.addItem(.sectionHeader(title: "Could not read your desktops"))
        }

        menu.addItem(.separator())
        menu.addItem(makeItem("Jump to Desktop…", shortcut: .jump, action: actions.openSwitcher))
        menu.addItem(makeItem("Place Window on Grid…", shortcut: .grid, action: actions.openGrid))

        let renameMenu = NSMenu()
        for desktop in all {
            renameMenu.addItem(makeItem("\(desktop.name)…") { [actions] in actions.rename(desktop) })
        }
        let rename = NSMenuItem(title: "Rename", action: nil, keyEquivalent: "")
        rename.submenu = renameMenu
        menu.addItem(rename)

        if !WindowMover.isAllowed {
            menu.addItem(makeItem("Show Names in Mission Control…") { WindowMover.requestPermission() })
        }

        menu.addItem(.separator())
        menu.addItem(makeItem("Quit DeskJump") { NSApp.terminate(nil) })
    }

    /// Makes a menu item that runs a closure, and shows its shortcut if macOS accepted it.
    private func makeItem(_ title: String, shortcut: Shortcut? = nil, action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(runItem), keyEquivalent: "")
        item.target = self
        item.representedObject = MenuAction(run: action)
        if let shortcut, availableShortcuts.contains(shortcut.letter) {
            item.keyEquivalent = shortcut.letter
            item.keyEquivalentModifierMask = Shortcut.menuModifiers
        }
        Log.ui.debug("Added a menu item")
        return item
    }

    /// Runs the chosen item's action.
    @objc private func runItem(_ sender: NSMenuItem) {
        Log.ui.info("Menu item chosen")
        (sender.representedObject as? MenuAction)?.run()
    }
}

/// Holds what a menu item does, so it can be attached to the item.
private final class MenuAction {
    /// What to run when the item is chosen.
    let run: () -> Void

    /// Wraps a closure.
    init(run: @escaping () -> Void) {
        self.run = run
        Log.ui.debug("Menu action created")
    }
}
