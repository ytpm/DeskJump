import QuartzCore

/// How Mission Control's strip slides in and out, measured from screen recordings on macOS 27.2.
///
/// Only needed for the small strip. Once it has grown, the previews' real positions are used instead.
struct MissionControlSlide {
    /// How fast the strip moves. It follows a spring that never overshoots.
    private static let frequency: CGFloat = 25
    /// Time between macOS reporting that Mission Control opened and the strip moving.
    private static let openDelay: CFTimeInterval = 0.035
    /// Time between macOS reporting that Mission Control closed and the strip moving.
    private static let closeDelay: CFTimeInterval = 0.028
    /// Time after which the slide is over.
    private static let duration: CFTimeInterval = 0.5

    /// True when the strip is leaving.
    let isLeaving: Bool
    /// When the strip starts to move.
    private let start: CFTimeInterval

    /// Creates a slide for a change that macOS just reported.
    init(isLeaving: Bool, reportedAt time: CFTimeInterval) {
        self.isLeaving = isLeaving
        start = time + (isLeaving ? Self.closeDelay : Self.openDelay)
        Log.missionControl.debug("Strip sliding, leaving: \(isLeaving)")
    }

    /// True once the strip has arrived.
    func isOver(at time: CFTimeInterval) -> Bool { time - start > Self.duration }

    /// How much of the strip is still above the screen's edge, from 0 to 1.
    func hiddenPart(at time: CFTimeInterval) -> CGFloat {
        let elapsed = max(time - start, 0) * Self.frequency
        let remaining = (1 + elapsed) * exp(-elapsed)
        return isLeaving ? 1 - remaining : remaining
    }
}
