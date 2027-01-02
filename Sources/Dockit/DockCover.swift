import AppKit
import DockPopup
import os

extension DockGeometry {
    /// How far a block reaches beyond its items, when that is `share` of a small gap.
    /// The same at every gap and whatever its width, so that all blocks have as much room at their ends.
    func inset(taking share: CGFloat) -> CGFloat {
        // An item is this much shorter than the bar is thick.
        BlockRoom.reach(taking: share, item: thickness - 16)
    }

    /// No less than this is left open of a gap, however much room the blocks on both sides want:
    /// with less, they would look like one.
    static let leastCut: CGFloat = BlockRoom.leastOpen

    /// The part of `screen` that the Dock is in when it has come up, across the whole screen and `margin` beyond the bar.
    func strip(of screen: CGRect, margin: CGFloat) -> CGRect {
        var strip = axes.atDock(screen)
        strip.depth = axes.atDock(bar).far + margin
        return axes.onScreen(strip)
    }
}

/// Takes the line at the bar's edge out of what is seen, along the side of the bar that faces the middle of
/// the screen: a strip over that edge whose half over the line shows what is under its other half, right
/// next to it in the bar. Where the line was that is the bar, and on an item that has grown across the edge
/// it is the item, of which a point is then seen twice. More than a point changes the outline of an item
/// that has just reached the edge, which is seen: so the strip is as narrow as can be along such items, and
/// wider only beside the others, where a line that is a point or two off is taken out as well. See
/// `BlockCover.Look.mends`.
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

    fileprivate static func shift(by reach: CGFloat, map: CGImage? = EdgeMend.map) -> NSObject? {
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
    private static let map = map(of: 64, moved: 32)

    /// Such a picture `count` wide, with all of the amount in the first `moved` of it.
    fileprivate static func map(of count: Int, moved: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: count, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        for index in 0..<count {
            context.setFillColor(CGColor(srgbRed: index < moved ? 1 : 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: index, y: 0, width: 1, height: 1))
        }
        return context.makeImage()
    }
}

/// Has the end of the Dock be seen a few points further from the apps than it is: the folders, the Trash and the end of
/// the bar. The Dock's own line in front of them has less room than a gap, and nothing moves an item in the Dock. In a
/// Dock in blocks that would be seen as a cut that is narrower than the others, or as blocks with less room in them.
///
/// The system moves the picture of what is behind this layer as it puts the screen together, as for an `EdgeMend`, so
/// it is never behind what the Dock does there. It begins and ends under the cover. What is clicked is where the Dock
/// has it: an item's place goes on beyond its picture by about as much.
@MainActor
enum EndMove {
    struct Place: Equatable {
        /// On the screen, with the Dock at its place.
        let frame: CGRect
        /// How much of it, at the end by the apps, is seen as it is: what is moved has to come from somewhere.
        let before: CGFloat
        let by: CGFloat
    }

    /// Has `layer`, which is one for an `EdgeMend`, show what is behind it at `place` on a Dock at `side`.
    static func set(_ place: Place, on layer: CALayer, side: DockEdge.Side) {
        let (along, across) = side == .bottom ? (place.frame.width, place.frame.height) : (place.frame.height, place.frame.width)
        layer.bounds = CGRect(x: 0, y: 0, width: along, height: across)
        // Its own x runs from the end of the Dock back to the apps, where what is shown comes from.
        layer.transform = side == .bottom ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DMakeRotation(.pi / 2, 0, 0, 1)
        let map = EdgeMend.map(of: Int(along), moved: Int(along - place.before))
        layer.filters = EdgeMend.shift(by: place.by, map: map).map { [$0] }
    }
}

/// When the cover looks at the windows for those to leave out of its recording.
struct WindowLooks {
    enum Look {
        /// At every window there is, which takes a while: some five thousandths of a second with three hundred.
        case all
        /// At those on the screen only, in a tenth of that time, for one of another app that has come in front
        /// of the Dock since the last look. A window that was far from the Dock then and has been moved onto it,
        /// as the picture of what is being dragged to the Dock is, would be seen twice in the gaps until the next.
        case onScreen
    }

