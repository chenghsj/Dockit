import AppKit
import CoreMedia
import DockPopup
import ScreenCaptureKit
import os

extension DockGeometry {
    private var runsDown: Bool { side != .bottom }
    /// The bar goes on for about half a point beyond the place the Dock gives for its row of items. A pixel
    /// of its edge may lie there whole.
    private static let edgeReach: CGFloat = 1.5

    /// The bar is this far from the screen's edge.
    private static let fromScreen: CGFloat = 5

    private func span(_ rect: CGRect) -> (start: CGFloat, end: CGFloat) {
        runsDown ? (rect.minY, rect.maxY) : (rect.minX, rect.maxX)
    }

    /// `rect`, but from `start` to `end` along the Dock.
    private func placed(_ rect: CGRect, from start: CGFloat, to end: CGFloat) -> CGRect {
        runsDown ? CGRect(x: rect.minX, y: start, width: rect.width, height: end - start)
            : CGRect(x: start, y: rect.minY, width: end - start, height: rect.height)
    }

    /// How far a block reaches beyond its items, when that is `share` of a small gap.
    /// The same at every gap and whatever its width, so that all blocks have as much room at their ends.
    func inset(taking share: CGFloat) -> CGFloat {
        // An item is this much shorter than the bar is thick, and a small gap is half as long as an item.
        let small = ((side == .bottom ? bar.height : bar.width) - 16) / 2
        return max(small * share, 0)
    }

    /// No less than this is left open of a gap, however much room the blocks on both sides want:
    /// with less, they would look like one.
    static let leastCut: CGFloat = 4

    /// Where the Dock is cut into blocks: its gaps, less the room that the blocks on both sides take
    /// beyond their items. They take less of a gap that is too narrow for all of it, and a gap that is
    /// narrower than the least to leave open is no cut.
    func cuts(inset: CGFloat) -> [CGRect] {
        spaces.compactMap { space in
            let (start, end) = span(space)
            let taken = min(inset, (end - start - Self.leastCut) / 2)
            guard taken >= 0 else { return nil }
            var (from, to) = (start + taken, end - taken)
            // A line of the Dock's own in this gap is under the cut, wherever in the gap it is.
            for line in ownLines.map(span) where line.start >= start - 0.5 && line.end <= end + 0.5 {
                (from, to) = (min(from, line.start), max(to, line.end))
            }
            return placed(space, from: from, to: to)
        }
        .sorted { span($0).start < span($1).start }
    }

    /// From the screen's edge to `margin` beyond the bar, where its shadow is, from `start` to `end` along the Dock.
    private func band(from start: CGFloat, to end: CGFloat, margin: CGFloat) -> CGRect {
        let edge = Self.fromScreen
        var band = placed(bar, from: start, to: end)
        switch side {
        case .bottom:
            band.origin.y -= edge
            band.size.height += edge + margin
        case .left:
            band.origin.x -= edge
            band.size.width += edge + margin
        case .right:
            band.origin.x -= margin
            band.size.width += edge + margin
        }
        return band
    }

    /// `rect`, but less by `amount` at both of the bar's long sides, or more by it when it is negative.
    private func narrowed(_ rect: CGRect, by amount: CGFloat) -> CGRect {
        runsDown ? rect.insetBy(dx: amount, dy: 0) : rect.insetBy(dx: 0, dy: amount)
    }

    /// Where the bar is taken to end at the side that faces the middle of the screen, across the Dock, while
    /// the line at that edge is taken out by an `EdgeMend`: where the line begins, which is the whole point
    /// next to the bar.
    var mendedEdge: CGFloat {
        switch side {
        case .bottom: (bar.maxY + 1).rounded(.up)
        case .left: (bar.maxX + 1).rounded(.up)
        case .right: (bar.minX - 1).rounded(.down)
        }
    }

    /// How far it is from there to where all is bar: a point, or two for a bar that ends between two.
    var mendReach: CGFloat {
        switch side {
        case .bottom: mendedEdge - bar.maxY.rounded(.down)
        case .left: mendedEdge - bar.maxX.rounded(.down)
        case .right: bar.minX.rounded(.up) - mendedEdge
        }
    }

    /// Where an `EdgeMend` lies: all along the bar, from `mendedEdge` twice as far into the bar as the line
    /// may reach. The first half shows the second.
    ///
    /// `slack` is how much further into the bar the line may be than where it should be, and is still taken
    /// out: the first half is that much wider, and shows what is as much further in. Only into the bar, so
    /// that the bar begins where it did. A line that is further out is for `outerMends`.
    func mend(slack: CGFloat = 0) -> CGRect {
        let width = 2 * (mendReach + slack)
        return switch side {
        case .bottom: CGRect(x: bar.minX, y: mendedEdge - width, width: bar.width, height: width)
        case .left: CGRect(x: mendedEdge - width, y: bar.minY, width: width, height: bar.height)
        case .right: CGRect(x: mendedEdge, y: bar.minY, width: width, height: bar.height)
        }
    }

