import CoreGraphics
import DockPopup
import Foundation

/// What covers the Dock so that it looks like separate blocks, worked out for one look at it. It is told what
/// was seen and when, and looks at nothing itself, like `DockPresence`. `DockCover` has it on the screen.
struct BlockCover {
    /// How far the cover reaches beyond the bar, for the bar's shadow. What is recorded has to reach as far.
    static let margin: CGFloat = 6
    /// How far it reaches beyond the bar beside a block whose items may grow under the pointer, which then
    /// lie over the bar's edge: enough for the line at that edge, and next to nothing of an item.
    private static let marginBesideGrowingItems: CGFloat = 1
    /// How much of the bar's long sides is covered, for the line at its edge: see `Shape.trim`.
    private static let trim: CGFloat = 1
    /// How far the line may be from where it is thought to be. What follows the Dock is a step behind it in
    /// a picture now and then: at its first step away, which is seen late, and at its last ones as it
    /// arrives. Those are a point or two. Its bar is also thicker by as much while its items grow under the
    /// pointer, which is heard of a moment later. The mends have this much slack all the time, beside the
    /// items that have not grown: by the time the Dock is known to move, its line has been seen. Not for
    /// the steps in the middle of its way, which are too long for it.
    fileprivate static let slack: CGFloat = 2
    /// How long the Dock has to have been at its place before the cover is back to what it covers of a Dock
    /// at rest: what is seen of it is a picture or two behind what it says.
    private static let settleTime = 0.04
    /// The most strips there are of each kind, for whoever has a layer ready for each.
    static let mostMends = (inner: 3, outer: 2)

    /// What is to be on the screen. Everything is where it is once the Dock has arrived.
    struct Look {
        /// What is covered: the cuts, what the corners of the blocks leave free, and the line at the bar's edge.
        let path: CGPath
        /// Where an `EdgeMend` takes out that line, as the cover may not lie on it: the `inner` ones a line
        /// where the bar begins or further in, and the `outer` ones a line beyond it.
        let mends: (inner: [CGRect], outer: [CGRect])
        /// The side that all of it slides out to, and how far from its place it is, in points, while the Dock is not
        /// followed.
        let side: DockEdge.Side
        let distance: CGFloat
        /// Where the folders, the Trash and the end of the bar are seen a little further from the apps than they are:
        /// see `EndMove`. Nil where they are seen where they are.
        let moved: EndMove.Place?
        /// Set while the Dock may only just have come to rest: how long to wait before the next look, and the
        /// scene to look with then. Nothing may be heard of a Dock that has come to rest.
        let next: (wait: TimeInterval, scene: DockScene)?
    }

    /// How the blocks are made on a Dock.
    fileprivate struct Shape: Equatable {
        /// How far a block reaches beyond its items where the Dock is cut, and how round its corners are.
        let inset: CGFloat
        let radius: CGFloat
        /// Whether the two ends of the Dock are covered as well, whose own corners are then under the cover.
        /// That can only make them rounder than they are.
        let roundsEnds: Bool
        /// The bar has a line all along its edge, which a corner made by the cover has not got: a block would
        /// have it at its straight sides only. This is how much of the bar's long sides is covered as well, so
        /// that no side of a block has it. Not where items have grown as far as the edge: see `grownAtEdge`.
        let trim: CGFloat
        /// How far beyond the bar the cover reaches beside a block, at its corners, which is not the whole
        /// margin where items grow under the pointer: they reach beyond the bar there.
        let beside: CGFloat
        /// Whether the side that faces the middle of the screen is left to an `EdgeMend`, which takes the line
        /// out there: nothing is covered along it, and the blocks reach as far as the mended bar does, so that
        /// their corners meet it. Only where that line is to be taken out at all.
        let mends: Bool
        /// How far the bar may be from where it should be, while the Dock moves. At the side by the screen's
        /// edge, which no item grows across, that much more of the bar is covered, and all there is between
        /// the bar and the screen's edge. The other side is the mend's, and without one there is no slack.
        let slack: CGFloat
    }

