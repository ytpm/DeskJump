// swift-tools-version: 6.2
import PackageDescription

/// DeskJump: a menu bar app that names Mac desktops, jumps between them, and places windows on a grid.
let package = Package(
    name: "DeskJump",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "DeskJump",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ]
        )
    ]
)
