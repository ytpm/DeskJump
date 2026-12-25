import AppKit

/// Shows custom desktop names in Mission Control by covering Apple's labels with DeskJump's own.
final class MissionControlLabels {
    /// Longest time to wait for Mission Control to appear after its signal.
    private static let openTimeout: CFTimeInterval = 1.5
    /// How often to move the names. Several times per screen refresh, so they are never a refresh behind.
    private static let moveInterval: Duration = .milliseconds(2)
    /// How often to ask macOS about the strips.
    private static let readInterval: CFTimeInterval = 0.005
    /// The same, while following previews. Asking can take a while, and the previews already show most changes.
    private static let slowReadInterval: CFTimeInterval = 0.025
    /// How often to check the names when nothing on screen has moved.
    private static let nameCheckInterval: CFTimeInterval = 0.25

    /// Supplies the desktop names.
    private let desktops: DesktopService
    /// Follows Mission Control while it is open.
    private var watchTask: Task<Void, Never>?
    /// The strips on screen, by screen identifier. Only screens with a named desktop have one.
    private var strips: [String: MissionControlStrip] = [:]
    /// Strips on their way out.
    private var leavingStrips: [MissionControlStrip] = []

    /// Starts listening for Mission Control.
    init(desktops: DesktopService) {
        self.desktops = desktops
        WindowServer.onMissionControlChange { [weak self] in self?.watch() }
        Log.missionControl.info("Listening for Mission Control")
    }

    /// Follows Mission Control until it closes. Does nothing if it is already being followed.
    private func watch() {
        guard watchTask == nil else { return }
        guard WindowMover.isAllowed else {
            Log.missionControl.info("Names not shown: Accessibility is not allowed")
            return
        }
        Log.missionControl.info("Mission Control changed, following it")
        watchTask = Task {
            await follow()
            watchTask = nil
        }
    }

    /// Keeps the names matched to Mission Control, and returns once it has closed.
    private func follow() async {
        var startedAt = CACurrentMediaTime()
        var isOpen = false
        var lastBars: [MissionControlReader.Bar] = []
        var lastRead: CFTimeInterval = 0
        var lastNameCheck = startedAt

        while true {
            let hasPreviews = strips.values.contains { !$0.previewNumbers.isEmpty }
            if CACurrentMediaTime() - lastRead > (hasPreviews ? Self.slowReadInterval : Self.readInterval) {
                let bars = MissionControlReader.bars()
                let now = CACurrentMediaTime()
                lastRead = now
                if !bars.isEmpty {
                    isOpen = true
                    if bars != lastBars || now - lastNameCheck > Self.nameCheckInterval {
                        lastBars = bars
                        lastNameCheck = now
                        update(with: bars, reportedAt: now)
                    }
                } else if isOpen {
                    Log.missionControl.info("Mission Control closed")
                    isOpen = false
                    lastBars = []
                    startedAt = now  // Keeps watching for a while, in case it opens again right away.
                    for displayID in strips.keys { dismiss(displayID, reportedAt: now) }
                } else if now - startedAt > Self.openTimeout {
                    break
                }
            }
            placeNames()
            try? await Task.sleep(for: Self.moveInterval, tolerance: .zero)
        }
        Log.missionControl.info("Stopped following Mission Control")
    }

    /// Lets a screen's names leave together with its strip.
    private func dismiss(_ displayID: String, reportedAt time: CFTimeInterval) {
        guard let strip = strips.removeValue(forKey: displayID) else { return }
        strip.leave(reportedAt: time)
        leavingStrips.append(strip)
        Log.missionControl.debug("Strip dismissed")
    }

    /// Puts all names where Apple's labels are right now.
    private func placeNames() {
        let all = strips.values + leavingStrips
        guard !all.isEmpty else { return }
        if all.contains(where: \.needsPreviews) {
            let found = MissionControlReader.findPreviews()
            for strip in all where strip.needsPreviews { strip.adoptPreviews(from: found) }
        }
        let previews = MissionControlReader.previews(numbered: all.flatMap(\.previewNumbers))
        let byNumber = Dictionary(previews.map { ($0.number, $0) }) { first, _ in first }
        let now = CACurrentMediaTime()
        for strip in all { strip.place(using: byNumber, at: now) }
        leavingStrips.removeAll(where: \.isFinished)
        Log.missionControl.debug("Placed names on \(all.count) screens")
    }

    /// Adds, moves or removes strips so every screen matches what Mission Control reports.
    private func update(with bars: [MissionControlReader.Bar], reportedAt time: CFTimeInterval) {
        var missing = Set(strips.keys)
        for bar in bars {
            guard let (displayID, labels) = match(bar) else { continue }
            missing.remove(displayID)
            let old = strips[displayID]
            if let old, old.labels == labels {
                old.move(to: bar, reportedAt: time)
                continue
            }
            let hasNames = labels.contains { $0.name != nil }
            guard hasNames || old != nil else { continue }
            // New on this screen, or its desktops changed. Only a new one slides in.
            strips[displayID] = hasNames
                ? MissionControlStrip(bar: bar, labels: labels, slidesIn: old == nil, reportedAt: time)
                : nil
            old?.close()
            Log.missionControl.info("Names changed on a screen")
        }
        // While closing, macOS can report a strip as empty just before it stops reporting it at all.
        for displayID in missing { dismiss(displayID, reportedAt: time) }
        Log.missionControl.debug("Names match Mission Control on \(self.strips.count) screens")
    }

    /// Finds a strip's screen and desktops, or returns nil if they do not line up.
    private func match(_ bar: MissionControlReader.Bar) -> (displayID: String, labels: [DesktopLabel])? {
        let middle = CGPoint(x: bar.frame.midX, y: bar.frame.midY)
        guard let displayID = NSScreen.screens.first(where: { $0.topLeftFrame.contains(middle) })?.displayUUID else {
            Log.missionControl.error("A strip does not match any screen")
            return nil
        }
        let labels = desktops.labels(onDisplay: displayID)
        guard labels.count == bar.labelCenters.count else {
            // Happens for a moment while a desktop is being added or removed.
            Log.missionControl.info("Found \(bar.labelCenters.count) labels for \(labels.count) desktops")
            return nil
        }
        return (displayID, labels)
    }
}
