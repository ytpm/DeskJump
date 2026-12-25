import AppKit

/// The custom names on one screen's strip of desktops.
final class MissionControlStrip {
    /// Longest time to wait for the previews after the strip starts to grow.
    private static let longestWait: CFTimeInterval = 0.15
    /// Longest time between two steps of the same movement.
    private static let longestStep: CFTimeInterval = 0.04
    /// Extra background while the small strip slides, as its real place is not known then.
    private static let slideMargin: CGFloat = 5
    /// The hidden part of a sliding strip that no longer needs the extra background.
    private static let nearlyThere: CGFloat = 0.01

    /// The label for each desktop, left to right.
    let labels: [DesktopLabel]
    /// Where the strip is, or where it is moving to.
    private var bar: MissionControlReader.Bar
    /// When macOS last reported a new place for the strip.
    private var barChangedAt: CFTimeInterval
    /// The height of Apple's labels while the strip is small, or nil if it was never seen small.
    private let smallLabelY: CGFloat?
    /// The strip coming in or going out.
    private var slide: MissionControlSlide?
    /// The see-through window that holds the names.
    private let panel: MissionControlPanel
    /// The height of Apple's labels when it last changed, and when that was.
    private var lastStep: (labelY: CGFloat, time: CFTimeInterval)?
    /// How far Apple's labels moved in their last step. Negative when they move up.
    private var travel: CGFloat = 0
    /// The names on screen, by position in the strip.
    private var names: [Int: MissionControlName] = [:]
    /// The numbers of Apple's previews on this screen, left to right. Empty while the strip is small.
    private(set) var previewNumbers: [Int] = []

    /// True when the strip has previews that still have to be found.
    var needsPreviews: Bool { bar.isExpanded && previewNumbers.isEmpty && slide?.isLeaving != true }
    /// True once the strip has left and its names are gone.
    private(set) var isFinished = false

    /// Creates a name for every desktop that has one. Others keep Apple's label.
    /// - Parameter slidesIn: False when it replaces a strip that is already on screen.
    init(bar: MissionControlReader.Bar, labels: [DesktopLabel], slidesIn: Bool, reportedAt time: CFTimeInterval) {
        self.bar = bar
        self.labels = labels
        barChangedAt = time
        smallLabelY = bar.isExpanded ? nil : bar.labelCenters.first?.y
        slide = slidesIn ? MissionControlSlide(isLeaving: false, reportedAt: time) : nil
        panel = MissionControlPanel(over: bar.frame)
        for (index, label) in labels.enumerated() {
            guard let name = label.name else { continue }
            let visibleName = MissionControlName(name, isCurrent: label.isVisible, scale: panel.backingScaleFactor)
            panel.root.addSublayer(visibleName.layer)
            names[index] = visibleName
        }
        place(using: [:], at: time)
        panel.orderFrontRegardless()
        Log.missionControl.debug("Strip created with \(self.names.count) names")
    }

    /// Notes that the strip is growing, shrinking, or changing in another way.
    func move(to newBar: MissionControlReader.Bar, reportedAt time: CFTimeInterval) {
        guard newBar != bar else { return }
        Log.missionControl.debug("Strip changing, expanded: \(newBar.isExpanded)")
        bar = newBar
        barChangedAt = time
    }

    /// Notes that Mission Control is closing.
    func leave(reportedAt time: CFTimeInterval) {
        Log.missionControl.debug("Strip leaving, has previews: \(!self.previewNumbers.isEmpty)")
        slide = MissionControlSlide(isLeaving: true, reportedAt: time)
    }

    /// Removes the names at once.
    func close() {
        panel.close()
        isFinished = true
        Log.missionControl.debug("Strip closed")
    }

    /// Picks out this screen's previews, if they have all appeared.
    func adoptPreviews(from previews: [MissionControlReader.Preview]) {
        let mine = previews.filter {
            // Previews can be above the screen's edge while they slide, so the height only has to be close.
            $0.frame.midX >= bar.frame.minX && $0.frame.midX < bar.frame.maxX
                && abs($0.frame.maxY - bar.frame.minY) < bar.frame.height * 2
        }.sorted { $0.frame.midX < $1.frame.midX }
        guard mine.count == labels.count else {
            Log.missionControl.debug("Found \(mine.count) previews for \(self.labels.count) desktops")
            return
        }
        previewNumbers = mine.map(\.number)
        Log.missionControl.debug("Following \(mine.count) previews")
    }