    /// How long after a look the next one at the windows on the screen is, while the Dock is there.
    static let glance = 0.1
    private var checkedAt = -Double.infinity
    private var glancedAt = -Double.infinity

    /// The look to take at `now`, if any. What comes in front of the Dock is to be left out before it is seen.
    mutating func due(at now: Double) -> Look? {
        if now - checkedAt > 1 {
            (checkedAt, glancedAt) = (now, now)
            return .all
        }
        return glances(at: now) ? .onScreen : nil
    }

    /// Whether the cover has to glance by itself, on a clock of its own. A Dock that hides is looked at as
    /// often as the screen is drawn while it is there, and each of those looks may glance. One that is always
    /// there is looked at once a second, and for as long a window that comes in front of it without the
    /// pointer's doing would be seen twice in the gaps.
    static func glancesByItself(dockHides: Bool) -> Bool { !dockHides }

    /// How far apart those glances are. Each takes about a thousandth and a half of a second of this app's
    /// time, all day at a Dock that is always there: at ten a second that was half as much again as the app
    /// takes there without them.
    static let alone = 0.25

    /// Whether the last look was long enough ago for a glance at the windows on the screen, which then counts
    /// as taken. Asked by itself while something is dragged: see `DockCover.pointerDragged`.
    mutating func glances(at now: Double) -> Bool {
        guard now - glancedAt > Self.glance else { return false }
        glancedAt = now
        return true
    }
}

/// Makes the Dock look like separate blocks. The Dock's bar is one piece and cannot be cut, so its gaps
/// are covered with what is behind the Dock: a recording of that part of the screen without the Dock in it,
/// shown in a window on top of the Dock and cut to the gaps.
///
/// The cover's window stays where the Dock is when it has come up, and what it shows slides in and out
/// with the Dock: a `DockFollower` puts it where the Dock says it is. A cover that waited at the Dock's place
/// would have the shape of the blocks before the Dock is there, and the Dock would be seen sliding into it.
/// So while the Dock is away with the pointer near it, the cover waits out of sight, and comes in with the Dock's
/// first step. Put there once the Dock is seen, it was late by a picture or two, which is most of the way of a
/// Dock that is set to slide fast.
/// It would also be in front of the name that the Dock shows above an item, which is in the Dock's own window
/// and so not in the recording: the name goes down with the Dock when that leaves, through where the cover was.
/// The cover reaches no further beyond the bar than the name is from it.
@MainActor
final class DockCover: NSObject {
    private static let log = Logger(subsystem: "local.docksorter.app", category: "cover")
    private let panel: NSWindow
    private let picture = CALayer()
    /// What of the picture is shown: the cuts, and what the corners of the blocks leave free.
    /// In a layer of its own, which is what slides.
    private let shape = CALayer()
    private let parts = CAShapeLayer()
    /// The strips that take out the line at the bar's edge where the cover may not lie on it, under the cover.
    /// First the inner ones and then the outer ones, see `BlockCover.Look.mends`. None where the system has not
    /// got what it takes.
    private let mends = (0..<mostMends.inner + mostMends.outer).compactMap { _ in EdgeMend.layer() }
    private static let mostMends = BlockCover.mostMends
    /// Where each strip is, in the window, and at which side of the screen. Nil while it is not shown.
    private var mended = [(strip: CGRect, side: DockEdge.Side)?](repeating: nil, count: mostMends.inner + mostMends.outer)
    /// What has the end of the Dock seen a little further along, under the cover, and where: see `EndMove`.
    private let mover = EdgeMend.layer()
    private var moved: (place: EndMove.Place, side: DockEdge.Side, recorded: CGRect)?
    /// What covers the Dock at each look.
    private var cover: BlockCover
    /// Waits to look again at a Dock that has only just come to rest: see `BlockCover.Look.next`.
    private var settling: Task<Void, Never>?
    /// What has the cover slide with the Dock, while it is shown.
    private let follower: DockFollower
    /// The Dock's part of the screen without the Dock, which is what the cover shows. A recording with the cover
    /// in it would show the cover in the cover.
    private let recording: StripRecording
    /// When the recording was last needed.
    private var neededAt = -Double.infinity
    private var hasPicture = false
    /// When the last picture came.
    private var picturedAt = -Double.infinity
    private var looks = WindowLooks()
    /// Glances at the windows on the screen for a Dock that is always there: see `WindowLooks.glancesByItself`.
    private var glancing: Timer?
    private var shownPath: CGPath?
    /// The part of the screen that the shown path was laid out in.
    private var shownIn: CGRect?

