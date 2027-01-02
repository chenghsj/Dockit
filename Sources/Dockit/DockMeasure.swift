import AppKit
import DockPopup
import DockitCore

/// What the Dock itself says about where its items are. It only says so with the permission
/// under Accessibility, and is right at any size of the Dock, where working it out is not.
struct DockMeasure: Equatable {
    struct Place: Equatable {
        enum Kind: Equatable { case item(URL?), spacer, separator }

        let kind: Kind
        /// Along the Dock, in the coordinates of `NSScreen`: from the left, or from the bottom for a Dock at a side.
        let start: CGFloat
        let length: CGFloat
    }

    /// Where the row of items begins along the Dock, and how long it is.
    let start: CGFloat
    let length: CGFloat
    /// How far the row reaches in from the screen's edge. The Dock's own place across is not used:
    /// it reports a place outside the screen while it is away.
    let thickness: CGFloat
    let places: [Place]

    /// When the Dock last gave no answer. It is left alone for a while then: every question waits for it,
    /// on the main thread, and they come many times a second while the pointer is at the Dock.
    @MainActor private static var failedAt = -Double.infinity
    private static let patience = 0.3
    /// The places that were last read, each with what the Dock answers for it by: see `hasMoved`.
    @MainActor private static var asked: (places: [Place], items: [AXUIElement]) = ([], [])

    /// How thick the row is, when the Dock says `row` for it and its items are as far across as `items` say.
    ///
    /// The Dock gives the row in whole points, each of its two sides rounded by itself. So while the Dock slides
    /// in or its items grow, the row is a point thicker or thinner from one moment to the next, though the bar
    /// stays as it is. The items are given as they are, to a fraction of a point, and one that has not grown
    /// is as far across as the row: the row is that, to the whole point, which is what it is at rest.
    static func thickness(row: CGFloat, items: [CGFloat]) -> CGFloat {
        guard let least = items.min() else { return row }
        let steady = least.rounded()
        // Not when the items say something else altogether, as when all of them have grown.
        return abs(steady - row) <= 1 ? steady : row
    }

    /// Nil without the permission, or while the Dock does not answer, as when it is starting again.
    @MainActor static func read(side: DockEdge.Side, screen: CGRect) -> DockMeasure? {
        let start = ProcessInfo.processInfo.systemUptime
        guard start - failedAt > 1 else { return nil }
        var hasAnswered = false
        let measure = ask(side: side, screen: screen, until: start + patience, hasAnswered: &hasAnswered)
        if !hasAnswered { failedAt = start }
        return measure
    }