    /// Whether the system has what a mend takes: see `EdgeMend`.
    private let canMend: Bool
    /// When the Dock was last away from its place, or about to leave it.
    private var movedAt = -TimeInterval.infinity
    /// What the cover was last worked out from, and the cover. Working it out takes long for something
    /// that is asked for as often as the screen is drawn, and the Dock is mostly where it was.
    private var worked: (geometry: DockGeometry, shape: Shape, opens: CGFloat, path: CGPath, moved: EndMove.Place?)?

    init(canMend: Bool) { self.canMend = canMend }

    /// What covers the Dock of this `scene`, or nil when nothing does, as when it is away or is not to be cut.
    /// `cut` is what `blocks` come to on it.
    ///
    /// `followed` is how far the Dock is from its place, in points, by its own word, and nil while it is not
    /// followed. That and the time are only asked for where they matter. The time is that of the look at the
    /// cover, and not the scene's, which may be an old one: see `Look.next`.
    ///
    /// `room` is the screen and how many pixels a point has there, for the end of the Dock to be seen further along.
    /// Without it nothing is seen anywhere else than it is.
    mutating func look(
        at time: () -> TimeInterval, _ scene: DockScene, _ blocks: BlockLook, _ cut: BlockLook.Drawn,
        in room: (screen: CGRect, scale: CGFloat)? = nil, followed: () -> CGFloat?
    ) -> Look? {
        guard cut.covers, let geometry = scene.slide.carried?.cut(for: blocks, cut) else { return nil }
        // Whether the Dock is there or yet to come, and not leaving.
        let stays = !scene.slide.isLeaving
        let isAwaited = scene.slide.places == nil
        // How far from its place it is now, as far as the time tells: that is what this goes by while the Dock
        // is not followed.
        // The cover of one that is yet to come is out of sight with all that it has beyond the bar.
        let distance = geometry.distance(away: scene.slide.carriedAway) + (isAwaited ? Self.margin : 0)
        // The line at the edge that items grow across is taken out there, and not covered.
        let mends = blocks.trimsEdge && scene.isMagnified && canMend
        // For what the cover itself takes of the bar, at the edge by the screen: the mends have theirs always.
        var slack: CGFloat = 0
        var next: (wait: TimeInterval, scene: DockScene)?
        if mends {
            // At rest under the pointer the Dock stays where it is. Otherwise it may be a step from where it
            // is thought to be: on its way, or once the pointer has left it, when it sets off any moment.
            let now = time()
            if !stays || (followed() ?? distance) != 0 { movedAt = now }
            let wait = Self.settleTime - (now - movedAt)
            if wait > 0 { slack = Self.slack }
            // The cover is to take no more of a Dock that has come to rest than it has to.
            if wait > 0, stays, !isAwaited {
                var rested = scene
                rested.slide.away = 0
                next = (wait + 0.005, rested)
            }
        }
        let shape = Shape(
            inset: geometry.inset(taking: blocks.padding), radius: geometry.thickness * blocks.corner, roundsEnds: blocks.roundsEnds,
            trim: blocks.trimsEdge ? Self.trim : 0, beside: scene.isMagnified ? Self.marginBesideGrowingItems : Self.margin,
            mends: mends, slack: slack
        )
        // Not while items grow, which changes how far they are from each other, and reach beyond the bar. Nor where
        // the bar's own corners are seen at its end, with what is behind the Dock beside them: that would be moved too.
        // And only for places that the Dock gave.
        let opens = canMend && geometry.isMeasured && !scene.isMagnified && blocks.roundsEnds && blocks.trimsEdge ? room?.scale ?? 0 : 0
        if worked?.shape != shape || worked?.geometry != geometry || worked?.opens != opens {
            var (seen, moved) = (geometry, EndMove.Place?.none)
            // By whole pixels, or icons would be a blur.
            let more = opens > 0 ? (geometry.lackAtFolders(inset: shape.inset) * opens).rounded() / opens : 0
            if more > 0, let screen = room?.screen {
                let opened = geometry.opened(by: more)
                moved = opened.move(by: more, in: screen)
                if moved != nil { seen = opened }
            }
            worked = (geometry, shape, opens, seen.cover(shape), moved)
        }
        // Gaps that are too narrow leave nothing to cover.
        guard let path = worked?.path, !path.isEmpty else { return nil }
        return Look(
            path: path,
            // Only a Dock that comes in is ahead of what follows it, or one that gets thicker where it is.
            mends: mends ? (geometry.mends(grown: stays), stays ? geometry.outerMends() : []) : ([], []),
            side: geometry.side, distance: distance, moved: worked?.moved, next: next
        )
    }
}

