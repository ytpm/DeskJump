import AppKit

/// A desktop as shown in DeskJump.
struct Desktop: Identifiable, Equatable {
    /// The number macOS uses for the desktop while it is running.
    let id: UInt64
    /// The key its name is saved under.
    let key: String
    /// Its position, counted across all screens.
    let number: Int
    /// The custom name, or nil if it has none.
    let customName: String?
    /// The screen it belongs to, as macOS identifies it.
    let displayID: String
    /// The screen's readable name.
    let displayName: String
    /// True when its screen is showing it now.
    let isVisible: Bool

    /// The name macOS would use.
    var defaultName: String { "Desktop \(number)" }
    /// The name to show.
    var name: String { customName ?? defaultName }
}

/// What Mission Control should show for one desktop.
struct DesktopLabel: Equatable {
    /// The custom name, or nil to keep Apple's label.
    let name: String?
    /// True when its screen is showing it now.
    let isVisible: Bool
}

/// Lists desktops, tracks the active one, and jumps between them.
final class DesktopService {
    /// The invisible window used to jump. macOS follows it to its desktop when it gets focus.
    private final class AnchorWindow: NSWindow {
        /// Lets a borderless window take focus, which is what triggers the jump.
        override var canBecomeKey: Bool { true }
    }

    /// Longest time to wait for macOS to finish a jump.
    private static let jumpTimeout: Duration = .seconds(2)
    /// How often to check whether a jump finished.
    private static let pollInterval: Duration = .milliseconds(20)
    /// Time for the new desktop's app to take focus before the anchor is removed.
    private static let handOffDelay: Duration = .milliseconds(400)

    /// Called whenever the active desktop may have changed.
    var onChange: (() -> Void)?

    /// Saved desktop names.
    private let names: DesktopNameStore
    /// The window holding the last jump in place.
    private var anchor: NSWindow?
    /// The jump in progress, if any.
    private var jumpTask: Task<Void, Never>?
    /// Reports clicks in other apps, which can move focus to another screen.
    private var clickMonitor: Any?

    /// Creates the service and starts watching for changes.
    init(names: DesktopNameStore) {
        self.names = names
        observeChanges()
        Log.desktops.info("Desktop service ready")
    }

    /// Every desktop on every screen, in Mission Control order. Full-screen apps are left out.
    func desktops() -> [Desktop] {
        var number = 0
        let result = displaysInMissionControlOrder().flatMap { display in
            let displayName = screen(forDisplayID: display.id)?.localizedName ?? "Screen"
            return display.spaces.filter(\.isDesktop).map { space in
                number += 1
                let key = Self.key(for: space)
                return Desktop(
                    id: space.id,
                    key: key,
                    number: number,
                    customName: names.name(forKey: key),
                    displayID: display.id,
                    displayName: displayName,
                    isVisible: space.id == display.currentSpaceID
                )
            }
        }
        Log.desktops.debug("Listed \(result.count) desktops")
        return result
    }

    /// Screens in the order Mission Control counts them, so "Desktop 3" means the same in both.
    /// Mission Control follows the system's screen order, which differs from the window server's.
    private func displaysInMissionControlOrder() -> [WindowServer.Display] {
        let screenIDs = NSScreen.screens.compactMap(\.displayUUID)
        let sorted = WindowServer.displays().sorted {
            (screenIDs.firstIndex(of: $0.id) ?? .max) < (screenIDs.firstIndex(of: $1.id) ?? .max)
        }
        Log.desktops.debug("Screen order: \(sorted.map(\.id), privacy: .public)")
        return sorted
    }

    /// Labels for everything Mission Control lists on a screen. Full-screen apps are included without a name.
    func labels(onDisplay displayID: String) -> [DesktopLabel] {
        // "Main" is used when "Displays have separate Spaces" is off.
        guard let display = WindowServer.displays().first(where: { $0.id == displayID || $0.id == "Main" }) else {
            Log.desktops.error("No desktops found for \(displayID, privacy: .public)")
            return []
        }
        let labels = display.spaces.map { space in
            DesktopLabel(
                name: space.isDesktop ? names.name(forKey: Self.key(for: space)) : nil,
                isVisible: space.id == display.currentSpaceID
            )
        }
        Log.desktops.debug("Prepared \(labels.count) labels")
        return labels
    }

    /// The key a desktop's name is saved under.
    private static func key(for space: WindowServer.Space) -> String {
        let key = space.uuid.isEmpty ? "space-\(space.id)" : space.uuid
        Log.desktops.debug("Desktop key \(key, privacy: .public)")
        return key
    }

    /// The desktop that has keyboard focus, or nil when a full-screen app has it.
    func activeDesktop() -> Desktop? {
        let activeID = WindowServer.activeSpaceID
        let desktop = desktops().first { $0.id == activeID }
        Log.desktops.debug("Active desktop number: \(desktop?.number ?? 0)")
        return desktop
    }

    /// Renames a desktop. An empty name goes back to the default one.
    func rename(_ desktop: Desktop, to name: String) {
        Log.desktops.info("Renaming desktop \(desktop.number)")
        names.setName(name, forKey: desktop.key)
        onChange?()
    }

