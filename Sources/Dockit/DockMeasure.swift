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
        guard AXIsProcessTrusted(), let dock = DockWatcher.dockPID else { return nil }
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
        // The Dock counts from the top of the screen.
        func span(_ frame: CGRect) -> (start: CGFloat, length: CGFloat) {
            side == .bottom ? (frame.minX, frame.width) : (screen.maxY - frame.maxY, frame.height)
        }
        let names = [kAXPositionAttribute, kAXSizeAttribute, kAXSubroleAttribute, kAXURLAttribute]
        var isLate = false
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
            return Place(kind: kind, start: span(frame).start, length: span(frame).length)
        }
        guard !isLate, !places.isEmpty else { return nil }
        hasAnswered = true
        return DockMeasure(
            start: span(row).start, length: span(row).length, thickness: side == .bottom ? row.height : row.width,
            places: places
        )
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
    init(measure: DockMeasure, side: DockEdge.Side = .bottom, endsWithGap: Bool, screen: CGRect) {
        let thickness = measure.thickness
        // Along the Dock from `start`, and from the screen's edge to `depth` across it.
        func rect(_ start: CGFloat, _ length: CGFloat, from margin: CGFloat, depth: CGFloat) -> CGRect {
            switch side {
            case .bottom: CGRect(x: start, y: screen.minY + margin, width: length, height: depth)
            case .left: CGRect(x: screen.minX + margin, y: start, width: depth, height: length)
            case .right: CGRect(x: screen.maxX - margin - depth, y: start, width: depth, height: length)
            }
        }
        self.side = side
        bar = rect(measure.start, measure.length, from: 5, depth: thickness)
        items = measure.places.compactMap { place in
            guard case .item(let url?) = place.kind else { return nil }
            return Item(url: url, frame: rect(place.start, place.length, from: 0, depth: thickness + 5))
        }
        spaces = Self.joined(measure.places.filter { $0.kind == .spacer }.map {
            rect($0.start, $0.length, from: 0, depth: thickness + 5)
        })
        // The last gap among the apps, which are in front of the Dock's own line.
        let apps = Array(measure.places.prefix { $0.kind != .separator })
        let gap = apps.lastIndex { $0.kind == .spacer }.map { last in apps[...last].reversed().prefix { $0.kind == .spacer } } ?? []
        let ends = gap.flatMap { [$0.start, $0.start + $0.length] }
        runningGap = endsWithGap ? ends.min().flatMap { start in ends.max().map { (start + $0) / 2 } } : nil
    }

    /// The middle of the gap that ends where an item begins. For the first app, which has the Finder
    /// before it: that is not among the items.
    func gap(before item: CGRect) -> CGFloat? {
        spaces.first { side == .bottom ? abs($0.maxX - item.minX) < 2 : abs($0.minY - item.maxY) < 2 }
            .map { side == .bottom ? $0.midX : $0.midY }
    }

    /// The middle of the room between two neighbours along the Dock.
    /// Nil when they touch, as the gap is not in the Dock yet.
    func gap(between before: CGRect, and after: CGRect) -> CGFloat? {
        // A Dock at a side goes from the top down.
        let (end, start) = side == .bottom ? (before.maxX, after.minX) : (after.maxY, before.minY)
        return start - end > 8 ? (end + start) / 2 : nil
    }
}