extension DockGeometry {
    /// Where the Dock is cut into blocks: its gaps, less the room that the blocks on both sides take
    /// beyond their items, which is `inset` beyond an app's place. They take less of a gap that is too narrow
    /// for all of it, and a gap that is narrower than the least to leave open is no cut.
    ///
    /// The place of a line of the Dock's own is a little narrower than a small gap, and a folder after it is wider than
    /// an app. In front of the folders the Dock is seen `opened` by as much, where it can be. What is short then is shared by the blocks and the cuts around it, see `shared`: all in one place it
    /// would be seen, as a narrower cut or as a picture that is not in the middle of its block.
    func cuts(inset: CGFloat) -> [CGRect] { parts(inset: inset).map { axes.onScreen($0.cut) } }

    /// The cuts along the Dock, each with what the block in front of it and the one after it would take of
    /// the gap and do not: for the room in the gap, or for a line of the Dock's own in it. Less than nothing where
    /// they take more.
    fileprivate func parts(inset: CGFloat) -> [(cut: DockRect, lackBefore: CGFloat, lackAfter: CGFloat)] {
        let gaps = gaps(inset: inset)
        let less = Self.shared(gaps.map(\.short))
        return gaps.enumerated().map { index, gap in
            let (space, wanted) = (gap.space, gap.wanted)
            var (before, after) = (wanted.before - less[index], wanted.after - less[index + 1])
            let room = space.length - Self.leastCut
            if before + after > room {
                // Both give way, by as large a share of what they would take.
                let share = room / (before + after)
                (before, after) = (before * share, after * share)
            }
            var (from, to) = (space.start + before, space.end - after)
            // A line of the Dock's own in this gap is under the cut, wherever in the gap it is.
            for line in gap.lines { (from, to) = (min(from, line.start), max(to, line.end)) }
            return (space.along(from: from, to: to), wanted.before - (from - space.start), wanted.after - (space.end - to))
        }
    }

    /// The gaps where the Dock can be cut, along it, each with the Dock's own lines in it, what the blocks in front of
    /// it and after it would take of it, and how much it is `short` of leaving as much open as a small gap does, where
    /// it is only the place of such a line.
    private func gaps(
        inset: CGFloat
    ) -> [(space: DockRect, lines: [DockRect], wanted: (before: CGFloat, after: CGFloat), short: CGFloat)] {
        // A small gap is half as long as an item at rest, which most are: one that comes or goes with its app is
        // shorter for a moment, and some are longer under the pointer.
        let lengths = items.map { axes.atDock($0.frame).length }.sorted()
        let small = lengths.isEmpty ? 0 : lengths[lengths.count / 2] / 2
        let ownLines = ownLines.map(axes.atDock)
        return spaces.map(axes.atDock).filter { $0.length >= Self.leastCut }.sorted { $0.start < $1.start }.map { space in
            let lines = ownLines.filter { $0.start >= space.start - 0.5 && $0.end <= space.end + 0.5 }
            let wanted = (before: inset + bulge(at: space.start), after: inset + bulge(at: space.end))
            // Only the line's place, without a gap next to it.
            guard !lines.isEmpty, space.length < small * 1.25 else { return (space, lines, wanted, 0) }
            // What the pictures on both sides need more than an app's counts as well. How much room the blocks take
            // does not: they take it of every gap.
            return (space, lines, wanted, max(small + wanted.before + wanted.after - 2 * inset - space.length, 0))
        }
    }