    init(window: NSWindow, follower: DockFollower) {
        panel = window
        self.follower = follower
        cover = BlockCover(canMend: mends.count == mended.count)
        recording = StripRecording(leavingOut: window, label: "local.docksorter.app.cover", log: Self.log)
        super.init()
        recording.onEvent = { [weak self] in self?.hear($0) }
        panel.contentView?.wantsLayer = true
        picture.contentsGravity = .resize
        shape.addSublayer(parts)
        picture.mask = shape
        for layer in mends + [mover].compactMap({ $0 }) { panel.contentView?.layer?.addSublayer(layer) }
        panel.contentView?.layer?.addSublayer(picture)
    }

    /// For how long a recording is kept once it is not needed, so that a single look that misses the Dock does not
    /// end it. Hardly seen: the system shows the sign of a recording for a quarter of a second more.
    static let afterwards: TimeInterval = 0.1

    /// Whether there is a recording, which has to be ended in time.
    var isRecording: Bool { recording.isOn || recording.isChanging }

    /// Follows the Dock for as long as any of it may be on the screen, and records what is behind it from when it
    /// is called: a recording takes about a tenth of a second to start, which the Dock waits before it comes.
    /// `cut` is what `blocks` come to on this Dock.
    func update(_ scene: DockScene, _ blocks: BlockLook, _ cut: BlockLook.Drawn) {
        settling?.cancel()
        guard cut.covers, let screen = NSScreen.screens.first else { return stop() }
        let strip = scene.slide.carried.map { Self.part(for: $0, of: screen.frame, recorded: recording.strip) } ?? recording.strip
            ?? Self.strip(of: screen.frame, at: scene.edge)
        if scene.isToRecord { neededAt = scene.time }
        guard scene.time - neededAt < Self.afterwards else {
            stop()
            return prepare(near: strip, on: screen)
        }
        keepRecording(strip, on: screen)
        guard let recorded = recording.strip, hasPicture, recording.leavesOutOwn, !awaitsPicture(scene),
              let look = cover.look(
                  at: { ProcessInfo.processInfo.systemUptime }, scene, blocks, cut,
                  in: (screen.frame, screen.backingScaleFactor), followed: { follower.away() }
              ) else { return hide() }
        if let next = look.next {
            settling = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(next.wait * 1_000_000_000))
                guard !Task.isCancelled, let self, self.panel.isVisible else { return }
                self.update(next.scene, blocks, cut)
            }
        }
        if panel.frame != recorded { panel.setFrame(recorded, display: false) }
        // Laid out again when the recorded part of the screen changes under the same path too: a Dock at the right
        // begins further left or right as it gets thicker or thinner, and the recording follows a moment later.
        // The path stayed where the former recording had it, beside the gaps.
        if look.path != shownPath || recorded != shownIn {
            (shownPath, shownIn) = (look.path, recorded)
            var toLayer = CGAffineTransform(translationX: -recorded.minX, y: -recorded.minY)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = CGRect(origin: .zero, size: recorded.size)
            shape.frame = picture.frame
            // The position is what slides, so the layer is where its path is.
            parts.bounds = picture.frame
            parts.path = look.path.copy(using: &toLayer)
            CATransaction.commit()
        }
        // Where it is once the Dock has arrived.
        let home = CGPoint(x: parts.bounds.midX, y: parts.bounds.midY)
        follower.carry(parts, home: home, side: look.side, otherwise: look.distance)
        for index in mends.indices {
            let isInner = index < Self.mostMends.inner
            let (strips, at) = isInner ? (look.mends.inner, index) : (look.mends.outer, index - Self.mostMends.inner)
            let strip = at < strips.count ? strips[at].offsetBy(dx: -recorded.minX, dy: -recorded.minY) : nil
            lay(strip, as: index, side: look.side, otherwise: look.distance)
        }
        move(look.moved, side: look.side, otherwise: look.distance, in: recorded)
        if !panel.isVisible { panel.orderFrontRegardless() }
        // Only while the cover is shown: `hide` ends it.
        glance(byItself: WindowLooks.glancesByItself(dockHides: scene.hides))
    }

    /// Whether the cover would begin with a picture of what is no longer there. A Dock that comes by itself does so
    /// as all windows move to be side by side, so what is behind it is another picture each time, and the last
    /// one from before has the windows where they were. Once the Dock has arrived nothing may move any more.
    private func awaitsPicture(_ scene: DockScene) -> Bool {
        Self.awaitsPicture(scene, isShown: panel.isVisible, age: ProcessInfo.processInfo.systemUptime - picturedAt)
    }

    static func awaitsPicture(_ scene: DockScene, isShown: Bool, age: TimeInterval) -> Bool {
        !isShown && scene.isAlone && scene.slide.shown != nil && scene.slide.away > 0 && age > 0.05
    }

    private func glance(byItself: Bool) {
        guard byItself != (glancing != nil) else { return }
        glancing?.invalidate()
        glancing = nil
        guard byItself else { return }
        let timer = Timer(timeInterval: WindowLooks.alone, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.leaveOutArrivals() }
        }
        timer.tolerance = WindowLooks.alone / 4
        RunLoop.main.add(timer, forMode: .common)
        glancing = timer
    }

    /// Puts the mend at `strip` in the window, to slide with the Dock from there, or takes it away.
    private func lay(_ strip: CGRect?, as index: Int, side: DockEdge.Side, otherwise fallback: CGFloat) {
        let mend = mends[index]
        guard let strip else {
            guard mended[index] != nil else { return }
            mended[index] = nil
            follower.drop(mend)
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
            mend.transform = EdgeMend.turn(for: side, outwards: index >= Self.mostMends.inner)
            EdgeMend.set(across / 2, on: mend)
            mend.isHidden = false
            CATransaction.commit()
            Self.log.debug("mend \(index) at \(NSStringFromRect(strip), privacy: .public)")
        }
        follower.carry(mend, home: CGPoint(x: strip.midX, y: strip.midY), side: side, otherwise: fallback)
    }

    /// Has the end of the Dock seen where `place` says, sliding with the Dock, or where it is.
    private func move(_ place: EndMove.Place?, side: DockEdge.Side, otherwise fallback: CGFloat, in recorded: CGRect) {
        guard let mover else { return }
        guard let place else {
            guard moved != nil else { return }
            moved = nil
            follower.drop(mover)
            mover.isHidden = true
            return
        }
        if moved?.place != place || moved?.side != side || moved?.recorded != recorded {
            moved = (place, side, recorded)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            EndMove.set(place, on: mover, side: side)
            mover.isHidden = false
            CATransaction.commit()
            Self.log.debug("end moved by \(place.by) at \(NSStringFromRect(place.frame), privacy: .public)")
        }
        let frame = place.frame.offsetBy(dx: -recorded.minX, dy: -recorded.minY)
        follower.carry(mover, home: CGPoint(x: frame.midX, y: frame.midY), side: side, otherwise: fallback)
    }

    /// The Dock's part of the screen going by its settings, which is what its places give for a Dock
    /// whose items do not grow under the pointer.
    /// The part of `screen` to record for a Dock at `geometry`: the one that is `recorded` already for as
    /// long as all of the Dock is in it and it is not much more, and otherwise the Dock's with some room to
    /// spare. A recording of another part begins with no picture, and the cover is away until it has one.
    /// A bar that is a point or two thicker while its items grow under the pointer would take the cover
    /// away each time they begin to, and the line would be seen all along the Dock then.
    static func part(for geometry: DockGeometry, of screen: CGRect, recorded: CGRect?) -> CGRect {
        if let recorded, recorded.contains(geometry.strip(of: screen, margin: BlockCover.margin)),
           geometry.strip(of: screen, margin: BlockCover.margin + 3 * spare).contains(recorded) {
            return recorded
        }
        return geometry.strip(of: screen, margin: BlockCover.margin + spare)
    }

    /// How much more than the Dock and its margin is recorded, for a Dock that gets thicker.
    static let spare: CGFloat = 4

    static func strip(of screen: CGRect, at edge: DockEdge) -> CGRect {
        var edge = edge
        edge.thickness += BlockCover.margin
        return edge.band(of: screen)
    }

    private func hide() {
        settling?.cancel()
        glance(byItself: false)
        follower.drop(parts)
        for layer in mends + [mover].compactMap({ $0 }) { follower.drop(layer) }
        if panel.isVisible { panel.orderOut(nil) }
    }

    private func stop() {
        hide()
        guard recording.stop() else { return }
        (hasPicture, shownPath, shownIn) = (false, nil, nil)
        // The windows are looked at anew before the next one, however soon that is.
        looks = WindowLooks()
        picture.contents = nil
    }

    // MARK: Recording

    /// The Dock, and what this app has at the Dock: its lines, the colour behind the Dock and the cover.
    /// None of them is behind the Dock. Nor is anything that is in front of it, whoever has it there:
    /// that is in front of the cover too and seen there itself, so in the cover it would be seen twice.
    /// What a screenshot's selection dims was dimmed once more in the gaps, and stayed so in the screenshot.
    private func windowsToLeaveOut(near strip: CGRect) -> Set<CGWindowID> {
        guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]],
              let screen = NSScreen.screens.first?.frame else { return [] }
        var isOurs: [pid_t: Bool] = [ProcessInfo.processInfo.processIdentifier: true]
        // The window server counts from the top of the first screen.
        let listed = CGRect(x: strip.minX, y: screen.maxY - strip.maxY, width: strip.width, height: strip.height)
        var ids = Self.leftOut(of: windows, near: listed, dock: DockWatcher.dockPID, level: Int(CGWindowLevelForKey(.dockWindow))) { owner in
            // Another copy of this app may be running, with lines of its own.
            if isOurs[owner] == nil {
                isOurs[owner] = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == Bundle.main.bundleIdentifier
            }
            return isOurs[owner] == true
        }
        ids.insert(CGWindowID(panel.windowNumber))
        return ids
    }

    /// The windows of others that are in front of the Dock at `strip` right now, going by those on the screen
    /// only: a list that takes a tenth of the time of the one with every window, so it can be had far more often.
    private func arrivals(near strip: CGRect) -> Set<CGWindowID> {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let screen = NSScreen.screens.first?.frame else { return [] }
        let listed = CGRect(x: strip.minX, y: screen.maxY - strip.maxY, width: strip.width, height: strip.height)
        return Self.arrivals(of: windows, near: listed, level: Int(CGWindowLevelForKey(.dockWindow)))
    }

    /// Which of `windows` are above the Dock's `level` and at `strip` or close to it, whoever has them.
    nonisolated static func arrivals(of windows: [[String: Any]], near strip: CGRect, level: Int) -> Set<CGWindowID> {
        // The Dock's own and this app's are found by the look at all windows, wherever they are.
        leftOut(of: windows, near: strip, dock: nil, level: level) { _ in false }
    }

    /// Which of `windows`, as the window server lists them, are left out of a recording of `strip`, which is
    /// in the window server's coordinates: the Dock's, this app's at the Dock's `level`, and those of others
    /// that are above the Dock and reach into the strip or close to it.
    ///
    /// Not all that are above the Dock, wherever they are: each time the windows to leave out change, the
    /// system's recorder asks about every process that has one of them, once for each of those processes,
    /// at some 15 thousandths of a second a question. Every item in the menu bar is such a window. With
    /// those of twenty processes left out that kept it busy for nine seconds each time, many times
    /// an hour, and for a third of a second whenever the state of one of those processes changed.
    /// A window that is nowhere near the strip is not in the recording, left out or not.
    nonisolated static func leftOut(
        of windows: [[String: Any]], near strip: CGRect, dock: pid_t?, level: Int, isOurs: (pid_t) -> Bool
    ) -> Set<CGWindowID> {
        Set(windows.compactMap { window -> CGWindowID? in
            guard let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let owner = window[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            // The wallpaper may be the Dock's too, far below.
            if owner == dock { return layer > 0 ? id : nil }
            guard layer <= level + 2 else {
                let bounds = (window[kCGWindowBounds as String] as? [String: Any]).flatMap {
                    CGRect(dictionaryRepresentation: $0 as CFDictionary)
                }
                // One whose place is not told may be anywhere.
                return bounds.map { $0.intersects(strip.insetBy(dx: -nearness, dy: -nearness)) } ?? true ? id : nil
            }
            guard layer >= level - 1 else { return nil }
            return isOurs(owner) ? id : nil
        })
    }

    /// How close to the recorded strip a window of another app has to be to be left out. The strip gets
    /// a little thicker or thinner with the Dock between two looks at the windows.
    nonisolated static let nearness: CGFloat = 40

    /// Does what takes longest about a recording before the first one is needed.
    private func prepare(near strip: CGRect, on screen: NSScreen) {
        guard !recording.isPrepared, !recording.isChanging,
              looks.due(at: ProcessInfo.processInfo.systemUptime) == .all else { return }
        recording.prepare(on: screen, leavingOut: windowsToLeaveOut(near: strip))
    }

    private func keepRecording(_ strip: CGRect, on screen: NSScreen) {
        guard !recording.isChanging else { return }
        let now = ProcessInfo.processInfo.systemUptime
        var ids = recording.leftOut
        // Looking at all windows takes a while, so not every time. A recording that could not start, as with the
        // screen locked, is tried again as rarely.
        switch looks.due(at: now) {
        case .all:
            ids = windowsToLeaveOut(near: strip)
        case .onScreen where recording.isOn:
            // Only ever added here: what has left again is found by the look at all windows, so that a window
            // going to and fro at the strip's edge does not change the recording each time.
            ids.formUnion(arrivals(near: strip))
        default:
            guard recording.isOn else { return }
        }
        // As often as the screen is drawn.
        recording.keep(strip, on: screen, leavingOut: ids, upTo: 120)
    }

    /// The pointer has moved with its button down, so something may be on its way to the Dock: the picture
    /// of what is dragged is a window above the Dock from the moment the drag begins, and so is a panel of
    /// that kind that its user moves. The Dock is looked at once a second or less often while the pointer
    /// is not at it, and for as long such a window would be seen twice in the gaps. Looked for here it is
    /// left out before it gets there.
    func pointerDragged() { leaveOutArrivals() }

    /// Leaves out what has come in front of the Dock since the last look, if a glance is due.
    private func leaveOutArrivals() {
        guard recording.isOn, !recording.isChanging, let strip = recording.strip, let screen = NSScreen.screens.first,
              looks.glances(at: ProcessInfo.processInfo.systemUptime) else { return }
        let ids = recording.leftOut.union(arrivals(near: strip))
        if ids != recording.leftOut { recording.keep(strip, on: screen, leavingOut: ids, upTo: recording.rate) }
    }

    private func hear(_ event: StripRecording.Event) {
        switch event {
        case .picture(let buffer):
            guard let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.contents = surface
            CATransaction.commit()
            (hasPicture, picturedAt) = (true, ProcessInfo.processInfo.systemUptime)
        case .outdated:
            (hasPicture, picture.contents) = (false, nil)
        case .failed:
            break
        case .stopped(let byUser):
            hasPicture = false
            if byUser { BlockSwitch.shared.isOn = false }
            hide()
        }
    }
}