    /// The mend with `slack`, in the strips it is made of along the bar. An item that has grown is nearer
    /// the edge than the others, or across it, and would be seen with a second outline in a strip that shows
    /// what is some points further in: along such items, see `grownAlong`, the mend has no slack. Beside the
    /// others there is only bar that far in, and the slack is not seen. Unless they are no longer `grown`:
    /// once the pointer has left the Dock they are on their way back to their size, and nothing tells how far.
    func mends(slack: CGFloat, grown: Bool = true) -> [CGRect] {
        let whole = mend(slack: slack)
        guard slack > 0, grown, let grown = grownAlong else { return [whole] }
        let (start, end) = span(whole)
        let from = min(max(grown.start, start), end), to = min(max(grown.end, start), end)
        return [placed(whole, from: start, to: from), placed(mend(), from: from, to: to), placed(whole, from: to, to: end)]
            .filter { span($0).end > span($0).start }
    }

    /// Where the mends lie that take out a line beyond the bar: one that is up to `slack` further out than
    /// it should be, as it is when what follows a Dock that comes in is a step behind it. From `mendedEdge`
    /// twice as far out, and the half next to the bar shows the other, which is the ground. So the bar begins
    /// where it is thought to, wherever it is. Not along the items that have grown, see `grownAlong`, which
    /// may lie across the edge. None without slack.
    func outerMends(slack: CGFloat) -> [CGRect] {
        guard slack > 0 else { return [] }
        let width = 2 * slack
        let whole = switch side {
        case .bottom: CGRect(x: bar.minX, y: mendedEdge, width: bar.width, height: width)
        case .left: CGRect(x: mendedEdge, y: bar.minY, width: width, height: bar.height)
        case .right: CGRect(x: mendedEdge - width, y: bar.minY, width: width, height: bar.height)
        }
        guard let grown = grownAlong else { return [whole] }
        let (start, end) = span(whole)
        let from = min(max(grown.start, start), end), to = min(max(grown.end, start), end)
        return [placed(whole, from: start, to: from), placed(whole, from: to, to: end)].filter { span($0).end > span($0).start }
    }

    /// Along the Dock, from the first to the last of the items that have grown at all, and a little further
    /// at both ends. Nil while none has.
    var grownAlong: (start: CGFloat, end: CGFloat)? {
        guard let first = grown.map({ span($0).start }).min(), let last = grown.map({ span($0).end }).max() else { return nil }
        return (first - 6, last + 6)
    }

    /// `rect`, but with its side that faces the screen's edge `amount` nearer to that edge.
    private func nearer(_ rect: CGRect, by amount: CGFloat) -> CGRect {
        switch side {
        case .bottom: CGRect(x: rect.minX, y: rect.minY - amount, width: rect.width, height: rect.height + amount)
        case .left: CGRect(x: rect.minX - amount, y: rect.minY, width: rect.width + amount, height: rect.height)
        case .right: CGRect(x: rect.minX, y: rect.minY, width: rect.width + amount, height: rect.height)
        }
    }

