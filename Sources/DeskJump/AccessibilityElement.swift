import ApplicationServices

/// Shorthand for reading what other apps report to assistive apps.
extension AXUIElement {
    /// Reads one value, or nil if the app does not provide it.
    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(self, name as CFString, &value)
        if error != .success { Log.windows.debug("Reading \(name, privacy: .public) failed: \(error.rawValue)") }
        return value
    }

    /// The elements directly inside this one.
    var children: [AXUIElement] { value(kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    /// The elements directly inside this one that have a certain identifier.
    func children(withIdentifier identifier: String) -> [AXUIElement] {
        let matches = children.filter { $0.value(kAXIdentifierAttribute) as? String == identifier }
        Log.windows.debug("Found \(matches.count) elements called \(identifier, privacy: .public)")
        return matches
    }

    /// The element's frame, measured from the top left.
    var frame: CGRect? {
        guard let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else {
            Log.windows.debug("An element did not report its frame")
            return nil
        }
        var rect = CGRect.zero
        // Safe: both types were checked above.
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
        else { return nil }
        return rect
    }
}
