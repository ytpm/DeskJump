import AppKit

extension NSScreen {
    /// The screen's lasting identifier, matching the one macOS uses for its desktops.
    var displayUUID: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
        else {
            Log.desktops.error("Could not read a screen's identifier")
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The screen's frame measured from the top left, as window APIs expect.
    var topLeftFrame: CGRect { Self.toTopLeft(frame) }

    /// Converts a frame from the top-left origin back to AppKit's. The math is the same in both directions.
    static func fromTopLeft(_ rect: CGRect) -> CGRect { toTopLeft(rect) }

    /// Converts a frame from AppKit's bottom-left origin to the top-left origin window APIs use.
    static func toTopLeft(_ rect: CGRect) -> CGRect {
        let primaryHeight = screens.first?.frame.height ?? 0
        let converted = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
        Log.windows.debug("Converted \(rect.debugDescription, privacy: .public) to \(converted.debugDescription, privacy: .public)")
        return converted
    }
}