    /// How much further from the apps the folders and the Trash have to be for the cut in front of them to be like one
    /// at a small gap, with as much room in the blocks on both sides of it. 0 where that is so already.
    func lackAtFolders(inset: CGFloat) -> CGFloat {
        guard let place = foldersPlace.map(axes.atDock) else { return 0 }
        return gaps(inset: inset).first { $0.space.start - 0.5 < place.start && place.end < $0.space.end + 0.5 }?.short ?? 0
    }

    /// This Dock as it is seen with the folders and the Trash `more` further from the apps, and the end of the bar with
    /// them: the place of the Dock's line in front of them is that much longer. See `BlockCover.Look.moved`.
    func opened(by more: CGFloat) -> DockGeometry {
        guard more > 0, let foldersPlace else { return self }
        let line = axes.atDock(foldersPlace)
        func stretched(_ rect: CGRect) -> CGRect {
            var place = axes.atDock(rect)
            place.length += more
            if axes.runsDown { place.start -= more }
            return axes.onScreen(place)
        }
        /// Only what comes after the line.
        func moved(_ rect: CGRect) -> CGRect {
            var place = axes.atDock(rect)
            guard axes.runsDown ? place.end < line.start + 0.5 : place.start > line.end - 0.5 else { return rect }
            place.start += axes.runsDown ? -more : more
            return axes.onScreen(place)
        }
        var geometry = self
        geometry.bar = stretched(bar)
        geometry.foldersPlace = stretched(foldersPlace)
        geometry.spaces = spaces.map { $0.insetBy(dx: -0.5, dy: -0.5).contains(foldersPlace) ? stretched($0) : moved($0) }
        for index in items.indices { geometry.items[index].frame = moved(items[index].frame) }
        geometry.bulges = bulges.map { Bulge(frame: moved($0.frame), amount: $0.amount) }
        return geometry
    }

    /// How much less each block reaches beyond its items, at both its ends alike, where the cuts between them are
    /// `short` of so much room. The cuts keep the rest of it. What is asked of a block at one end is made up for at its
    /// other end by the next one, which so takes a little more, and so on, less each time: no cut and no block
    /// is far from what it would be. The least squares of all of these, with those of the cuts counted
    /// four times, as two cuts are more easily compared than the room in two blocks.
    static func shared(_ short: [CGFloat]) -> [CGFloat] {
        let weight: CGFloat = 4
        var less = [CGFloat](repeating: 0, count: short.count + 1)
        guard short.contains(where: { $0 > 0 }) else { return less }
        // Each block against its neighbours: a row of equations with three unknowns each, solved from end to end.
        var (factors, sums) = (less, less)
        for index in less.indices {
            let hasBefore = index > 0, hasAfter = index < short.count
            let own = 1 + (hasBefore ? weight : 0) + (hasAfter ? weight : 0) - (hasBefore ? weight * factors[index - 1] : 0)
            let sum = weight * ((hasBefore ? short[index - 1] - sums[index - 1] : 0) + (hasAfter ? short[index] : 0))
            (factors[index], sums[index]) = (weight / own, sum / own)
        }
        for index in less.indices.reversed() {
            less[index] = sums[index] - (index < short.count ? factors[index] * less[index + 1] : 0)
        }
        return less
    }
}

