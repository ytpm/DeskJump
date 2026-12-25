import AppKit

/// The grid that windows snap to.
struct WindowGrid {
    /// Six columns, because six divides into both halves and thirds.
    static let columns = 6
    /// Four rows, which divide into halves and quarters.
    static let rows = 4

    /// One square of the grid. Row 0 is at the bottom, as in AppKit.
    struct Cell: Equatable {
        /// Position from the left.
        let column: Int
        /// Position from the bottom.
        let row: Int
    }

    /// The cell under a point, limited to the grid so a drag can go past the edge.
    static func cell(at point: CGPoint, in bounds: CGRect) -> Cell {
        let column = Int((point.x - bounds.minX) / bounds.width * CGFloat(columns))
        let row = Int((point.y - bounds.minY) / bounds.height * CGFloat(rows))
        let cell = Cell(column: min(max(column, 0), columns - 1), row: min(max(row, 0), rows - 1))
        Log.windows.debug("Grid cell \(cell.column),\(cell.row)")
        return cell
    }

    /// The area covered by a drag between two cells, rounded to whole points so neighbors line up.
    static func frame(from first: Cell, to second: Cell, in bounds: CGRect) -> CGRect {
        let left = edge(min(first.column, second.column), of: columns, start: bounds.minX, length: bounds.width)
        let right = edge(max(first.column, second.column) + 1, of: columns, start: bounds.minX, length: bounds.width)
        let bottom = edge(min(first.row, second.row), of: rows, start: bounds.minY, length: bounds.height)
        let top = edge(max(first.row, second.row) + 1, of: rows, start: bounds.minY, length: bounds.height)
        let frame = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
        Log.windows.debug("Grid area \(frame.debugDescription, privacy: .public)")
        return frame
    }

    /// The position of one grid line. Called for every line drawn, so it does not log.
    static func edge(_ index: Int, of count: Int, start: CGFloat, length: CGFloat) -> CGFloat {
        (start + length * CGFloat(index) / CGFloat(count)).rounded()
    }
}

/// Shows the grid on every screen and moves the chosen window to the cells the user drags across.
final class GridOverlayController {
    /// One panel per screen, empty while the grid is hidden.
    private var panels: [GridPanel] = []

    /// Shows the grid for the window the user is working in, or hides it if it is already open.
    func toggle() {
        guard panels.isEmpty else {
            Log.windows.info("Grid closed by its shortcut")
            hide()
            return
        }
        guard WindowMover.isAllowed else {
            WindowMover.requestPermission()
            return
        }
        guard let target = WindowMover.focusedWindow() else {
            NSSound.beep()
            return
        }
        let mainScreen = NSScreen.main
        panels = NSScreen.screens.map { screen in
            GridPanel(
                screen: screen,
                title: target.title,
                takesKeyboard: screen == mainScreen,
                onPick: { [weak self] frame in self?.place(target, in: frame) },
                onCancel: { [weak self] in self?.hide() }
            )
        }
        for panel in panels { panel.orderFrontRegardless() }
        panels.first(where: \.canBecomeKey)?.makeKey()
        Log.windows.info("Grid shown on \(self.panels.count) screens")
    }

    /// Moves the window, then hides the grid.
    private func place(_ target: WindowMover.Target, in frame: CGRect) {
        hide()
        Task {
            if await !WindowMover.move(target, to: NSScreen.toTopLeft(frame)) {
                Log.windows.error("The app refused to move its window")
                NSSound.beep()
            }
        }
    }

    /// Hides the grid on every screen.
    private func hide() {
        // Cleared first, because closing a panel makes it lose focus, which calls this again.
        let closing = panels
        panels = []
        for panel in closing { panel.close() }
        Log.windows.debug("Grid hidden, closed \(closing.count) panels")
    }
}

/// The grid on one screen.
private final class GridPanel: NSPanel, NSWindowDelegate {
    /// True for the one panel that listens for Escape.
    private let takesKeyboard: Bool
    /// Called when the grid should close.
    private let onCancel: () -> Void

    /// Only one panel takes focus, so clicking the grid on another screen does not close it.
    override var canBecomeKey: Bool { takesKeyboard }

