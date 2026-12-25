import Foundation

/// Saves the names given to desktops, so they survive restarts.
final class DesktopNameStore {
    /// The settings key that holds all the names.
    private static let storageKey = "desktopNames"
    /// Where the names are saved.
    private let defaults: UserDefaults
    /// Names by desktop key.
    private var names: [String: String]

    /// Loads the saved names.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        names = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
        Log.desktops.info("Loaded \(self.names.count) saved desktop names")
    }

    /// The saved name, or nil if the desktop was never named.
    func name(forKey key: String) -> String? {
        let name = names[key]
        Log.desktops.debug("Name lookup for \(key, privacy: .public): \(name == nil ? "none" : "found", privacy: .public)")
        return name
    }

    /// Saves a name. An empty name goes back to the default one.
    func setName(_ name: String, forKey key: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[key] = trimmed.isEmpty ? nil : trimmed
        defaults.set(names, forKey: Self.storageKey)
        Log.desktops.info("\(trimmed.isEmpty ? "Cleared" : "Saved", privacy: .public) the name for \(key, privacy: .public)")
    }
}
