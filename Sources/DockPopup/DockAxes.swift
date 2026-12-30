import CoreGraphics

/// Turns places on the screen into places at the Dock and back, whichever side of the screen the Dock is on.
///
/// At the Dock a place is so far `along` it and so far `inwards` from the screen's edge. What is worked out in
/// those is the same for a Dock at any side, and which side that is matters here only.
public struct DockAxes: Equatable, Sendable {
    public let side: DockEdge.Side
    /// Where the screen's edge is that the Dock comes from: a height for a Dock at the bottom, else how far right.
    private let edge: CGFloat

    /// For a Dock at `side` of `screen`, in the coordinates of `NSScreen`.
    public init(side: DockEdge.Side, screen: CGRect) {
        self.side = side
        edge = switch side {
        case .bottom: screen.minY
        case .left: screen.minX
        case .right: screen.maxX
        }
    }

    /// Whether the first item is the one furthest along, and not the nearest: a Dock at a side goes from the
    /// top down, and places along it are from the bottom.
    public var runsDown: Bool { side != .bottom }

    public func along(_ point: CGPoint) -> CGFloat { side == .bottom ? point.x : point.y }

    public func inwards(_ point: CGPoint) -> CGFloat {
        switch side {
        case .bottom: point.y - edge
        case .left: point.x - edge
        case .right: edge - point.x
        }
    }

    public func point(along: CGFloat, inwards: CGFloat) -> CGPoint {
        switch side {
        case .bottom: CGPoint(x: along, y: edge + inwards)
        case .left: CGPoint(x: edge + inwards, y: along)
        case .right: CGPoint(x: edge - inwards, y: along)
        }
    }

    /// Where `rect`, which is on the screen, is at the Dock.
    public func atDock(_ rect: CGRect) -> DockRect {
        switch side {
        case .bottom: DockRect(start: rect.minX, length: rect.width, near: rect.minY - edge, depth: rect.height)
        case .left: DockRect(start: rect.minY, length: rect.height, near: rect.minX - edge, depth: rect.width)
        case .right: DockRect(start: rect.minY, length: rect.height, near: edge - rect.maxX, depth: rect.width)
        }
    }

    /// Where `rect`, which is at the Dock, is on the screen.
    public func onScreen(_ rect: DockRect) -> CGRect {
        switch side {
        case .bottom: CGRect(x: rect.start, y: edge + rect.near, width: rect.length, height: rect.depth)
        case .left: CGRect(x: edge + rect.near, y: rect.start, width: rect.depth, height: rect.length)
        case .right: CGRect(x: edge - rect.near - rect.depth, y: rect.start, width: rect.depth, height: rect.length)
        }
    }
}

/// A rectangle at the Dock: see `DockAxes`.
public struct DockRect: Equatable, Sendable {
    /// Along the Dock, from the left, or from the bottom for a Dock at a side.
    public var start: CGFloat
    public var length: CGFloat
    /// How far in from the screen's edge it begins, and how far it goes on from there.
    public var near: CGFloat
    public var depth: CGFloat

    public init(start: CGFloat, length: CGFloat, near: CGFloat, depth: CGFloat) {
        (self.start, self.length, self.near, self.depth) = (start, length, near, depth)
    }

    public init(from start: CGFloat, to end: CGFloat, near: CGFloat, far: CGFloat) {
        self.init(start: start, length: end - start, near: near, depth: far - near)
    }

    /// Where it ends along the Dock.
    public var end: CGFloat { start + length }
    /// Where it ends towards the middle of the screen.
    public var far: CGFloat { near + depth }

    /// As far in from the screen's edge, but from `start` to `end` along the Dock.
    public func along(from start: CGFloat, to end: CGFloat) -> DockRect {
        DockRect(start: start, length: end - start, near: near, depth: depth)
    }
}

extension DockEdge.Side {
    /// One point towards the screen's edge that the Dock comes from, which is the way it slides out.
    public var outwards: CGVector {
        switch self {
        case .bottom: CGVector(dx: 0, dy: -1)
        case .left: CGVector(dx: -1, dy: 0)
        case .right: CGVector(dx: 1, dy: 0)
        }
    }
}
