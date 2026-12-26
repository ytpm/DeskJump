import AppKit

/// Starts DeskJump and connects its parts.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Lists, names and switches desktops.
    private let desktops = DesktopService(names: DesktopNameStore())
    /// The window grid.
    private let grid = GridOverlayController()
    /// Names shown in Mission Control. Set once the app has launched.
    private var missionControlLabels: MissionControlLabels?
    /// The menu bar item. Set once the app has launched.
    private var menuBar: MenuBarController?
    /// The open switcher or rename panel, if any.
    private var panel: FloatingPanel?

    /// Runs the app without a Dock icon.
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        Log.app.info("DeskJump starting")
        // NSApplication does not keep its delegate alive, so it is held until the app quits.
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Sets up the shortcuts and the menu bar item.
    func applicationDidFinishLaunching(_ notification: Notification) {
        var available: Set<String> = []
        if HotKeyCenter.shared.register(.jump, action: { [weak self] in self?.toggleSwitcher() }) {
            available.insert(Shortcut.jump.letter)
        }
        if HotKeyCenter.shared.register(.grid, action: { [weak self] in self?.grid.toggle() }) {
            available.insert(Shortcut.grid.letter)
        }
        for (index, shortcut) in Shortcut.desktops.enumerated() {
            if HotKeyCenter.shared.register(shortcut, action: { [weak self] in self?.desktops.jump(toNumber: index + 1) }) {
                available.insert(shortcut.letter)
            }
        }
        let menuBar = MenuBarController(
            desktops: desktops,
            availableShortcuts: available,
            actions: .init(
                jump: { [weak self] in self?.desktops.jump(to: $0) },
                rename: { [weak self] in self?.showRename(for: $0) },
                openSwitcher: { [weak self] in self?.toggleSwitcher() },
                openGrid: { [weak self] in self?.grid.toggle() }
            )
        )
        desktops.onChange = { [weak menuBar] in menuBar?.refreshTitle() }
        self.menuBar = menuBar
        missionControlLabels = MissionControlLabels(desktops: desktops)
        Log.app.info("DeskJump ready")
    }

    /// Opens the quick switcher, or closes it if it is open.
    private func toggleSwitcher() {
        if let panel, panel.isVisible {
            Log.ui.info("Closing the open panel")
            panel.close()
            return
        }
        let view = SwitcherView(model: SwitcherModel(desktops: desktops.desktops())) { [weak self] desktop in
            self?.panel?.close()
            self?.desktops.jump(to: desktop)
        }
        show(FloatingPanel(content: view))
    }

    /// Asks for a new name for a desktop.
    private func showRename(for desktop: Desktop) {
        let view = RenameView(
            desktop: desktop,
            onSave: { [weak self] name in
                self?.desktops.rename(desktop, to: name)
                self?.panel?.close()
            },
            onCancel: { [weak self] in self?.panel?.close() }
        )
        show(FloatingPanel(content: view))
    }

    /// Shows a panel in place of the last one.
    private func show(_ newPanel: FloatingPanel) {
        Log.ui.debug("Showing a panel")
        panel?.close()
        panel = newPanel
        newPanel.present()
    }
}
