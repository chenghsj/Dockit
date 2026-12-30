import CoreGraphics
import Testing
@testable import DockPopup

@Suite struct DockAxesTests {
    /// Not at zero, as a screen beside the first one is.
    private let screen = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
    private let place = DockRect(start: 300, length: 50, near: 5, depth: 60)

    private func axes(_ side: DockEdge.Side) -> DockAxes { DockAxes(side: side, screen: screen) }

    @Test func aPlaceAtTheDockIsAsFarFromTheScreensEdgeAtAnySide() {
        #expect(axes(.bottom).onScreen(place) == CGRect(x: 300, y: 205, width: 50, height: 60))
        #expect(axes(.left).onScreen(place) == CGRect(x: -1915, y: 300, width: 60, height: 50))
        #expect(axes(.right).onScreen(place) == CGRect(x: -65, y: 300, width: 60, height: 50))
        for side in [DockEdge.Side.bottom, .left, .right] {
            #expect(axes(side).atDock(axes(side).onScreen(place)) == place, "\(side)")
        }
    }

    @Test func aPointAtTheDockIsWhereARectBeginsThatIsThere() {
        for side in [DockEdge.Side.bottom, .left, .right] {
            let axes = axes(side)
            let point = axes.point(along: 310, inwards: 7)
            #expect(axes.along(point) == 310 && axes.inwards(point) == 7, "\(side)")
            #expect(axes.onScreen(place).contains(point) && !axes.onScreen(place).contains(axes.point(along: 310, inwards: 4)))
        }
        // The screen's own edge is where the Dock comes from.
        #expect(axes(.right).inwards(CGPoint(x: 0, y: 500)) == 0 && axes(.left).inwards(CGPoint(x: 0, y: 500)) == 1920)
    }

    @Test func outwardsIsTowardsTheScreensEdge() {
        for side in [DockEdge.Side.bottom, .left, .right] {
            let axes = axes(side)
            let point = axes.point(along: 310, inwards: 7)
            let moved = CGPoint(x: point.x + side.outwards.dx * 3, y: point.y + side.outwards.dy * 3)
            #expect(axes.along(moved) == 310 && axes.inwards(moved) == 4, "\(side)")
        }
    }

    @Test func aRectCanBeSaidByItsEnds() {
        let rect = DockRect(from: 300, to: 350, near: 5, far: 65)
        #expect(rect == place && rect.end == 350 && rect.far == 65)
        #expect(rect.along(from: 310, to: 320) == DockRect(start: 310, length: 10, near: 5, depth: 60))
    }
}
