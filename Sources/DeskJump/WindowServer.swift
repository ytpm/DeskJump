import CoreGraphics
import Foundation

// Apple has no public API for listing desktops, so these are undocumented window server calls.
// A macOS update can change them. Everything that depends on them is kept in this file.

@_silgen_name("CGSMainConnectionID")
private nonisolated func CGSMainConnectionID() -> Int32

@_silgen_name("CGSGetActiveSpace")
private nonisolated func CGSGetActiveSpace(_ connection: Int32) -> UInt64

@_silgen_name("CGSCopyManagedDisplaySpaces")
private nonisolated func CGSCopyManagedDisplaySpaces(_ connection: Int32) -> Unmanaged<CFArray>?

@_silgen_name("CGSMoveWindowsToManagedSpace")
private nonisolated func CGSMoveWindowsToManagedSpace(_ connection: Int32, _ windows: CFArray, _ space: UInt64)

@_silgen_name("CGSCopySpacesForWindows")
private nonisolated func CGSCopySpacesForWindows(_ connection: Int32, _ mask: Int32, _ windows: CFArray) -> Unmanaged<CFArray>?

/// The window server's callback format: event, data, data length, context, connection.
private typealias ConnectionCallback = @convention(c) (
    UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?, Int32
) -> Void

/// Receives the Mission Control signal from the window server.
private nonisolated func handleMissionControlEvent(
    _: UInt32, _: UnsafeMutableRawPointer?, _: Int, _: UnsafeMutableRawPointer?, _: Int32
) {
    Log.missionControl.debug("Mission Control signal received")
    Task { @MainActor in WindowServer.missionControlHandler?() }
}

/// Typed wrapper around the undocumented window server calls.
enum WindowServer {
    /// Sent once when Mission Control opens and once when it closes. Found by testing on macOS 27.2.
    private static let missionControlEvent: UInt32 = 1508
    /// What to run when Mission Control opens or closes.
    fileprivate static var missionControlHandler: (() -> Void)?

    /// Runs a handler whenever Mission Control opens or closes.
    static func onMissionControlChange(_ handler: @escaping () -> Void) {
        typealias Register = @convention(c) (Int32, ConnectionCallback, UInt32, UnsafeMutableRawPointer?) -> Int32
        // Looked up while running, so the app still starts if a macOS update removes the call.
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let symbol = dlsym(library, "SLSRegisterConnectionNotifyProc")
        else {
            Log.missionControl.error("macOS no longer offers the Mission Control signal")
            return
        }
        missionControlHandler = handler
        let register = unsafeBitCast(symbol, to: Register.self)
        let status = register(CGSMainConnectionID(), handleMissionControlEvent, missionControlEvent, nil)
        Log.missionControl.info("Registered for the Mission Control signal, status \(status)")
    }

    /// One desktop as macOS reports it.
    struct Space {
        /// The number macOS uses for the desktop while it is running.
        let id: UInt64
        /// A lasting identifier. It can be empty for the first desktop.
        let uuid: String
        /// False for full-screen apps, which macOS also stores as spaces.
        let isDesktop: Bool
    }

    /// One screen and the spaces on it, in Mission Control order.
    struct Display {
        /// The screen's UUID, or "Main" when all screens share the same desktops.
        let id: String
        /// The space the screen is showing now.
        let currentSpaceID: UInt64
        /// Every space on the screen.
        let spaces: [Space]
    }

    /// Every kind of space, for `CGSCopySpacesForWindows`.
    private static let allSpacesMask: Int32 = 7
    /// The `type` value of a normal desktop.
    private static let desktopType = 0

    /// The space on the screen that has keyboard focus.
    static var activeSpaceID: UInt64 {
        let id = CGSGetActiveSpace(CGSMainConnectionID())
        Log.desktops.debug("Active space is \(id)")
        return id
    }

    /// Reads every screen and its spaces. Returns an empty list if macOS changed the format.
    static func displays() -> [Display] {
        guard let raw = CGSCopyManagedDisplaySpaces(CGSMainConnectionID())?.takeRetainedValue() as? [[String: Any]] else {
            Log.desktops.error("macOS did not return a list of desktops")
            return []
        }
        let displays = raw.compactMap { entry -> Display? in
            guard let id = entry["Display Identifier"] as? String,
                  let current = entry["Current Space"] as? [String: Any],
                  let currentID = spaceID(in: current),
                  let spaces = entry["Spaces"] as? [[String: Any]]
            else {
                Log.desktops.error("Skipped a screen because its desktop data was not in the expected format")
                return nil
            }
            return Display(id: id, currentSpaceID: currentID, spaces: spaces.compactMap(space(from:)))
        }
        Log.desktops.debug("Read \(displays.count) screens")
        return displays
    }

    /// Moves one of DeskJump's own windows to a space.
    static func move(windowNumber: Int, toSpace spaceID: UInt64) {
        Log.desktops.debug("Moving own window \(windowNumber) to space \(spaceID)")
        CGSMoveWindowsToManagedSpace(CGSMainConnectionID(), [NSNumber(value: windowNumber)] as CFArray, spaceID)
    }

    /// The spaces a window is on.
    static func spaces(ofWindow windowNumber: Int) -> [UInt64] {
        let windows = [NSNumber(value: windowNumber)] as CFArray
        let raw = CGSCopySpacesForWindows(CGSMainConnectionID(), allSpacesMask, windows)?.takeRetainedValue()
        let ids = (raw as? [NSNumber] ?? []).map(\.uint64Value)
        Log.desktops.debug("Window \(windowNumber) is on spaces \(ids)")
        return ids
    }

    /// Turns one raw space entry into a `Space`.
    private static func space(from entry: [String: Any]) -> Space? {
        guard let id = spaceID(in: entry) else {
            Log.desktops.error("Skipped a desktop that has no ID")
            return nil
        }
        let type = (entry["type"] as? NSNumber)?.intValue
        return Space(id: id, uuid: entry["uuid"] as? String ?? "", isDesktop: type == desktopType)
    }

    /// Reads the ID from a raw space entry.
    private static func spaceID(in entry: [String: Any]) -> UInt64? {
        let id = (entry["ManagedSpaceID"] as? NSNumber)?.uint64Value
        if id == nil { Log.desktops.error("A space entry has no ManagedSpaceID") }
        return id
    }
}
