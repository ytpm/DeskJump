import AppKit
import SwiftUI

/// A panel that takes typing without making DeskJump the active app, so the user's window keeps its place.
/// It closes on Escape or when it loses focus.
final class FloatingPanel: NSPanel, NSWindowDelegate {
    /// How far down the screen the panel sits, as a share of the screen's height.
    private static let topOffset: CGFloat = 0.2

    /// Lets a borderless panel accept typing.
    override var canBecomeKey: Bool { true }

    /// Creates a panel around a SwiftUI view.
    init(content: some View) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: content)
        contentView = host
        setContentSize(host.fittingSize)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false  // The view draws its own.
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        delegate = self
        Log.ui.debug("Panel created")
    }

    /// Shows the panel near the top of the screen that has keyboard focus.
    func present() {
        guard let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else {
            Log.ui.error("No screen to show the panel on")
            return
        }
        let top = area.maxY - area.height * Self.topOffset
        setFrameTopLeftPoint(NSPoint(x: area.midX - frame.width / 2, y: top))
        makeKeyAndOrderFront(nil)
        Log.ui.info("Panel shown at \(self.frame.debugDescription, privacy: .public)")
    }

    /// Closes on Escape.
    override func cancelOperation(_ sender: Any?) {
        Log.ui.debug("Panel cancelled")
        close()
    }

    /// Closes when the user clicks somewhere else.
    func windowDidResignKey(_ notification: Notification) {
        Log.ui.debug("Panel lost focus")
        close()
    }
}
