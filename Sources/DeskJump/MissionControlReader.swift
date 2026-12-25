import AppKit
import ApplicationServices

/// Finds the desktop labels Mission Control is showing. Needs the Accessibility permission.
///
/// Apple has no public API for this. It relies on how the WindowManager process describes
/// Mission Control to assistive apps, checked on macOS 27.2. If that changes, nothing is found
/// and Apple's own labels stay visible.
enum MissionControlReader {
    /// The strip of desktops along the top of one screen.
    struct Bar: Equatable {
        /// The strip's frame, measured from the top left.
        let frame: CGRect
        /// The middle of each desktop's label, left to right, measured from the top left.
        let labelCenters: [CGPoint]
        /// True when the strip shows desktop previews, not just their names.
        let isExpanded: Bool
    }

    /// A desktop's preview and label. macOS draws each one in its own window once the strip grows.
    struct Preview {
        /// The window's system-wide number.
        let number: Int
        /// Where the window is right now, even while it moves. Measured from the top left.
        let frame: CGRect

        /// The middle of the label.
        var labelCenter: CGPoint { CGPoint(x: frame.midX, y: frame.maxY - labelInset) }
    }

    /// The window level of the previews.
    private static let previewLevel = 15
    /// The process that draws Mission Control.
    private static let ownerBundleID = "com.apple.WindowManager"
    /// Distance from the bottom of a desktop's button to the middle of its label.
    private static let labelInset: CGFloat = 12

    /// The strips on every screen, or an empty list when Mission Control is closed.
    static func bars() -> [Bar] {
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: ownerBundleID).first else {
            Log.missionControl.error("The process that draws Mission Control is not running")
            return []
        }
        let root = AXUIElementCreateApplication(owner.processIdentifier)
        let bars = root.children(withIdentifier: "mc.display").compactMap { display -> Bar? in
            guard let list = display.children(withIdentifier: "mc.spaces").first?
                .children(withIdentifier: "mc.spaces.list").first,
                let frame = list.frame
            else { return nil }
            let buttons = list.children.compactMap(\.frame)
            return Bar(
                frame: frame,
                labelCenters: buttons.map(labelCenter),
                // While the strip is small, the previews sit above it, out of view.
                isExpanded: buttons.contains { $0.minY > frame.minY }
            )
        }
        Log.missionControl.debug("Found \(bars.count) desktop strips")
        return bars
    }

    /// Finds the previews on every screen. Slower than `previews(numbered:)`, so it is only used to find them.
    static func findPreviews() -> [Preview] {
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: ownerBundleID).first else {
            Log.missionControl.error("The process that draws Mission Control is not running")
            return []
        }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let previews = windows.filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == owner.processIdentifier
                && $0[kCGWindowLayer as String] as? Int == previewLevel
        }.compactMap(preview)
        Log.missionControl.debug("Found \(previews.count) desktop previews")
        return previews
    }

    /// Reads where known previews are now. Leaves out any that are no longer on screen.
    static func previews(numbered numbers: [Int]) -> [Preview] {
        // The call expects the window numbers themselves in place of pointers.
        var values = numbers.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard !values.isEmpty,
              let list = CFArrayCreate(nil, &values, values.count, nil),
              let windows = CGWindowListCreateDescriptionFromArray(list) as? [[String: Any]]
        else { return [] }
        Log.missionControl.debug("Read \(windows.count) desktop previews")
        return windows.filter { $0[kCGWindowIsOnscreen as String] as? Bool == true }.compactMap(preview)
    }

    /// Turns one raw window entry into a `Preview`.
    private static func preview(from entry: [String: Any]) -> Preview? {
        guard let number = entry[kCGWindowNumber as String] as? Int,
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds)
        else {
            Log.missionControl.error("A preview was not in the expected format")
            return nil
        }
        return Preview(number: number, frame: frame)
    }

    /// The middle of a desktop's label.
    /// macOS reports the button's center where its top-left corner should be, so this treats it as the center.
    private static func labelCenter(ofButton reported: CGRect) -> CGPoint {
        let center = CGPoint(x: reported.minX, y: reported.minY + reported.height / 2 - labelInset)
        Log.missionControl.debug("Label center \(center.debugDescription, privacy: .public)")
        return center
    }
}