    /// `rect`, but with its side that faces the middle of the screen at `edge`.
    private func reaching(_ rect: CGRect, to edge: CGFloat) -> CGRect {
        switch side {
        case .bottom: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: edge - rect.minY)
        case .left: CGRect(x: rect.minX, y: rect.minY, width: edge - rect.minX, height: rect.height)
        case .right: CGRect(x: edge, y: rect.minY, width: rect.maxX - edge, height: rect.height)
        }
    }

    /// Everything that is not a block: the cuts themselves and what the round corners of the blocks leave free,
    /// from the screen's edge to `margin` beyond the bar. With `roundsEnds` also at the two ends of the Dock,
    /// whose own corners are then under the cover. That can only make them rounder than they are.
    ///
    /// The bar has a line all along its edge, which a corner made by the cover has not got: a block would have
    /// it at its straight sides only. `trim` is how much of the bar's long sides is covered as well, so that
    /// no side of a block has it. Not where items have grown as far as the edge: see `grownAtEdge`.
    ///
    /// With `mends` the side that faces the middle of the screen is left to an `EdgeMend`, which takes the line
    /// out there: nothing is covered along it, and the blocks reach as far as the mended bar does, so that
    /// their corners meet it.
    ///
    /// `slack` is how far the bar may be from where it should be, while the Dock moves. At the side by the
    /// screen's edge, which no item grows across, that much more of the bar is covered, and all there is
    /// between the bar and the screen's edge. The other side is the mend's: see `mends(slack:)`.
    ///
    /// `beside` is how far beyond the bar the cover reaches beside a block, at its corners, when that is not
    /// to be the whole margin: items that grow under the pointer reach beyond the bar there.
    func cover(
        inset: CGFloat, radius: CGFloat, margin: CGFloat, beside: CGFloat? = nil, roundsEnds: Bool = false, trim: CGFloat = 0,
        mends: Bool = false, slack: CGFloat = 0
    ) -> CGPath {
        let mends = mends && trim > 0
        let slack = mends ? slack : 0
        let cuts = cuts(inset: inset)
        // Where each block begins and ends along the Dock.
        let ends = [span(bar).start] + cuts.flatMap { [span($0).start, span($0).end] } + [span(bar).end]
        // The two ends of the Dock have the line as well. The other ends of the blocks are made by the cover.
        func reach(of block: Int, by amount: CGFloat) -> (start: CGFloat, end: CGFloat) {
            (ends[2 * block] + (block == 0 ? amount : 0), ends[2 * block + 1] - (2 * block + 2 == ends.count ? amount : 0))
        }
        let blocks = (0..<ends.count / 2).map { index -> CGPath in
            let (start, end) = reach(of: index, by: trim)
            var rect = narrowed(placed(bar, from: start, to: max(end, start)), by: trim)
            if mends { rect = nearer(reaching(rect, to: mendedEdge), by: -slack) }
            let corner = max(min(radius, rect.width / 2, rect.height / 2), 0)
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        /// What the block leaves free of the band between `start` and `end`.
        func free(from start: CGFloat, to end: CGFloat, of block: Int) -> CGPath {
            CGPath(rect: band(from: start, to: end, margin: beside ?? margin), transform: nil).subtracting(blocks[block])
        }
        var cover: CGPath = CGMutablePath()
        for (index, cut) in cuts.enumerated() {
            let (start, end) = span(cut)
            // No further than the blocks on both sides reach: beyond them is another cut.
            cover = cover.union(CGPath(rect: band(from: start, to: end, margin: margin), transform: nil))
                .union(free(from: max(start - radius, ends[2 * index]), to: start, of: index))
                .union(free(from: end, to: min(end + radius, ends[2 * index + 3]), of: index + 1))
        }
        if roundsEnds, let last = ends.last {
            // The bar's shadow goes around its ends too.
            cover = cover.union(free(from: ends[0] - margin, to: min(ends[0] + radius, ends[1]), of: 0))
                .union(free(from: max(last - radius, ends[ends.count - 2]), to: last + margin, of: blocks.count - 1))
        }
        /// The picture of an item that has grown, `along` longer at both ends along the Dock and `inwards`
        /// further towards the middle of the screen.
        func picture(_ item: CGRect, along: CGFloat, inwards: CGFloat) -> CGPath {
            var rect = side == .bottom ? item.insetBy(dx: -along, dy: 0) : item.insetBy(dx: 0, dy: -along)
            switch side {
            case .bottom: rect.size.height += inwards
            case .left: rect.size.width += inwards
            case .right: (rect.origin.x, rect.size.width) = (rect.minX - inwards, rect.width + inwards)
            }
            guard rect.width > 0, rect.height > 0 else { return CGMutablePath() }
            // An icon's corners begin to curve earlier than a circle of their size does.
            let corner = min(rect.width, rect.height) * 0.25
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        // Nothing of the cover lies on an item that has grown beyond the bar, with room to spare: what is
        // drawn here is on the screen a frame after the Dock's own for one frame in five or so, however soon
        // the Dock is asked, and would then lie on an item that has moved.
        for item in grown { cover = cover.subtracting(picture(item, along: 4, inwards: 4)) }
        if trim > 0 {
            var edges: CGPath = CGMutablePath()
            for (index, block) in blocks.enumerated() {
                // The line is where the bar ends, which is a little beyond where the Dock says its items are.
                let (start, end) = reach(of: index, by: -Self.edgeReach)
                var whole = narrowed(placed(bar, from: start, to: end), by: -Self.edgeReach)
                if mends { whole = reaching(whole, to: mendedEdge) }
                if slack > 0 { whole = nearer(whole, by: Self.fromScreen - Self.edgeReach) }
                edges = edges.union(CGPath(rect: whole, transform: nil).subtracting(block))
            }
            // Items that have grown as far as the line lie across it and move with the pointer. A cover cut
            // to each of them is behind them for that frame, and seen on them as a light line that flickers.
            // So where the line is not mended, it is left open from the first of them to the last, between them
            // too: steady, and the Dock's own. The rest of it stays covered.
            if !mends, let open = grownAtEdge { edges = edges.subtracting(CGPath(rect: open, transform: nil)) }
            cover = cover.union(edges)
        }
        return cover
    }

    /// Along the bar's edge that faces the middle of the screen, from the first to the last of the items that
    /// have grown as far as that edge or nearly so, and a little further at both ends: to the middle of the
    /// room between such an item and its neighbour. Nil while none has.
    var grownAtEdge: CGRect? {
        let near: CGFloat = 3
        let reaching = grown.filter { item in
            switch side {
            case .bottom: item.maxY > bar.maxY - near
            case .left: item.maxX > bar.maxX - near
            case .right: item.minX < bar.minX + near
            }
        }
        guard let first = reaching.map({ span($0).start }).min(), let last = reaching.map({ span($0).end }).max() else { return nil }
        // An item's place is about a quarter longer than its picture.
        let spare = max(4, reaching.map { span($0).end - span($0).start }.reduce(0, +) / CGFloat(reaching.count) * 0.12)
        let along = placed(bar, from: first - spare, to: last + spare)
        return switch side {
        case .bottom: CGRect(x: along.minX, y: bar.maxY - near, width: along.width, height: 2 * near)
        case .left: CGRect(x: bar.maxX - near, y: along.minY, width: 2 * near, height: along.height)
        case .right: CGRect(x: bar.minX - near, y: along.minY, width: 2 * near, height: along.height)
        }
    }

    /// The part of `screen` that the Dock is in when it has come up, across the whole screen and `margin` beyond the bar.
    func strip(of screen: CGRect, margin: CGFloat) -> CGRect {
        switch side {
        case .bottom: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: bar.maxY - screen.minY + margin)
        case .left: CGRect(x: screen.minX, y: screen.minY, width: bar.maxX - screen.minX + margin, height: screen.height)
        case .right:
            CGRect(x: bar.minX - margin, y: screen.minY, width: screen.maxX - bar.minX + margin, height: screen.height)
        }
    }
}