    @MainActor private static func ask(side: DockEdge.Side, screen: CGRect, until deadline: TimeInterval, hasAnswered: inout Bool) -> DockMeasure? {
        guard Permissions.shared.mayReadDock, let dock = DockWatcher.dockPID else { return nil }
        let app = AXUIElementCreateApplication(dock)
        // Never waits long for it. This is on the main thread.
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let list = (value(app, kAXChildrenAttribute) as? [AXUIElement])?.first,
              let row = frame(of: values(list, [kAXPositionAttribute, kAXSizeAttribute])),
              let children = value(list, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        // A Dock that has just started has all its items at one point, until it first shows.
        guard row.width > 0, row.height > 0 else {
            hasAnswered = true
            return nil
        }
        let names = [kAXPositionAttribute, kAXSizeAttribute, kAXSubroleAttribute, kAXURLAttribute]
        var isLate = false
        var items: [AXUIElement] = []
        var across: [CGFloat] = []
        let places: [Place] = children.compactMap { child in
            // All of it together gets no more time than this, however many items do not answer.
            guard !isLate, ProcessInfo.processInfo.systemUptime < deadline else {
                isLate = true
                return nil
            }
            let found = values(child, names)
            guard let frame = frame(of: found), found.count == names.count else { return nil }
            let kind: Place.Kind = switch found[2] as? String {
            case "AXSpacerDockItem": .spacer
            case "AXSeparatorDockItem": .separator
            // The Dock may still name our apps by the data folder's former path.
            default: .item((found[3] as? URL).map { URL(fileURLWithPath: DataFolder.inUse.updated($0.path)) })
            }
            items.append(child)
            let place = atDock(frame, side: side, screen: screen)
            if case .item = kind { across.append(place.depth) }
            return Place(kind: kind, start: place.start, length: place.length)
        }
        guard !isLate, !places.isEmpty else { return nil }
        hasAnswered = true
        asked = (places, items)
        let whole = atDock(row, side: side, screen: screen)
        return DockMeasure(
            start: whole.start, length: whole.length, thickness: thickness(row: whole.depth, items: across), places: places
        )
    }

    /// Where a frame is that the Dock gives, which counts from the top of the screen. How far in that is counts
    /// for nothing: see `thickness`.
    static func atDock(_ frame: CGRect, side: DockEdge.Side, screen: CGRect) -> DockRect {
        let frame = CGRect(x: frame.minX, y: screen.maxY - frame.maxY, width: frame.width, height: frame.height)
        return DockAxes(side: side, screen: screen).atDock(frame)
    }

    /// Whether the item at `along`, in the coordinates of the places, is somewhere else than when the places
    /// were last read: under the pointer, that is whether the Dock has moved the items that grow there.
    /// One question to the Dock where reading all the places takes one for each item, so the places are
    /// only read when they have changed.
    @MainActor static func hasMoved(at along: CGFloat, side: DockEdge.Side, screen: CGRect) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - failedAt > 1, !asked.items.isEmpty else { return false }
        func distance(_ place: Place) -> CGFloat { max(place.start - along, along - place.start - place.length, 0) }
        guard let index = asked.places.indices.min(by: { distance(asked.places[$0]) < distance(asked.places[$1]) }) else { return false }
        guard let frame = frame(of: values(asked.items[index], [kAXPositionAttribute, kAXSizeAttribute])) else {
            failedAt = now
            return false
        }
        let place = atDock(frame, side: side, screen: screen)
        return abs(place.start - asked.places[index].start) > 0.01 || abs(place.length - asked.places[index].length) > 0.01
    }

    /// Whether the Dock has minimized windows at its right side. Nil without the permission or an answer.
    @MainActor static func hasMinimizedWindows() -> Bool? {
        guard Permissions.shared.mayReadDock, let dock = DockWatcher.dockPID else { return nil }
        let app = AXUIElementCreateApplication(dock)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let list = (value(app, kAXChildrenAttribute) as? [AXUIElement])?.first,
              let items = value(list, kAXChildrenAttribute) as? [AXUIElement], !items.isEmpty else { return nil }
        // From the end, where they are. The Dock answers for all of its items or for none.
        for item in items.reversed() {
            guard let kind = value(item, kAXSubroleAttribute) as? String else { return nil }
            if kind == "AXMinimizedWindowDockItem" { return true }
            if kind == "AXSeparatorDockItem" { break }
        }
        return false
    }

    private static func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// All at once, which takes the Dock a fraction of the time of asking for each.
    private static func values(_ element: AXUIElement, _ names: [String]) -> [AnyObject] {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values) == .success else { return [] }
        return values as? [AnyObject] ?? []
    }

    private static func frame(of values: [AnyObject]) -> CGRect? {
        guard values.count >= 2, CFGetTypeID(values[0]) == AXValueGetTypeID(), CFGetTypeID(values[1]) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(values[0] as! AXValue, .cgPoint, &origin),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}

