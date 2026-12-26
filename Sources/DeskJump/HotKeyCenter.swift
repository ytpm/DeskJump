import AppKit
import Carbon.HIToolbox

/// A system-wide keyboard shortcut.
struct Shortcut {
    /// The physical key, so it also works with a Hebrew keyboard layout.
    let keyCode: Int
    /// The letter or digit shown in menus.
    let letter: String

    /// Every DeskJump shortcut uses Control + Option.
    static let menuModifiers: NSEvent.ModifierFlags = [.control, .option]
    /// The same modifiers in the format the shortcut API expects.
    static let carbonModifiers = UInt32(controlKey | optionKey)

    /// Opens the quick switcher.
    static let jump = Shortcut(keyCode: kVK_ANSI_J, letter: "j")
    /// Opens the window grid.
    static let grid = Shortcut(keyCode: kVK_ANSI_G, letter: "g")

    /// Jump straight to desktops 1 to 9, in order. The digits are listed because their key codes are not in sequence.
    static let desktops: [Shortcut] = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ].enumerated().map { Shortcut(keyCode: $1, letter: "\($0 + 1)") }

    /// The shortcut that jumps to a desktop, or nil past desktop 9.
    static func desktop(_ number: Int) -> Shortcut? {
        guard desktops.indices.contains(number - 1) else {
            Log.app.debug("Desktop \(number) has no shortcut")
            return nil
        }
        return desktops[number - 1]
    }
}

/// Registers system-wide shortcuts. This needs no permission.
final class HotKeyCenter {
    /// The one instance the system callback reports to.
    static let shared = HotKeyCenter()
    /// Marks shortcuts as DeskJump's ("DJMP").
    private static let signature: OSType = 0x444A_4D50

    /// What to run for each registered shortcut.
    private var actions: [UInt32: () -> Void] = [:]
    /// Keeps registrations alive.
    private var references: [EventHotKeyRef] = []

    /// Installs the system callback.
    private init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), handleHotKeyEvent, 1, &type, nil, nil)
        Log.app.info("Shortcut handler installed, status \(status)")
    }

    /// Registers a shortcut.
    /// - Returns: False if macOS refused it.
    func register(_ shortcut: Shortcut, action: @escaping () -> Void) -> Bool {
        let id = UInt32(actions.count + 1)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            Shortcut.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else {
            Log.app.error("Could not register Ctrl+Option+\(shortcut.letter, privacy: .public), status \(status)")
            return false
        }
        actions[id] = action
        references.append(reference)
        Log.app.info("Registered Ctrl+Option+\(shortcut.letter, privacy: .public)")
        return true
    }

    /// Runs the action for a shortcut that was pressed.
    fileprivate func fire(id: UInt32) {
        Log.app.info("Shortcut \(id) pressed")
        actions[id]?()
    }
}

/// Receives shortcut presses from macOS, which always delivers them on the main thread.
private nonisolated func handleHotKeyEvent(
    _: EventHandlerCallRef?,
    _ event: EventRef?,
    _: UnsafeMutableRawPointer?
) -> OSStatus {
    var hotKey = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKey
    )
    guard status == noErr else {
        Log.app.error("Could not read a shortcut event, status \(status)")
        return status
    }
    let id = hotKey.id
    MainActor.assumeIsolated { HotKeyCenter.shared.fire(id: id) }
    return noErr
}