    /// Jumps to the desktop with this number, or beeps if there is none.
    func jump(toNumber number: Int) {
        // Looked up on every press, because desktops can be added, removed or reordered at any time.
        guard let desktop = desktops().first(where: { $0.number == number }) else {
            Log.desktops.info("There is no desktop \(number) to jump to")
            NSSound.beep()
            return
        }
        jump(to: desktop)
    }

    /// Jumps to a desktop and focuses its front window.
    func jump(to desktop: Desktop) {
        Log.desktops.info("Jump to desktop \(desktop.number) requested")
        guard let screen = screen(forDisplayID: desktop.displayID) else {
            Log.desktops.error("Jump cancelled: the screen for desktop \(desktop.number) is not connected")
            NSSound.beep()
            return
        }
        jumpTask?.cancel()

        let previousAnchor = anchor
        let newAnchor = makeAnchor(on: screen)
        anchor = newAnchor
        newAnchor.orderFrontRegardless()
        WindowServer.move(windowNumber: newAnchor.windowNumber, toSpace: desktop.id)

        // The older call is used on purpose: `activate()` may be refused while another app is active.
        NSApp.activate(ignoringOtherApps: true)
        newAnchor.makeKeyAndOrderFront(nil)
        previousAnchor?.orderOut(nil)

        jumpTask = Task { await finishJump(to: desktop, on: screen, anchor: newAnchor) }
    }

    /// Waits for macOS to arrive, then gives focus to the front window there.
    private func finishJump(to desktop: Desktop, on screen: NSScreen, anchor: NSWindow) async {
        let start = ContinuousClock.now
        while !Task.isCancelled, !isVisible(desktop) {
            guard ContinuousClock.now - start < Self.jumpTimeout else {
                Log.desktops.error("Jump to desktop \(desktop.number) timed out")
                NSSound.beep()
                return
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
        // Also covers a desktop that was already showing, where the loop never runs.
        guard !Task.isCancelled else {
            Log.desktops.info("Jump to desktop \(desktop.number) was replaced by a newer one")
            return
        }
        Log.desktops.info("Arrived at desktop \(desktop.number) after \(String(describing: ContinuousClock.now - start), privacy: .public)")
        onChange?()

        // With nothing to focus, the anchor stays. Removing it would send macOS back to the last desktop.
        guard let window = frontWindow(onSpace: desktop.id, screen: screen),
              let app = NSRunningApplication(processIdentifier: window.pid)
        else {
            Log.desktops.info("Desktop \(desktop.number) is empty, keeping focus there")
            return
        }
        WindowMover.raise(window)
        NSApp.yieldActivation(to: app)
        let accepted = app.activate(from: .current)
        Log.desktops.info("Gave focus to \(app.bundleIdentifier ?? "unknown app", privacy: .public), accepted: \(accepted)")

        try? await Task.sleep(for: Self.handOffDelay)
        guard !Task.isCancelled, !NSApp.isActive else {
            Log.desktops.info("Keeping the anchor because focus did not move or a new jump started")
            return
        }
        anchor.orderOut(nil)
        onChange?()
    }

    /// True when the desktop is showing on its screen.
    private func isVisible(_ desktop: Desktop) -> Bool {
        let visible = WindowServer.displays().contains { $0.currentSpaceID == desktop.id }
        Log.desktops.debug("Desktop \(desktop.number) visible: \(visible)")
        return visible
    }

    /// Makes a one-point, nearly invisible window in the middle of a screen.
    private func makeAnchor(on screen: NSScreen) -> NSWindow {
        Log.desktops.debug("Creating an anchor window")
        let frame = NSRect(x: screen.frame.midX, y: screen.frame.midY, width: 1, height: 1)
        let window = AnchorWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.managed, .ignoresCycle]
        return window
    }

    /// The front normal window on a space, or nil if it has none.
    private func frontWindow(onSpace spaceID: UInt64, screen: NSScreen) -> WindowMover.WindowInfo? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let screenBounds = screen.topLeftFrame
        let window = WindowMover.onScreenWindows().first {
            $0.pid != ownPID
                && screenBounds.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
                && WindowServer.spaces(ofWindow: $0.number).contains(spaceID)
        }
        Log.desktops.debug("Front window on space \(spaceID): \(window?.number ?? 0)")
        return window
    }

    /// Finds the connected screen that matches a macOS screen identifier.
    private func screen(forDisplayID displayID: String) -> NSScreen? {
        // "Main" is used when "Displays have separate Spaces" is off.
        let match = displayID == "Main" ? NSScreen.screens.first : NSScreen.screens.first { $0.displayUUID == displayID }
        if match == nil { Log.desktops.error("No connected screen matches \(displayID, privacy: .public)") }
        return match
    }

    /// Watches for everything that can change the active desktop.
    private func observeChanges() {
        Log.desktops.debug("Watching for desktop changes")
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(desktopMayHaveChanged), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(desktopMayHaveChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        // Clicking another window of the same app on a second screen sends no notification.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            self?.desktopMayHaveChanged()
        }
    }

    /// Passes a change on to whoever is listening.
    @objc private func desktopMayHaveChanged() {
        Log.desktops.debug("The active desktop may have changed")
        onChange?()
    }
}