/// Takes the line at the bar's edge out of what is seen, along the side of the bar that faces the middle of
/// the screen: a strip over that edge whose half over the line shows what is under its other half, right
/// next to it in the bar. Where the line was that is the bar, and on an item that has grown across the edge
/// it is the item, of which a point is then seen twice. More than a point changes the outline of an item
/// that has just reached the edge, which is seen: so the strip is as narrow as can be along such items, and
/// wider only beside the others, where a line that is a point or two off is taken out as well. See
/// `DockGeometry.mends` and `DockGeometry.outerMends`.
///
/// The system does that itself as it puts the screen together, so the strip is never a frame behind an item
/// that moves with the pointer. Whatever this app draws there is: see `DockGeometry.grownAtEdge`.
///
/// The layer and its filter are the system's own and not public. A system without them has no strip.
@MainActor
enum EdgeMend {
    /// The strip, of no size yet and hidden. Its own x runs from the mended edge into the bar: see `turn`.
    static func layer() -> CALayer? {
        guard let layers = NSClassFromString("CABackdropLayer") as? CALayer.Type, shift(by: 1) != nil else { return nil }
        let layer = layers.init()
        guard layer.responds(to: NSSelectorFromString("setWindowServerAware:")) else { return nil }
        // What is behind the window, and not only what is behind the layer in it.
        layer.setValue(true, forKey: "windowServerAware")
        layer.isHidden = true
        return layer
    }

    /// Has the first half of `layer` show what is `reach` further along its own x.
    static func set(_ reach: CGFloat, on layer: CALayer) {
        layer.filters = shift(by: reach).map { [$0] }
    }

    /// Turns the strip so that its own x runs into the bar of a Dock at `side`.
    static func turn(for side: DockEdge.Side, outwards: Bool = false) -> CATransform3D {
        switch (side, outwards) {
        case (.right, false), (.left, true): CATransform3DIdentity
        case (.left, false), (.right, true): CATransform3DMakeScale(-1, 1, 1)
        case (.bottom, _): CATransform3DMakeRotation(outwards ? .pi / 2 : -.pi / 2, 0, 0, 1)
        }
    }

    private static func shift(by reach: CGFloat) -> NSObject? {
        let maker = NSSelectorFromString("filterWithType:")
        guard let filters = NSClassFromString("CAFilter") as? NSObject.Type, filters.responds(to: maker),
              (filters.value(forKey: "filterTypes") as? [String])?.contains("displacementMap") == true,
              let filter = filters.perform(maker, with: "displacementMap")?.takeUnretainedValue() as? NSObject,
              let map else { return nil }
        filter.setValue(map, forKey: "inputMaskImage")
        filter.setValue(Double(reach), forKey: "inputAmount")
        return filter
    }

    /// What the filter goes by, across the strip: red is how far along its x the picture is taken from, as a
    /// share of the filter's amount, green the same along y, and blue how much of that picture is shown.
    /// All of the amount in the first half and none in the second, with next to nothing in between.
    private static let map: CGImage? = {
        let count = 64
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: count, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        for index in 0..<count {
            context.setFillColor(CGColor(srgbRed: index < count / 2 ? 1 : 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: index, y: 0, width: 1, height: 1))
        }
        return context.makeImage()
    }()
}

/// Makes the Dock look like separate blocks. The Dock's bar is one piece and cannot be cut, so its gaps
/// are covered with what is behind the Dock: a recording of that part of the screen without the Dock in it,
/// shown in a window on top of the Dock and cut to the gaps.
///
/// The cover's window stays where the Dock is when it has come up, and what it shows slides in and out
/// with the Dock: a `DockFollower` puts it where the Dock says it is. A cover that waited at the Dock's place
/// would have the shape of the blocks before the Dock is there, and the Dock would be seen sliding into it.
/// It would also be in front of the name that the Dock shows above an item, which is in the Dock's own window
/// and so not in the recording: the name goes down with the Dock when that leaves, through where the cover was.
/// The cover reaches no further beyond the bar than the name is from it.
@MainActor
final class DockCover: NSObject {
    /// How far the cover reaches beyond the bar, for the bar's shadow.
    static let margin: CGFloat = 6
    /// How far it reaches beyond the bar beside a block whose items may grow under the pointer, which then
    /// lie over the bar's edge: enough for the line at that edge, and next to nothing of an item.
    static let marginBesideGrowingItems: CGFloat = 1
    /// How much of the bar's long sides is covered, for the line at its edge: see `DockGeometry.cover`.
    static let trim: CGFloat = 1