    /// Puts the names where Apple's labels are right now.
    /// - Parameter previews: The current previews, by number.
    func place(using previews: [Int: MissionControlReader.Preview], at time: CFTimeInterval) {
        let isLeaving = slide?.isLeaving == true
        let mine = previewNumbers.compactMap { previews[$0] }
        if !mine.isEmpty, mine.count == previewNumbers.count {
            let labelY = mine[0].labelCenter.y
            noteStep(to: labelY, at: time)
            place(at: mine.map(\.labelCenter), grown: isLeaving ? 1 : grownPart(labelY: labelY))
        } else if isLeaving, !previewNumbers.isEmpty || slide?.isOver(at: time) == true {
            close()
        } else if bar.isExpanded, !isLeaving, time - barChangedAt < Self.longestWait, smallLabelY != nil {
            // The strip is about to grow. Its previews show where it is as soon as they appear.
            previewNumbers = []
        } else {
            previewNumbers = []
            travel = 0
            let hiddenPart = slide?.hiddenPart(at: time) ?? 0
            let hidden = hiddenPart * bar.frame.height
            place(
                at: bar.labelCenters.map { CGPoint(x: $0.x, y: $0.y - hidden) },
                grown: bar.isExpanded ? 1 : 0,
                margin: hiddenPart > Self.nearlyThere ? Self.slideMargin : 0
            )
            if slide?.isOver(at: time) == true { slide = nil }
        }
        Log.missionControl.debug("Names placed")
    }

    /// Notes how far Apple's labels moved since they were last seen somewhere else.
    private func noteStep(to labelY: CGFloat, at time: CFTimeInterval) {
        guard let last = lastStep else {
            lastStep = (labelY, time)
            return
        }
        if labelY != last.labelY {
            travel = labelY - last.labelY
            lastStep = (labelY, time)
        } else if time - last.time > Self.longestStep {
            travel = 0
        }
        Log.missionControl.debug("Labels moved by \(self.travel)")
    }

    /// How far the strip has grown, from 0 to 1, judging by the height of a label.
    private func grownPart(labelY: CGFloat) -> CGFloat {
        guard let smallLabelY, bar.isExpanded, let grownY = bar.labelCenters.first?.y, grownY > smallLabelY else { return 1 }
        return min(max((labelY - smallLabelY) / (grownY - smallLabelY), 0), 1)
    }

    /// Puts each name over the label it replaces.
    /// - Parameter margin: Extra background above and below, for when Apple's label could be on either side.
    private func place(at centers: [CGPoint], grown: CGFloat, margin: CGFloat = 0) {
        let spacing = zip(centers, centers.dropFirst()).map { $1.x - $0.x }.min()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, name) in names where centers.indices.contains(index) {
            name.place(over: panel.inside(centers[index]), spacing: spacing, grown: grown, travel: travel, margin: margin)
        }
        CATransaction.commit()
        Log.missionControl.debug("Names on a strip placed")
    }
}

/// A see-through window over the top of one screen. Clicks go through it to Mission Control.
private final class MissionControlPanel: NSPanel {
    /// Tall enough for the strip at its largest, so the window never has to change.
    private static let height: CGFloat = 320

    /// Holds the names.
    let root = CALayer()
    /// The window's top left corner, measured from the top left of the main screen.
    private let corner: CGPoint

