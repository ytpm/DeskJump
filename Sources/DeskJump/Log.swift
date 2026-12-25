import os

/// Loggers for each part of the app. Read them with:
/// `log stream --level debug --predicate 'subsystem == "local.deskjump"'`
nonisolated enum Log {
    /// Identifies DeskJump's messages in the system log.
    private static let subsystem = "local.deskjump"

    /// App start-up and shortcuts.
    static let app = Logger(subsystem: subsystem, category: "app")
    /// Finding, naming and switching desktops.
    static let desktops = Logger(subsystem: subsystem, category: "desktops")
    /// Menu bar, switcher and rename panels.
    static let ui = Logger(subsystem: subsystem, category: "ui")
    /// Names shown in Mission Control.
    static let missionControl = Logger(subsystem: subsystem, category: "missionControl")
    /// The window grid and moving windows.
    static let windows = Logger(subsystem: subsystem, category: "windows")
}