extension DockGeometry {
    /// From what the Dock says. `endsWithGap` is whether a gap sets running apps apart at the end.
    /// `folderShare` is how much of its square the picture of the folder at this URL takes along the Dock, where
    /// that is known: see `bulges`.
    init(
        measure: DockMeasure, side: DockEdge.Side = .bottom, endsWithGap: Bool, screen: CGRect,
        folderShare: (URL) -> CGFloat? = { _ in nil }
    ) {
        let thickness = measure.thickness
        let axes = DockAxes(side: side, screen: screen)
        func rect(_ start: CGFloat, _ length: CGFloat, from near: CGFloat, depth: CGFloat) -> CGRect {
            axes.onScreen(DockRect(start: start, length: length, near: near, depth: depth))
        }
        self.axes = axes
        isMeasured = true
        bar = rect(measure.start, measure.length, from: Self.barMargin, depth: thickness)
        items = measure.places.compactMap { place in
            guard case .item(let url?) = place.kind else { return nil }
            return Item(url: url, frame: rect(place.start, place.length, from: 0, depth: measure.barReach))
        }
        if let first = measure.places.map(\.start).min(), let last = measure.places.map({ $0.start + $0.length }).max() {
            endRoom = max(min(first - measure.start, measure.start + measure.length - last), 0)
        }
        // The middle of a line's place is where the line is.
        func line(at index: Int) -> CGRect {
            let place = measure.places[index]
            let reach = max(3, place.length * 0.15)
            return rect(place.start + place.length / 2 - reach, 2 * reach, from: 0, depth: measure.barReach)
        }
        // The gaps, with the places of these lines among them.
        func gaps(with lines: [Int]) -> [CGRect] {
            Self.joined(measure.places.enumerated().filter { $1.kind == .spacer || lines.contains($0) }.map {
                rect($1.start, $1.length, from: 0, depth: measure.barReach)
            })
        }
        let separators = measure.places.indices.filter { measure.places[$0].kind == .separator }
        // A line of the Dock's own with a gap next to it would be the first thing in the block after that gap,
        // or the last in the one before: as when a gap sets apart apps without a place, and none is open.
        let touched = separators.filter { index in
            [index - 1, index + 1].contains { measure.places.indices.contains($0) && measure.places[$0].kind == .spacer }
        }
        // The last of its lines is in front of the folders and the Trash, which are a block of their own in a
        // Dock in blocks: that line's place is a gap as well.
        let cut = separators.filter { touched.contains($0) || $0 == separators.last }
        spaces = gaps(with: cut)
        ownLines = cut.map(line)
        foldersPlace = separators.last.map { rect(measure.places[$0].start, measure.places[$0].length, from: 0, depth: measure.barReach) }
        // The Trash is last, after that line. Whatever else has a place is taken for an app, as a folder is
        // that the Dock shows as a pile of what is in it.
        bulges = measure.places.enumerated().compactMap { index, place in
            guard case .item(let url) = place.kind else { return nil }
            let isTrash = index == measure.places.count - 1 && separators.last.map { $0 < index } == true
            guard let share = isTrash ? Self.trashShare : url.flatMap(folderShare) else { return nil }
            return Bulge(frame: rect(place.start, place.length, from: 0, depth: measure.barReach), amount: (place.length - Self.aroundIcon) * (share - Self.appShare) / 2)
        }
        // With suggested and recent apps the Dock has two lines of its own, the first in front of those.
        if separators.count > 1, let first = separators.first {
            recentsLine = line(at: first)
            spacesWithRecents = gaps(with: cut + [first])
        }
        // The last gap among the apps, which are in front of the Dock's own line.
        let apps = Array(measure.places.prefix { $0.kind != .separator })
        let gap = apps.lastIndex { $0.kind == .spacer }.map { last in apps[...last].reversed().prefix { $0.kind == .spacer } } ?? []
        let ends = gap.flatMap { [$0.start, $0.start + $0.length] }
        runningPlace = endsWithGap ? ends.min().flatMap { start in ends.max().map { start...$0 } } : nil
        // Items that are longer than the shortest one are growing under the pointer. What shows of an item
        // is a share of its length, a little nearer the middle of the screen than the middle of the bar,
        // and further that way as it grows: measured on a Dock at the right of the screen, see `shownShare`.
        let lengths = measure.places.compactMap { place in if case .item = place.kind { place.length } else { nil } }
        guard let least = lengths.min() else { return }
        grown = measure.places.compactMap { place in
            guard case .item = place.kind, place.length > least + 0.5 else { return nil }
            let shown = place.length * Self.shownShare(grownBy: place.length / least)
            let near = (thickness - least * Self.shownShare(grownBy: 1)) / 2 + 0.4 + (place.length - least) * 0.1
            return rect(place.start + (place.length - shown) / 2, shown, from: Self.barMargin + near, depth: shown)
        }
    }

    /// Where the marks for these items are: in the middle of each along the Dock, and across it between
    /// the item's picture and the edge of the bar that is at the screen's edge, as the Dock's own dots are.
    /// On whole points, or a small mark would be a blur.
    func marks(for items: [Item], style: IndicatorStyle) -> [(path: String, frame: CGRect)] {
        let bar = axes.atDock(bar)
        return items.map { item in
            let place = axes.atDock(item.frame)
            let along = (style.shape == .dot ? style.size : max(style.length * place.length, style.size)).rounded()
            let across = style.size.rounded()
            let from = (place.start + (place.length - along) / 2).rounded()
            // No closer to the bar's edge than a point, however thick, and no further in than a dot of the
            // Dock's own would be.
            let inset = min(max(4.5 - across / 2, 1), bar.depth - across).rounded()
            return (item.path, axes.onScreen(DockRect(start: from, length: along, near: bar.near + inset, depth: across)))
        }
    }