extension DockGeometry {
    /// What has to be moved `by` so much for a Dock that is `opened` by it, which this is. Nil where the end of the bar
    /// would be too near the end of the `screen`.
    fileprivate func move(by more: CGFloat, in screen: CGRect) -> EndMove.Place? {
        let (bar, screen) = (axes.atDock(bar), axes.atDock(screen))
        guard let place = foldersPlace.map(axes.atDock), bar.start - BlockCover.margin > screen.start,
              bar.end + BlockCover.margin < screen.end,
              let line = ownLines.map(axes.atDock).first(where: { $0.start > place.start - 0.5 && $0.end < place.end + 0.5 }) else { return nil }
        // The Dock's line itself stays where it is, under the cut: what is moved is what comes after it, and begins
        // that much further on. There is only bar there, and mostly the cover on it. It ends under the cover, just
        // beyond the bar. On whole points, as it is made of the pixels behind it. At the bar's long sides the cover lies
        // on the last of the bar.
        let before = more.rounded(.up) + 1
        let (near, far) = (bar.near.rounded(.up), bar.far.rounded(.down))
        let frame = axes.runsDown
            ? DockRect(from: (bar.start - 2).rounded(.down), to: (line.start - more).rounded(.down) + before, near: near, far: far)
            : DockRect(from: (line.end + more).rounded(.up) - before, to: (bar.end + 2).rounded(.up), near: near, far: far)
        return EndMove.Place(frame: axes.onScreen(frame), before: before, by: more)
    }
}

private extension DockGeometry {
    /// The bar goes on for about half a point beyond the place the Dock gives for its row of items. A pixel
    /// of its edge may lie there whole.
    static let edgeReach: CGFloat = 1.5

    /// How much further a block reaches beyond the place of the item that ends or begins at `edge` along the
    /// Dock, for that item's picture: see `bulges`.
    func bulge(at edge: CGFloat, within reach: CGFloat = 0.5) -> CGFloat {
        bulges.first { bulge in
            let place = axes.atDock(bulge.frame)
            return abs(place.start - edge) < reach || abs(place.end - edge) < reach
        }?.amount ?? 0
    }

    /// Where the bar is taken to end at the side that faces the middle of the screen, while the line at that
    /// edge is taken out by an `EdgeMend`: where the line begins, which is the whole point next to the bar.
    /// In from the screen's edge, which is at a whole point itself.
    var mendedEdge: CGFloat { (axes.atDock(bar).far + 1).rounded(.up) }

    /// Where an `EdgeMend` lies: all along the bar, from `mendedEdge` twice as far into the bar as the line
    /// may reach. The first half shows the second.
    ///
    /// `slack` is how much further into the bar the line may be than where it should be, and is still taken
    /// out: the first half is that much wider, and shows what is as much further in. Only into the bar, so
    /// that the bar begins where it did. A line that is further out is for `outerMends`.
    private func mended(slack: CGFloat) -> DockRect {
        let bar = axes.atDock(bar)
        // From there to where all is bar: a point, or two for a bar that ends between two.
        let width = 2 * (mendedEdge - bar.far.rounded(.down) + slack)
        return DockRect(start: bar.start, length: bar.length, near: mendedEdge - width, depth: width)
    }

    /// The mend with its slack, in the strips it is made of along the bar. An item that has grown is nearer
    /// the edge than the others, or across it, and would be seen with a second outline in a strip that shows
    /// what is some points further in: along such items, see `grownAlong`, the mend has no slack. Beside the
    /// others there is only bar that far in, and the slack is not seen. Unless they are no longer `grown`:
    /// once the pointer has left the Dock they are on their way back to their size, and nothing tells how far.
    func mends(grown: Bool) -> [CGRect] {
        let whole = mended(slack: BlockCover.slack)
        guard grown, let grown = grownAlong else { return [axes.onScreen(whole)] }
        let (start, end) = (whole.start, whole.end)
        let from = min(max(grown.start, start), end), to = min(max(grown.end, start), end)
        return [whole.along(from: start, to: from), mended(slack: 0).along(from: from, to: to), whole.along(from: to, to: end)]
            .filter { $0.length > 0 }.map(axes.onScreen)
    }