    private static let log = Logger(subsystem: "local.docksorter.app", category: "cover")
    private let panel: NSWindow
    private let picture = CALayer()
    /// What of the picture is shown: the cuts, and what the corners of the blocks leave free.
    /// In a layer of its own, which is what slides.
    private let shape = CALayer()
    private let parts = CAShapeLayer()
    /// The strips that take out the line at the bar's edge where the cover may not lie on it, under the cover.
    /// The first three are for a line where the bar begins or further in, see `DockGeometry.mends`, the other
    /// two for one beyond it, see `DockGeometry.outerMends`. None where the system has not got what it takes.
    private let mends = (0..<innerMends + outerMends).compactMap { _ in EdgeMend.layer() }
    private static let innerMends = 3
    private static let outerMends = 2
    /// Where each strip is, in the window, and at which side of the screen. Nil while it is not shown.
    private var mended = [(strip: CGRect, side: DockEdge.Side)?](repeating: nil, count: innerMends + outerMends)
    /// How far the line may be from where it is thought to be. What follows the Dock is a step behind it in
    /// a picture now and then: at its first step away, which is seen late, and at its last ones as it
    /// arrives. Those are a point or two. Its bar is also thicker by as much while its items grow under the
    /// pointer, which is heard of a moment later. The mends have this much slack all the time, beside the
    /// items that have not grown: by the time the Dock is known to move, its line has been seen. Not for
    /// the steps in the middle of its way, which are too long for it.
    static let slack: CGFloat = 2
    /// How long the Dock has to have been at its place before the cover is back to what it covers of a Dock
    /// at rest: what is seen of it is a picture or two behind what it says.
    static let settleTime = 0.04
    /// When the Dock was last away from its place, or about to leave it.
    private var movedAt = -TimeInterval.infinity
    private var settling: Task<Void, Never>?
    /// What has the cover slide with the Dock, while it is shown.
    private var follower: DockFollower?
    private let frames = DispatchQueue(label: "local.docksorter.app.cover", qos: .userInteractive)

    private var stream: SCStream?
    /// What the stream records, in the coordinates of `NSScreen`, the windows it leaves out, and how often it looks.
    private var recorded: CGRect?
    private var leftOut: Set<CGWindowID> = []
    private var isQuick = false
    /// Whether the window of the cover itself is left out. A recording with the cover in it would show the cover in the cover.
    private var leavesOutItself = false
    private var isChanging = false
    private var hasPicture = false
    private var checkedAt = -Double.infinity
    /// The Dock's process when its windows were last looked for, and since when it has been that one.
    private var checkedDock: pid_t?
    private var dockSince = -Double.infinity
    private var shownPath: CGPath?
    /// The part of the screen that the shown path was laid out in.
    private var shownIn: CGRect?
    /// What the cover was last worked out from, and the cover. Working it out takes long for something
    /// that is asked for as often as the screen is drawn, and the Dock is mostly where it was.
    private var worked: (from: Shape, path: CGPath)?

    private struct Shape: Equatable {
        let geometry: DockGeometry
        let inset: CGFloat
        let radius: CGFloat
        let roundsEnds: Bool
        let trim: CGFloat
        let beside: CGFloat
        let mends: Bool
        let slack: CGFloat
    }

    /// Recording the screen needs the user's permission, under Screen Recording. Asking the system takes it
    /// a few thousandths of a second each time, on the main thread, and this is asked every time the Dock is
    /// looked at, many times a second. So the answer is kept: for good once it is yes, which is not taken back
    /// from a running app, and for a moment while it is no.
    static var isAllowed: Bool {
        if wasAllowed { return true }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - askedAt > 2 else { return false }
        askedAt = now
        wasAllowed = CGPreflightScreenCaptureAccess()
        return wasAllowed
    }

    private static var wasAllowed = false
    private static var askedAt = -Double.infinity