    /// Where the pictures of these lines are: squares as large as the bar is thick, across the middle of it and
    /// on whole points. Without those that have no gap in the Dock to be in, as while it does not have their app.
    func places(of lines: [DockLine]) -> [(line: DockLine, frame: CGRect)] {
        let bar = axes.atDock(bar)
        let side = thickness.rounded()
        return lines.compactMap { line in
            guard let middle = middle(of: line) else { return nil }
            let center = axes.point(along: middle, inwards: bar.near + bar.depth / 2)
            return (line, CGRect(x: (center.x - side / 2).rounded(), y: (center.y - side / 2).rounded(), width: side, height: side))
        }
    }

    /// Where `line` is along the Dock.
    private func middle(of line: DockLine) -> CGFloat? {
        // The line stays clear of the items on both sides, wherever in its gap it is put.
        let reach = (line.style.shape == .dot ? line.style.thickness + 1 : line.style.thickness / 2) + 2
        guard let path = line.path else {
            return runningPlace.map { place in
                axes.runsDown ? Self.place(from: place.upperBound, to: place.lowerBound, line.position, reach)
                    : Self.place(from: place.lowerBound, to: place.upperBound, line.position, reach)
            }
        }
        guard let index = items.firstIndex(where: { $0.path == path }) else { return nil }
        return index > 0
            ? gap(between: items[index - 1].frame, and: items[index].frame, at: line.position, margin: reach)
            : gap(before: items[index].frame, at: line.position, margin: reach)
    }

    /// How much longer an item's place along the Dock is than the square its icon is drawn in: 52 points for 48.
    private static let aroundIcon: CGFloat = 4
    /// How much of its square an app's picture takes, and how much the Trash's does, with its rim: see
    /// `pictureShare`. On a picture of the screen they are 38.6 points wide and 36, of 48.
    private static let appShare: CGFloat = 0.805
    private static let trashShare: CGFloat = 0.75