    /// Where the mends lie that take out a line beyond the bar: one that is up to the slack further out than
    /// it should be, as it is when what follows a Dock that comes in is a step behind it. From `mendedEdge`
    /// twice as far out, and the half next to the bar shows the other, which is the ground. So the bar begins
    /// where it is thought to, wherever it is. Not along the items that have grown, see `grownAlong`, which
    /// may lie across the edge.
    func outerMends() -> [CGRect] {
        let bar = axes.atDock(bar)
        let whole = DockRect(start: bar.start, length: bar.length, near: mendedEdge, depth: 2 * BlockCover.slack)
        guard let grown = grownAlong else { return [axes.onScreen(whole)] }
        let (start, end) = (whole.start, whole.end)
        let from = min(max(grown.start, start), end), to = min(max(grown.end, start), end)
        return [whole.along(from: start, to: from), whole.along(from: to, to: end)].filter { $0.length > 0 }.map(axes.onScreen)
    }

    /// Along the Dock, from the first to the last of the items that have grown at all, and a little further
    /// at both ends. Nil while none has.
    var grownAlong: (start: CGFloat, end: CGFloat)? {
        let grown = grown.map(axes.atDock)
        guard let first = grown.map(\.start).min(), let last = grown.map(\.end).max() else { return nil }
        return (first - 6, last + 6)
    }

