import AppKit
import ApplicationServices

/// Finds, raises and moves other apps' windows. Moving them needs the Accessibility permission.
enum WindowMover {
    /// A window as macOS lists it.
    struct WindowInfo {
        /// The window's system-wide number.
        let number: Int
        /// The process that owns it.
        let pid: pid_t
        /// Its frame, measured from the top left.
        let frame: CGRect
    }

    /// A window that can be moved.
    struct Target {
        /// The Accessibility handle for the window.
        let element: AXUIElement
        /// The window's title, or its app's name when it has none.
        let title: String
    }

    /// How far two frames may differ and still count as the same window.
    private static let frameTolerance: CGFloat = 2
    /// Most times to try before accepting the size the app settled on.
    private static let maxMoveAttempts = 3
    /// Pause before trying again. Right after a window changes screens, macOS still limits its size
    /// to the old screen. In tests 20 ms was enough; the rest is margin for slower apps.
    private static let retryDelay: Duration = .milliseconds(50)

    /// True when the user has allowed DeskJump to control windows.
    static var isAllowed: Bool {
        let allowed = AXIsProcessTrusted()
        Log.windows.debug("Accessibility allowed: \(allowed)")
        return allowed
    }

    /// Shows the macOS prompt that leads to the Accessibility setting.
    static func requestPermission() {
        Log.windows.notice("Asking for the Accessibility permission")
        // This is the value of kAXTrustedCheckOptionPrompt, which Swift 6 cannot read safely.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Normal windows that are on screen, front to back.
    static func onScreenWindows() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            Log.windows.error("macOS did not return a window list")
            return []
        }
        let windows = raw.compactMap { entry -> WindowInfo? in
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let number = entry[kCGWindowNumber as String] as? Int,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return WindowInfo(number: number, pid: pid, frame: frame)
        }
        Log.windows.debug("Found \(windows.count) on-screen windows")
        return windows
    }

    /// The window the user is working in, or nil if there is none that can be moved.
    static func focusedWindow() -> Target? {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else {
            Log.windows.info("No other app is in front")
            return nil
        }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        guard let value = appElement.value(kAXFocusedWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            Log.windows.info("\(app.bundleIdentifier ?? "The front app", privacy: .public) has no focused window")
            return nil
        }
        let window = value as! AXUIElement  // Safe: the type was checked above.
        let title = window.value(kAXTitleAttribute) as? String ?? ""
        Log.windows.info("Focused window belongs to \(app.bundleIdentifier ?? "unknown app", privacy: .public)")
        return Target(element: window, title: title.isEmpty ? app.localizedName ?? "Window" : title)
    }

    /// Moves and resizes a window. The frame is measured from the top left.
    /// - Returns: False if the app refused, for example because the window is full screen.
    static func move(_ target: Target, to frame: CGRect) async -> Bool {
        for attempt in 1...maxMoveAttempts {
            if attempt > 1 { try? await Task.sleep(for: retryDelay) }
            // macOS limits a window to its current screen. Resizing first helps it fit after the move,
            // and resizing again applies the full size once it is on the new screen.
            _ = setSize(frame.size, of: target.element)
            let moved = setPosition(frame.origin, of: target.element)
            let resized = setSize(frame.size, of: target.element)
            let result = target.element.frame
            Log.windows.info("""
                Attempt \(attempt): asked for \(frame.debugDescription, privacy: .public), \
                window is now \(result?.debugDescription ?? "unknown", privacy: .public)
                """)
            guard moved, resized else { return false }
            if isClose(result, frame) { return true }
        }
        // The app accepted the move but kept its own limits, such as a minimum size.
        return true
    }

    /// Brings one exact window forward, so focus does not land on the same app's window on another screen.
    static func raise(_ window: WindowInfo) {
        guard isAllowed else {
            Log.windows.debug("Skipped raising the exact window: Accessibility is not allowed")
            return
        }
        let appElement = AXUIElementCreateApplication(window.pid)
        let elements = appElement.value(kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let match = elements.first(where: { isClose($0.frame, window.frame) }) else {
            Log.windows.info("Could not match window \(window.number) to raise it")
            return
        }
        let main = AXUIElementSetAttributeValue(match, kAXMainAttribute as CFString, kCFBooleanTrue)
        let raised = AXUIElementPerformAction(match, kAXRaiseAction as CFString)
        Log.windows.info("Raised window \(window.number), results: \(main.rawValue) \(raised.rawValue)")
    }

    /// Sets a window's top-left corner.
    private static func setPosition(_ origin: CGPoint, of element: AXUIElement) -> Bool {
        var origin = origin
        guard let value = AXValueCreate(.cgPoint, &origin) else { return false }
        let error = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        Log.windows.debug("Set position result: \(error.rawValue)")
        return error == .success
    }

    /// Sets a window's size.
    private static func setSize(_ size: CGSize, of element: AXUIElement) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        let error = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        Log.windows.debug("Set size result: \(error.rawValue)")
        return error == .success
    }

    /// True when two frames are the same, give or take rounding.
    private static func isClose(_ first: CGRect?, _ second: CGRect) -> Bool {
        guard let first else { return false }
        let close = abs(first.minX - second.minX) <= frameTolerance
            && abs(first.minY - second.minY) <= frameTolerance
            && abs(first.width - second.width) <= frameTolerance
            && abs(first.height - second.height) <= frameTolerance
        Log.windows.debug("Frames match: \(close)")
        return close
    }
}
