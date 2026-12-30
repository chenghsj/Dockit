import CoreGraphics
import DockPopup
import Foundation
import Testing
@testable import Dockit

/// How far the Dock reaches in, and where things are while it slides.
@Suite struct DockReachTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func dock(at side: DockEdge.Side, thickness: CGFloat = 60) -> DockGeometry {
        let safari = URL(fileURLWithPath: "/Applications/Safari.app")
        let measure = DockMeasure(start: 262, length: 200, thickness: thickness, places: [
            DockMeasure.Place(kind: .item(safari), start: 270, length: 48),
        ])
        return DockGeometry(measure: measure, side: side, endsWithGap: false, screen: screen)
    }

    @Test func theDockReachesInByItsThicknessAndTheRoomBesideIt() {
        for side in [DockEdge.Side.bottom, .left, .right] {
            let dock = dock(at: side)
            // Across the Dock, whichever way that is on the screen, and never its length.
            #expect(dock.thickness == 60 && dock.reach == 65, "\(side)")
        }
        #expect(dock(at: .bottom).bar.maxY == 65 && dock(at: .left).bar.maxX == 65)
        #expect(dock(at: .right).bar.minX == 1855)
        // The items reach as far in as the bar.
        #expect(dock(at: .bottom).items[0].frame.height == 65 && dock(at: .left).items[0].frame.width == 65)
    }

    @Test func aRectSlidesTowardsTheEdgeTheDockComesFrom() {
        let rect = CGRect(x: 300, y: 400, width: 20, height: 30)
        // Half of 65 is 32.5, which goes up to a whole point.
        let distances: [(away: Double, distance: CGFloat)] = [(0, 0), (0.5, 33), (1, 65)]
        for (away, distance) in distances {
            #expect(dock(at: .bottom).distance(away: away) == distance)
            #expect(dock(at: .bottom).slid(rect, away: away) == rect.offsetBy(dx: 0, dy: -distance))
            #expect(dock(at: .left).slid(rect, away: away) == rect.offsetBy(dx: -distance, dy: 0))
            #expect(dock(at: .right).slid(rect, away: away) == rect.offsetBy(dx: distance, dy: 0))
        }
        // None of the bar is left on the screen at the end.
        #expect(dock(at: .bottom).slid(dock(at: .bottom).bar, away: 1).maxY == 0)
    }

    @Test func onlyTheDistanceIsRounded() {
        let dock = dock(at: .bottom, thickness: 60.4)
        #expect(abs(dock.reach - 65.4) < 0.0001)
        // 64.7 of 65.4 points. With the thickness in whole points it would be 64.35, and so 64.
        #expect(dock.distance(away: 0.99) == 65)
    }

    @Test func whatIsAtTheDockGoesOnToTheScreensEdge() {
        #expect(dock(at: .bottom).reachingEdge(CGRect(x: 300, y: 8, width: 4, height: 6)) == CGRect(x: 300, y: 0, width: 4, height: 14))
        #expect(dock(at: .left).reachingEdge(CGRect(x: 8, y: 300, width: 6, height: 4)) == CGRect(x: 0, y: 300, width: 14, height: 4))
        #expect(dock(at: .right).reachingEdge(CGRect(x: 1906, y: 300, width: 6, height: 4)) == CGRect(x: 1906, y: 300, width: 14, height: 4))
    }

    @Test func thePointerRestsBesideTheFirstItem() {
        // The Dock is from 262 to 462. At a side it goes from the top down, so its first item is at the top.
        #expect(dock(at: .bottom).restingPlace == CGPoint(x: 264, y: 1))
        #expect(dock(at: .left).restingPlace == CGPoint(x: 1, y: 460.5))
        #expect(dock(at: .right).restingPlace == CGPoint(x: 1919, y: 460.5))
    }

    @Test func theDocksOwnFramesCountFromTheTopOfTheScreen() {
        let said = CGRect(x: 1867, y: 80, width: 48, height: 30)
        let side = DockMeasure.atDock(said, side: .right, screen: screen)
        #expect(side.start == 970 && side.length == 30 && side.depth == 48)
        let bottom = DockMeasure.atDock(said, side: .bottom, screen: screen)
        #expect(bottom.start == 1867 && bottom.length == 48 && bottom.depth == 30)
    }
}