    /// Everything that is not a block: the cuts themselves and what the round corners of the blocks leave free,
    /// from the screen's edge to the margin beyond the bar.
    func cover(_ shape: BlockCover.Shape) -> CGPath {
        let (margin, trim, slack) = (BlockCover.margin, shape.trim, shape.slack)
        let bar = axes.atDock(bar)
        let parts = parts(inset: shape.inset)
        let cuts = parts.map(\.cut)
        // Where the blocks reach to with a mend along their edge, towards the middle of the screen.
        let mended = shape.mends ? mendedEdge : nil
        func path(_ rect: DockRect) -> CGPath { CGPath(rect: axes.onScreen(rect), transform: nil) }
        func path(_ rect: DockRect, corner: CGFloat) -> CGPath {
            CGPath(roundedRect: axes.onScreen(rect), cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        // Where each block begins and ends along the Dock.
        let ends = [bar.start] + cuts.flatMap { [$0.start, $0.end] } + [bar.end]
        // The two ends of the Dock have the line as well. The other ends of the blocks are made by the cover.
        func reach(of block: Int, by start: CGFloat, _ end: CGFloat) -> (start: CGFloat, end: CGFloat) {
            (ends[2 * block] + (block == 0 ? start : 0), ends[2 * block + 1] - (2 * block + 2 == ends.count ? end : 0))
        }
        // The bar goes on further beyond its first and last item than a block does beyond its items at a cut.
        // Where the cover makes the ends of the Dock as well, it makes them that much nearer, so that the
        // first and the last block have as much room at both their ends. A Dock in one piece has that as it is.
        // By the pictures of the first and the last item, as at a cut: the Trash is narrow, see `bulges`.
        // And less by what the block could not take at its cut, for as much room at both its ends.
        let makesEnds = shape.roundsEnds && !cuts.isEmpty
        let head = shape.inset + bulge(at: bar.start + endRoom, within: 1.5) - (parts.first?.lackBefore ?? 0)
        let tail = shape.inset + bulge(at: bar.end - endRoom, within: 1.5) - (parts.last?.lackAfter ?? 0)
        let more = makesEnds ? max(endRoom - head - trim, 0) : 0
        let moreAtTail = makesEnds ? max(endRoom - tail - trim, 0) : 0
        let blocks = (0..<ends.count / 2).map { index -> CGPath in
            let (start, end) = reach(of: index, by: trim + more, trim + moreAtTail)
            let rect = DockRect(from: start, to: max(end, start), near: bar.near + trim + slack, far: mended ?? bar.far - trim)
            return path(rect, corner: max(min(shape.radius, rect.length / 2, rect.depth / 2), 0))
        }
        /// From the screen's edge to `margin` beyond the bar, where its shadow is, between `start` and `end`.
        func band(from start: CGFloat, to end: CGFloat, margin: CGFloat) -> CGPath {
            path(DockRect(from: start, to: end, near: 0, far: bar.far + margin))
        }
        /// What the block leaves free of the band between `start` and `end`.
        func free(from start: CGFloat, to end: CGFloat, of block: Int) -> CGPath {
            band(from: start, to: end, margin: shape.beside).subtracting(blocks[block])
        }
        var cover: CGPath = CGMutablePath()
        for (index, cut) in cuts.enumerated() {
            // No further than the blocks on both sides reach: beyond them is another cut.
            cover = cover.union(band(from: cut.start, to: cut.end, margin: margin))
                .union(free(from: max(cut.start - shape.radius, ends[2 * index]), to: cut.start, of: index))
                .union(free(from: cut.end, to: min(cut.end + shape.radius, ends[2 * index + 3]), of: index + 1))
        }
        if shape.roundsEnds, let last = ends.last {
            // The bar's shadow goes around its ends too.
            cover = cover.union(free(from: ends[0] - margin, to: min(ends[0] + more + shape.radius, ends[1]), of: 0))
                .union(free(from: max(last - moreAtTail - shape.radius, ends[ends.count - 2]), to: last + margin, of: blocks.count - 1))
        }
        /// The picture of an item that has grown, `spare` longer at both ends along the Dock and as much further
        /// towards the middle of the screen.
        func picture(_ item: DockRect, spare: CGFloat) -> CGPath {
            let rect = DockRect(
                start: item.start - spare, length: item.length + 2 * spare, near: item.near, depth: item.depth + spare
            )
            // An icon's corners begin to curve earlier than a circle of their size does.
            return path(rect, corner: min(rect.length, rect.depth) * 0.25)
        }
        // Nothing of the cover lies on an item that has grown beyond the bar, with room to spare: what is
        // drawn here is on the screen a frame after the Dock's own for one frame in five or so, however soon
        // the Dock is asked, and would then lie on an item that has moved.
        for item in grown { cover = cover.subtracting(picture(axes.atDock(item), spare: 4)) }
        if trim > 0 {
            var edges: CGPath = CGMutablePath()
            for (index, block) in blocks.enumerated() {
                // The line is where the bar ends, which is a little beyond where the Dock says its items are.
                let (start, end) = reach(of: index, by: -Self.edgeReach, -Self.edgeReach)
                let whole = DockRect(
                    from: start, to: end, near: slack > 0 ? 0 : bar.near - Self.edgeReach, far: mended ?? bar.far + Self.edgeReach
                )
                edges = edges.union(path(whole).subtracting(block))
            }
            // Items that have grown as far as the line lie across it and move with the pointer. A cover cut
            // to each of them is behind them for that frame, and seen on them as a light line that flickers.
            // So where the line is not mended, it is left open from the first of them to the last, between them
            // too: steady, and the Dock's own. The rest of it stays covered.
            if !shape.mends, let open = grownAtEdge { edges = edges.subtracting(CGPath(rect: open, transform: nil)) }
            cover = cover.union(edges)
        }
        return cover
    }

    /// Along the bar's edge that faces the middle of the screen, from the first to the last of the items that
    /// have grown as far as that edge or nearly so, and a little further at both ends: to the middle of the
    /// room between such an item and its neighbour. Nil while none has.
    var grownAtEdge: CGRect? {
        let close: CGFloat = 3
        let edge = axes.atDock(bar).far
        let reaching = grown.map(axes.atDock).filter { $0.far > edge - close }
        guard let first = reaching.map(\.start).min(), let last = reaching.map(\.end).max() else { return nil }
        // An item's place is about a quarter longer than its picture.
        let spare = max(4, reaching.map(\.length).reduce(0, +) / CGFloat(reaching.count) * 0.12)
        return axes.onScreen(DockRect(from: first - spare, to: last + spare, near: edge - close, far: edge + close))
    }
}