    /// How much of its square an icon's picture takes from side to side: by what of it is not see-through. A
    /// folder's is 0.92.
    /// Nil for an icon without a picture.
    static func pictureShare(of icon: NSImage, side: Int = 128) -> CGFloat? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap), let data = bitmap.bitmapData else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        // The first and the last column with something in it that is more there than not.
        let filled = (0..<side).filter { x in (0..<side).contains { y in data[(y * side + x) * 4 + 3] > 127 } }
        guard let first = filled.first, let last = filled.last else { return nil }
        return CGFloat(last - first + 1) / CGFloat(side)
    }

    /// How much of an item's place along the Dock its picture takes, for an item `ratio` times as long as
    /// one at rest: an app's icon leaves room around itself. Measured on pictures of the screen against the
    /// places the Dock gave at the same moment: 0.78 at rest, 0.77 up to 1.6 times, 0.80 from twice the length.
    static func shownShare(grownBy ratio: CGFloat) -> CGFloat {
        ratio < 1.05 ? 0.782 : 0.77 + 0.026 * min(max((ratio - 1.6) / 0.47, 0), 1)
    }

    /// A place in the gap that ends where an item begins: its middle, or `share` of the way through it,
    /// from 0 at what is in front of the gap to 1 at the item, and no closer than `margin` to either.
    /// For the first app, which has the Finder before it: that is not among the items.
    private func gap(before item: CGRect, at share: CGFloat, margin: CGFloat) -> CGFloat? {
        space(before: item).map { Self.place(from: ends(of: $0).first, to: ends(of: $0).last, share, margin) }
    }

    /// The gap that ends where an item begins.
    private func space(before item: CGRect) -> CGRect? {
        spaces.first { abs(ends(of: $0).last - ends(of: item).first) < 2 }
    }

    /// Where `rect` begins and ends along the Dock, in the order that the Dock's items are in.
    private func ends(of rect: CGRect) -> (first: CGFloat, last: CGFloat) {
        let place = axes.atDock(rect)
        return axes.runsDown ? (place.end, place.start) : (place.start, place.end)
    }

    /// The same Dock with the gaps that it is cut at, for `blocks` that come to `drawn` on it: without those that
    /// are left whole, and with the Dock's own line in front of the suggested and recent apps where that is cut.
    ///
    /// The order matters. Cutting at that line puts all of the gaps in anew, and the other two take some of
    /// them out: before it, they would have done so for nothing.
    func cut(for blocks: BlockLook, _ drawn: BlockLook.Drawn) -> DockGeometry {
        cut(atRecents: drawn.cutsRecents)
            .ends(cutsRunning: blocks.cutsAtRunning, lacksRunningGap: drawn.lacksRunningGap, cutsFolders: blocks.cutsAtFolders)
            .whole(before: drawn.whole)
    }

    /// The same Dock, cut at its own line in front of the suggested and recent apps as well, for a Dock in
    /// blocks that sets the apps without a place of their own apart: the line would be the first thing in
    /// their block otherwise. Its place counts as a gap. A line with a gap next to it is cut already.
    private func cut(atRecents cuts: Bool) -> DockGeometry {
        guard cuts, let recentsLine, !ownLines.contains(recentsLine) else { return self }
        var geometry = self
        geometry.spaces = spacesWithRecents
        geometry.ownLines.append(recentsLine)
        return geometry
    }

    /// The same Dock with its last two places as they were chosen. `cutsRunning` is whether the gap in front of
    /// the apps without a place is where the Dock is cut, and not one with a thin line in it, which is within
    /// a block. `cutsFolders` is whether it is cut at its own line in front of the folders and the Trash, and
    /// that line not left as it is, with those in the block before them.
    ///
    /// With no such app open the two are next to each other, and one place: cut when either is, as the Dock's
    /// line would be the first thing in a block otherwise. So it is where that gap is not in the Dock for now,
    /// which `lacksRunningGap` says: the folders would be in one block with the last category. Suggested and recent
    /// apps are between the two, and set apart by themselves.
    private func ends(cutsRunning: Bool, lacksRunningGap: Bool, cutsFolders: Bool) -> DockGeometry {
        var geometry = self
        func isIn(_ rect: CGRect, _ space: CGRect) -> Bool { space.insetBy(dx: -0.5, dy: -0.5).contains(rect) }
        if let place = foldersPlace, let index = spaces.firstIndex(where: { isIn(place, $0) }) {
            let isWithGap = axes.atDock(spaces[index]).length > axes.atDock(place).length + 1
            let isOnePlace = isWithGap || lacksRunningGap && recentsLine == nil
            if !cutsFolders, !(isOnePlace && cutsRunning) {
                geometry.spaces.remove(at: index)
                geometry.ownLines.removeAll { isIn($0, place) }
            }
        }
        // With such an app open, the gap is in front of it, and `runningGap` its middle.
        if !cutsRunning, let runningGap, let index = geometry.spaces.map(axes.atDock).firstIndex(where: {
            $0.start < runningGap && runningGap < $0.end
        }) {
            geometry.spaces.remove(at: index)
        }
        return geometry
    }

    /// The same Dock without the gaps in front of these items, for a Dock in blocks: it is cut at its gaps,
    /// and a gap with a thin line in it is within a block.
    private func whole(before paths: [String]) -> DockGeometry {
        let kept = items.filter { paths.contains($0.path) }.compactMap { space(before: $0.frame) }
        guard !kept.isEmpty else { return self }
        var geometry = self
        geometry.spaces.removeAll(where: kept.contains)
        return geometry
    }

    /// The same in the room between two neighbours along the Dock.
    /// Nil when they touch, as the gap is not in the Dock yet.
    private func gap(between before: CGRect, and after: CGRect, at share: CGFloat, margin: CGFloat) -> CGFloat? {
        let (from, to) = (ends(of: before).last, ends(of: after).first)
        return (axes.runsDown ? from - to : to - from) > 8 ? Self.place(from: from, to: to, share, margin) : nil
    }

    /// `share` of the way from one place to another, which may be the lesser of the two.
    private static func place(from: CGFloat, to: CGFloat, _ share: CGFloat, _ margin: CGFloat) -> CGFloat {
        let length = abs(to - from)
        let margin = min(margin, length / 2)
        let along = margin + (length - 2 * margin) * min(max(share, 0), 1)
        return to > from ? from + along : from - along
    }
}
