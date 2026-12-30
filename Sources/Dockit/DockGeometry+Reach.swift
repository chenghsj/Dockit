import CoreGraphics
import DockPopup

/// How thick the Dock is, how far it reaches in from the screen's edge, and where things are once it has slid
/// some of the way out. All of it goes by the bar that is seen. The row of items, which the Dock itself tells
/// of, is somewhere else and slides further: see `DockMeasure.barReach` and `DockFollower.Way`.
extension DockGeometry {
    /// The bar is this far from the screen's edge.
    static let barMargin: CGFloat = 5

    /// The bar's thickness, across the Dock.
    var thickness: CGFloat { side == .bottom ? bar.height : bar.width }

    /// How far the bar reaches in from the screen's edge, which is how far it has to slide to be gone.
    var reach: CGFloat { thickness + Self.barMargin }

    /// How far the Dock is from its place with `away` of it beyond the screen's edge, from 0 to 1. In whole points.
    func distance(away: Double) -> CGFloat { (away * reach).rounded() }

    /// Where `rect` is with `away` of the Dock beyond the screen's edge: towards the edge that the Dock comes from.
    func slid(_ rect: CGRect, away: Double) -> CGRect {
        let distance = distance(away: away)
        return switch side {
        case .bottom: rect.offsetBy(dx: 0, dy: -distance)
        case .left: rect.offsetBy(dx: -distance, dy: 0)
        case .right: rect.offsetBy(dx: distance, dy: 0)
        }
    }
}

extension DockMeasure {
    /// How far the bar reaches in from the screen's edge, going by the thickness of the row of items. The row
    /// itself is further in: the bar's top is 5 points below the row's.
    var barReach: CGFloat { thickness + DockGeometry.barMargin }
}