    /// Creates a window over a strip.
    init(over strip: CGRect) {
        corner = strip.origin
        super.init(
            contentRect: NSScreen.fromTopLeft(CGRect(origin: corner, size: CGSize(width: strip.width, height: Self.height))),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .screenSaver  // Above Mission Control, which uses levels up to 19.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        animationBehavior = .none
        contentView?.layer = root
        contentView?.wantsLayer = true
        Log.missionControl.debug("Window for names created")
    }

    /// Turns a place on screen, measured from the top left, into a place in this window.
    func inside(_ point: CGPoint) -> CGPoint {
        let place = CGPoint(x: point.x - corner.x, y: Self.height - (point.y - corner.y))
        Log.missionControl.debug("Place in window: \(place.debugDescription, privacy: .public)")
        return place
    }
}

/// One desktop's name on a solid background, so Apple's label does not show through.
///
/// It is put in place again on every step instead of being animated, so it follows Apple's real position.
/// Known limit: in recordings on macOS 27.2, the screen stopped showing new positions for up to half a
/// second in about 3 of 100 movements. The cause was not found. Animating the layer froze as well.
private final class MissionControlName {
    /// Height in the small strip, just covering the highlight macOS draws on the current desktop.
    private static let smallHeight: CGFloat = 26
    /// Height under a preview, where the preview's outline is close by.
    private static let grownHeight: CGFloat = 20
    /// How far to move a name down to clear the preview's outline.
    private static let grownOffset: CGFloat = 2.5
    /// Narrowest background that still covers Apple's label and its highlight.
    private static let minWidth: CGFloat = 88
    /// Widest background when there is no neighbor to run into.
    private static let maxWidth: CGFloat = 240
    /// Space kept between neighboring names.
    private static let gap: CGFloat = 2
    /// Space on each side of the name.
    private static let padding: CGFloat = 10
    /// Least and most that the background is stretched while it moves.
    private static let stretchLimits: ClosedRange<CGFloat> = 10...30
    /// The font names are shown in.
    private static let font = NSFont.systemFont(ofSize: 13)

    /// Holds the background and the name. Its position is the middle of the name.
    let layer = CALayer()
    /// The solid background.
    private let background = CALayer()
    /// Draws the name.
    private let text = CATextLayer()
    /// The width that fits the whole name.
    private let fittingWidth: CGFloat

    /// Creates a name. The current desktop gets a lighter background, as macOS does.
    init(_ name: String, isCurrent: Bool, scale: CGFloat) {
        fittingWidth = ceil((name as NSString).size(withAttributes: [.font: Self.font]).width) + 1
        background.backgroundColor = NSColor(white: isCurrent ? 0.42 : 0.2, alpha: 1).cgColor
        background.cornerRadius = 7
        background.cornerCurve = .continuous
        text.string = name
        text.font = Self.font
        text.fontSize = Self.font.pointSize
        text.foregroundColor = .white
        text.alignmentMode = .center
        text.truncationMode = .end
        text.contentsScale = scale
        layer.addSublayer(background)
        layer.addSublayer(text)
        Log.missionControl.debug("Name created")
    }

    /// Puts the name over one of Apple's labels.
    /// - Parameters:
    ///   - center: The middle of Apple's label, measured from the window's bottom left.
    ///   - spacing: Distance to the nearest neighbor, or nil when there is none.
    ///   - grown: How far the strip has grown, from 0 to 1.
    ///   - travel: How far Apple's label moved in its last step. Negative when it moves up.
    ///   - margin: Extra background above and below.
    func place(over center: CGPoint, spacing: CGFloat?, grown: CGFloat, travel: CGFloat, margin: CGFloat) {
        let limit = spacing.map { min($0 - Self.gap, Self.maxWidth) } ?? Self.maxWidth
        let width = min(max(fittingWidth + Self.padding * 2, Self.minWidth), limit)
        let height = Self.smallHeight + (Self.grownHeight - Self.smallHeight) * grown + margin * 2
        layer.position = CGPoint(x: center.x, y: center.y - Self.grownOffset * grown)

        // Apple's label can be one step ahead for a moment. Stretching towards it keeps it covered.
        let stretch = travel == 0 ? 0 : min(max(abs(travel) * 1.2, Self.stretchLimits.lowerBound), Self.stretchLimits.upperBound)
        background.frame = CGRect(
            x: -width / 2,
            y: -height / 2 - (travel > 0 ? stretch : 0),  // Down is negative here.
            width: width,
            height: height + stretch
        )
        let textHeight = ceil(Self.font.ascender - Self.font.descender + Self.font.leading)
        text.frame = CGRect(x: (Self.padding - width) / 2, y: -textHeight / 2, width: width - Self.padding, height: textHeight)
        Log.missionControl.debug("Name placed, \(width) points wide")
    }
}