    /// Shows the system's request. The answer only counts after the app has been opened again.
    static func ask() {
        // Puts the app in the list. The system's own request only shows once, so the list is opened as well.
        guard !CGRequestScreenCaptureAccess(),
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration) { settings, _ in
            guard let settings else { return }
            Task { @MainActor in
                NSApp.yieldActivation(to: settings)
                settings.activate(from: .current, options: [.activateAllWindows])
            }
        }
    }

    init(window: NSWindow) {
        panel = window
        super.init()
        panel.contentView?.wantsLayer = true
        picture.contentsGravity = .resize
        shape.addSublayer(parts)
        picture.mask = shape
        for mend in mends { panel.contentView?.layer?.addSublayer(mend) }
        panel.contentView?.layer?.addSublayer(picture)
    }

    /// `geometry` is where things are while any of the Dock may be on the screen, and nil while it is away.
    /// `edge` is where the Dock comes from, to record there before its places are known: a recording takes a moment
    /// to start, and the Dock would be in one piece for as long. `isNear` is whether the Dock is there or about to come.
    /// `padding` is how far a block reaches beyond its items, as a share of a small gap, and `radius` how round
    /// its corners are. With `roundsEnds` the two ends of the Dock are as round, and not as the Dock has them.
    /// With `trimsEdge` the line at the bar's edge is covered all along it. `itemsGrow` is whether items grow
    /// under the pointer, and so reach beyond the bar: the line at the edge that they grow across is then
    /// taken out by an `EdgeMend`, where there is one, and not covered.
    /// `follower` has the cover slide with the Dock. `away` is how much of the Dock is beyond the screen's edge,
    /// from 0 to 1, as far as the time tells: that is what it goes by while the Dock is not followed.
    func update(
        _ geometry: DockGeometry?, edge: DockEdge, away: Double = 0, follower: DockFollower? = nil, isOn: Bool,
        isNear: Bool, stays: Bool = true, padding: CGFloat, roundsEnds: Bool, trimsEdge: Bool = false, itemsGrow: Bool = false,
        radius: (DockGeometry) -> CGFloat
    ) {
        settling?.cancel()
        guard isOn, let screen = NSScreen.screens.first else { return stop() }
        let strip = geometry.map { Self.part(for: $0, of: screen.frame, recorded: recorded) } ?? recorded ?? Self.strip(of: screen.frame, at: edge)
        keepRecording(strip, on: screen, isQuick: isNear)
        guard let geometry, let recorded, hasPicture, leavesOutItself else { return hide() }
        self.follower = follower ?? self.follower ?? DockFollower()
        // How far from its place it is now.
        let fallback = (away * Self.distance(of: geometry)).rounded()
        let mends = trimsEdge && itemsGrow && self.mends.count == mended.count
        let corner = radius(geometry)
        // For what the cover itself takes of the bar, at the edge by the screen: the mends have theirs always.
        var slack: CGFloat = 0
        if mends {
            // At rest under the pointer the Dock stays where it is. Otherwise it may be a step from where it
            // is thought to be: on its way, or once the pointer has left it, when it sets off any moment.
            let now = ProcessInfo.processInfo.systemUptime
            if !stays || (self.follower?.away() ?? fallback) != 0 { movedAt = now }
            let wait = Self.settleTime - (now - movedAt)
            if wait > 0 { slack = Self.slack }
            // Nothing may be heard of a Dock that has come to rest, and the cover is to take no more of it then.
            if wait > 0, stays {
                settling = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64((wait + 0.005) * 1_000_000_000))
                    guard !Task.isCancelled, let self, self.panel.isVisible else { return }
                    self.update(
                        geometry, edge: edge, isOn: isOn, isNear: isNear, stays: stays, padding: padding, roundsEnds: roundsEnds,
                        trimsEdge: trimsEdge, itemsGrow: itemsGrow, radius: { _ in corner }
                    )
                }
            }
        }
        let wanted = Shape(
            geometry: geometry, inset: geometry.inset(taking: padding), radius: corner, roundsEnds: roundsEnds,
            trim: trimsEdge ? Self.trim : 0, beside: itemsGrow ? Self.marginBesideGrowingItems : Self.margin,
            mends: mends, slack: slack
        )
        if worked?.from != wanted {
            worked = (wanted, geometry.cover(
                inset: wanted.inset, radius: wanted.radius, margin: Self.margin, beside: wanted.beside,
                roundsEnds: roundsEnds, trim: wanted.trim, mends: wanted.mends, slack: wanted.slack
            ))
        }
        // Gaps that are too narrow leave nothing to cover.
        guard let worked, !worked.path.isEmpty else { return hide() }
        if panel.frame != recorded { panel.setFrame(recorded, display: false) }
        // Laid out again when the recorded part of the screen changes under the same path too: a Dock at the right
        // begins further left or right as it gets thicker or thinner, and the recording follows a moment later.
        // The path stayed where the former recording had it, beside the gaps.
        if worked.path != shownPath || recorded != shownIn {
            (shownPath, shownIn) = (worked.path, recorded)
            var toLayer = CGAffineTransform(translationX: -recorded.minX, y: -recorded.minY)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = CGRect(origin: .zero, size: recorded.size)
            shape.frame = picture.frame
            // The position is what slides, so the layer is where its path is.
            parts.bounds = picture.frame
            parts.path = worked.path.copy(using: &toLayer)
            CATransaction.commit()
        }
        // Where it is once the Dock has arrived.
        let home = CGPoint(x: parts.bounds.midX, y: parts.bounds.midY)
        self.follower?.carry(parts, home: home, side: geometry.side, otherwise: fallback)
        func placed(_ strips: [CGRect]) -> [CGRect] { mends ? strips.map { $0.offsetBy(dx: -recorded.minX, dy: -recorded.minY) } : [] }
        let inner = placed(geometry.mends(slack: Self.slack, grown: stays))
        // Only a Dock that comes in is ahead of what follows it, or one that gets thicker where it is.
        let outer = placed(stays ? geometry.outerMends(slack: Self.slack) : [])
        for index in self.mends.indices {
            let (strips, at) = index < Self.innerMends ? (inner, index) : (outer, index - Self.innerMends)
            lay(at < strips.count ? strips[at] : nil, as: index, side: geometry.side, otherwise: fallback)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Puts the mend at `strip` in the window, to slide with the Dock from there, or takes it away.
    private func lay(_ strip: CGRect?, as index: Int, side: DockEdge.Side, otherwise fallback: CGFloat) {
        let mend = mends[index]
        guard let strip else {
            guard mended[index] != nil else { return }
            mended[index] = nil
            follower?.drop(mend)
            mend.isHidden = true
            return
        }
        if mended[index]?.strip != strip || mended[index]?.side != side {
            mended[index] = (strip, side)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Its own x is across the Dock, whichever way that is on the screen.
            let (across, along) = side == .bottom ? (strip.height, strip.width) : (strip.width, strip.height)
            mend.bounds = CGRect(x: 0, y: 0, width: across, height: along)
            mend.transform = EdgeMend.turn(for: side, outwards: index >= Self.innerMends)
            EdgeMend.set(across / 2, on: mend)
            mend.isHidden = false
            CATransaction.commit()
            Self.log.debug("mend \(index) at \(NSStringFromRect(strip), privacy: .public)")
        }
        follower?.carry(mend, home: CGPoint(x: strip.midX, y: strip.midY), side: side, otherwise: fallback)
    }

    /// How far the Dock's bar reaches in from the screen's edge, which is how far it has to slide to be gone.
    private static func distance(of geometry: DockGeometry) -> CGFloat {
        (geometry.side == .bottom ? geometry.bar.height : geometry.bar.width) + 5
    }

    /// The Dock's part of the screen going by its settings, which is what its places give for a Dock
    /// whose items do not grow under the pointer.
    /// The part of `screen` to record for a Dock at `geometry`: the one that is `recorded` already for as
    /// long as all of the Dock is in it and it is not much more, and otherwise the Dock's with some room to
    /// spare. A recording of another part begins with no picture, and the cover is away until it has one.
    /// A bar that is a point or two thicker while its items grow under the pointer would take the cover
    /// away each time they begin to, and the line would be seen all along the Dock then.
    static func part(for geometry: DockGeometry, of screen: CGRect, recorded: CGRect?) -> CGRect {
        if let recorded, recorded.contains(geometry.strip(of: screen, margin: margin)),
           geometry.strip(of: screen, margin: margin + 3 * spare).contains(recorded) {
            return recorded
        }
        return geometry.strip(of: screen, margin: margin + spare)
    }

    /// How much more than the Dock and its margin is recorded, for a Dock that gets thicker.
    static let spare: CGFloat = 4

    static func strip(of screen: CGRect, at edge: DockEdge) -> CGRect {
        var edge = edge
        edge.thickness += margin
        return edge.band(of: screen)
    }

    private func hide() {
        settling?.cancel()
        follower?.drop(parts)
        for mend in mends { follower?.drop(mend) }
        if panel.isVisible { panel.orderOut(nil) }
    }

    private func stop() {
        hide()
        guard let stream else { return }
        (self.stream, recorded, hasPicture, shownPath, shownIn) = (nil, nil, false, nil, nil)
        picture.contents = nil
        Task { try? await stream.stopCapture() }
    }

    // MARK: Recording

    /// The Dock, and what this app has at the Dock: its lines, the colour behind the Dock and the cover.
    /// None of them is behind the Dock. Nor is anything that is in front of it, whoever has it there:
    /// that is in front of the cover too and seen there itself, so in the cover it would be seen twice.
    /// What a screenshot's selection dims was dimmed once more in the gaps, and stayed so in the screenshot.
    private var windowsToLeaveOut: Set<CGWindowID> {
        guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let dock = DockWatcher.dockPID
        let own = ProcessInfo.processInfo.processIdentifier
        let level = Int(CGWindowLevelForKey(.dockWindow))
        var isOurs: [pid_t: Bool] = [own: true]
        var ids = Set(windows.compactMap { window -> CGWindowID? in
            guard let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let owner = window[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            // The wallpaper may be the Dock's too, far below.
            if owner == dock { return layer > 0 ? id : nil }
            if layer > level + 2 { return id }
            guard layer >= level - 1 else { return nil }
            // Another copy of this app may be running, with lines of its own.
            if isOurs[owner] == nil {
                isOurs[owner] = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == Bundle.main.bundleIdentifier
            }
            return isOurs[owner] == true ? id : nil
        })
        ids.insert(CGWindowID(panel.windowNumber))
        return ids
    }

    private func keepRecording(_ strip: CGRect, on screen: NSScreen, isQuick: Bool) {
        guard !isChanging else { return }
        let now = ProcessInfo.processInfo.systemUptime
        var ids = leftOut
        let dock = DockWatcher.dockPID
        if dock != checkedDock { (checkedDock, dockSince) = (dock, now) }
        // The Dock gets a new window when it starts again. Looking for it takes a while, so not every time,
        // and seldom while there is a recording, the Dock is away and has been the same for a while:
        // nothing is covered then. A recording that could not start, as with the screen locked, is tried again
        // as rarely as the windows are looked for.
        let isDue = stream == nil || isQuick || now - dockSince < 10
        // More often while the Dock is there: what comes in front of it then is to be left out before it is seen.
        if now - checkedAt > (isQuick ? 1 : isDue ? 2 : 15) {
            checkedAt = now
            ids = windowsToLeaveOut
        } else if stream == nil {
            return
        }
        guard stream == nil || strip != recorded || ids != leftOut || isQuick != self.isQuick else { return }
        isChanging = true
        Task {
            do {
                try await record(strip, on: screen, leavingOut: ids, isQuick: isQuick)
            } catch {
                Self.log.error("recording failed: \(error.localizedDescription, privacy: .public)")
                stream = nil
            }
            isChanging = false
        }
    }

    private func configuration(_ strip: CGRect, on screen: NSScreen, isQuick: Bool) -> SCStreamConfiguration {
        let scale = screen.backingScaleFactor
        let configuration = SCStreamConfiguration()
        // From the top left of the display.
        configuration.sourceRect = CGRect(
            x: strip.minX - screen.frame.minX, y: screen.frame.maxY - strip.maxY, width: strip.width, height: strip.height
        )
        configuration.width = Int((strip.width * scale).rounded())
        configuration.height = Int((strip.height * scale).rounded())
        // As often as the screen is drawn while the Dock is there. While it is away, only so that the picture
        // is not an old one when the Dock comes.
        configuration.minimumFrameInterval = isQuick ? CMTime(value: 1, timescale: 120) : CMTime(value: 1, timescale: 2)
        configuration.queueDepth = 5
        configuration.showsCursor = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.scalesToFit = false
        configuration.captureResolution = .best
        // The cover has to have the colours of what is around it.
        if let name = screen.colorSpace?.cgColorSpace?.name { configuration.colorSpaceName = name }
        return configuration
    }

    private func record(_ strip: CGRect, on screen: NSScreen, leavingOut ids: Set<CGWindowID>, isQuick: Bool) async throws {
        let ownID = CGWindowID(panel.windowNumber)
        if stream == nil || ids != leftOut {
            var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            // A window that was never on the screen may not be among those that can be left out.
            // Nothing is in it yet, so it is not seen.
            if !content.displays.isEmpty, !content.windows.contains(where: { $0.windowID == ownID }) {
                panel.orderFrontRegardless()
                content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            }
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            // No display while the screen is locked or off.
            guard let display = content.displays.first(where: { $0.displayID == number }) ?? content.displays.first else { return }
            let windows = content.windows.filter { ids.contains($0.windowID) }
            let filter = SCContentFilter(display: display, excludingWindows: windows)
            leavesOutItself = windows.contains { $0.windowID == ownID }
            if let stream, strip == recorded {
                try await stream.updateContentFilter(filter)
            } else {
                if let old = stream {
                    stream = nil
                    try? await old.stopCapture()
                }
                // A picture of another part of the screen is of no use.
                (hasPicture, picture.contents) = (false, nil)
                let new = SCStream(filter: filter, configuration: configuration(strip, on: screen, isQuick: isQuick), delegate: self)
                try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
                try await new.startCapture()
                (stream, recorded, self.isQuick) = (new, strip, isQuick)
            }
            leftOut = ids
        }
        if let stream, strip != recorded || isQuick != self.isQuick {
            if strip != recorded { (hasPicture, picture.contents) = (false, nil) }
            try await stream.updateConfiguration(configuration(strip, on: screen, isQuick: isQuick))
            (recorded, self.isQuick) = (strip, isQuick)
        }
    }

    private func show(_ surface: IOSurfaceRef, from stream: ObjectIdentifier) {
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = surface
        CATransaction.commit()
        hasPicture = true
    }

    private func stopped(_ stream: ObjectIdentifier, _ reason: String) {
        Self.log.error("recording stopped: \(reason, privacy: .public)")
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        // Started again when it is next needed.
        (self.stream, hasPicture) = (nil, false)
        hide()
    }
}

extension DockCover: SCStreamOutput, SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Only pictures in which something has changed carry one.
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: status) == .complete,
              let buffer = sampleBuffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return }
        nonisolated(unsafe) let picture = surface
        let id = ObjectIdentifier(stream)
        DispatchQueue.main.async { MainActor.assumeIsolated { self.show(picture, from: id) } }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let id = ObjectIdentifier(stream)
        let reason = error.localizedDescription
        DispatchQueue.main.async { MainActor.assumeIsolated { self.stopped(id, reason) } }
    }
}