    /// Creates a grid that covers a screen, without the menu bar and Dock.
    init(
        screen: NSScreen,
        title: String,
        takesKeyboard: Bool,
        onPick: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.takesKeyboard = takesKeyboard
        self.onCancel = onCancel
        let area = screen.visibleFrame
        super.init(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        contentView = GridView(title: title) { local in onPick(local.offsetBy(dx: area.minX, dy: area.minY)) }
        setFrame(area, display: false)
        delegate = self
        Log.windows.debug("Grid panel created for \(screen.localizedName, privacy: .public)")
    }

    /// Closes the grid on Escape.
    override func cancelOperation(_ sender: Any?) {
        Log.windows.info("Grid cancelled")
        onCancel()
    }

    /// Closes the grid when the user switches to something else.
    func windowDidResignKey(_ notification: Notification) {
        Log.windows.debug("Grid lost focus")
        onCancel()
    }
}

/// Draws the grid and tracks the drag.
private final class GridView: NSView {
    /// The window being placed.
    private let title: String
    /// Called with the chosen area, in this view's coordinates.
    private let onPick: (CGRect) -> Void
    /// Where the drag started, or nil when not dragging.
    private var dragStart: WindowGrid.Cell?
    /// The cell under the pointer.
    private var current: WindowGrid.Cell?

    /// Creates the grid for one window.
    init(title: String, onPick: @escaping (CGRect) -> Void) {
        self.title = title
        self.onPick = onPick
        super.init(frame: .zero)
        let options: NSTrackingArea.Options = [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
        Log.windows.debug("Grid view created")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("GridView is only created in code") }

    /// Lets the first click start a drag, even on a screen without focus.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The pointer handlers below run many times a second, so only the start and end of a drag are logged.

    /// Highlights the cell under the pointer.
    override func mouseMoved(with event: NSEvent) { track(event) }

    /// Clears the highlight when the pointer leaves for another screen.
    override func mouseExited(with event: NSEvent) {
        guard dragStart == nil else { return }
        current = nil
        needsDisplay = true
    }

    /// Starts choosing an area.
    override func mouseDown(with event: NSEvent) {
        track(event)
        dragStart = current
        Log.windows.debug("Grid drag started")
    }

    /// Grows the chosen area.
    override func mouseDragged(with event: NSEvent) { track(event) }

    /// Finishes choosing and reports the area.
    override func mouseUp(with event: NSEvent) {
        track(event)
        guard let dragStart, let current else { return }
        Log.windows.debug("Grid drag finished")
        onPick(WindowGrid.frame(from: dragStart, to: current, in: bounds))
    }

    /// Follows the pointer and redraws only when it enters another cell.
    private func track(_ event: NSEvent) {
        let cell = WindowGrid.cell(at: convert(event.locationInWindow, from: nil), in: bounds)
        guard cell != current else { return }
        current = cell
        needsDisplay = true
    }

    /// Draws the dimmed background, the cells, the chosen area and the hint.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()

        for column in 0..<WindowGrid.columns {
            for row in 0..<WindowGrid.rows {
                let cell = WindowGrid.Cell(column: column, row: row)
                draw(WindowGrid.frame(from: cell, to: cell, in: bounds), fill: .white.withAlphaComponent(0.08))
            }
        }
        if let current {
            let area = WindowGrid.frame(from: dragStart ?? current, to: current, in: bounds)
            draw(area, fill: .controlAccentColor.withAlphaComponent(0.55))
        }
        drawHint()
    }

    /// Draws one rounded area with a thin outline.
    private func draw(_ rect: CGRect, fill: NSColor) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 10, yRadius: 10)
        fill.setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.3).setStroke()
        path.stroke()
    }

    /// Draws the instructions in the middle of the screen.
    private func drawHint() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(
            string: "\(title)\nDrag across the squares to place this window. Esc to cancel.",
            attributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .medium),
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph,
            ]
        )
        let size = CGSize(width: min(520, bounds.width - 80), height: 44)
        let box = CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: -16, dy: -12), xRadius: 14, yRadius: 14).fill()
        text.draw(in: box)
    }
}
