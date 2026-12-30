import CoreGraphics
import DockPopup

/// How thick the Dock is, how far it reaches in from the screen's edge, and where things are once it has slid
/// some of the way out. All of it goes by the bar that is seen. The row of items, which the Dock itself tells
/// of, is somewhere else and slides further: see `DockMeasure.barReach` and `DockFollower.Way`.
extension DockGeometry {
    /// The bar is this far from the screen's edge.
    static let barMargin: CGFloat = 5

    /// The side of the screen the Dock is on.
    var side: DockEdge.Side { axes.side }

    /// The bar's thickness, across the Dock.
    var thickness: CGFloat { axes.atDock(bar).depth }

    /// How far the bar reaches in from the screen's edge, which is how far it has to slide to be gone.
    var reach: CGFloat { thickness + Self.barMargin }

    /// How far the Dock is from its place with `away` of it beyond the screen's edge, from 0 to 1. In whole points.
    func distance(away: Double) -> CGFloat { (away * reach).rounded() }

    /// Where `rect` is with `away` of the Dock beyond the screen's edge: towards the edge that the Dock comes from.
    func slid(_ rect: CGRect, away: Double) -> CGRect {
        let distance = distance(away: away)
        return rect.offsetBy(dx: side.outwards.dx * distance, dy: side.outwards.dy * distance)
    }

    /// `rect` and all between it and the screen's edge, which is where what is at the Dock goes out of sight with it.
    func reachingEdge(_ rect: CGRect) -> CGRect {
        let place = axes.atDock(rect)
        return axes.onScreen(DockRect(start: place.start, length: place.length, near: 0, depth: place.far))
    }

    /// A place at the screen's edge beside the bar's first item and not on it.
    var restingPlace: CGPoint {
        let bar = axes.atDock(bar)
        return axes.point(along: axes.runsDown ? bar.end - 1.5 : bar.start + 2, inwards: 1)
    }
}

extension DockMeasure {
    /// How far the bar reaches in from the screen's edge, going by the thickness of the row of items. The row
    /// itself is further in: the bar's top is 5 points below the row's.
    var barReach: CGFloat { thickness + DockGeometry.barMargin }
}
