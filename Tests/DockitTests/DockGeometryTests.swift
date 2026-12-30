import AppKit
import CoreGraphics
import DockPopup
import DockitCore
import Foundation
import QuartzCore
import Testing
@testable import Dockit

@MainActor @Suite struct DockGeometryTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func contents(_ groups: [[String]]) -> DockContents {
        let spacer: [String: Any] = ["tile-type": "small-spacer-tile", "tile-data": [String: Any]()]
        let apps = groups.map { $0.map { Fixture.tile($0, $0) } }
        return DockContents(apps: Array(apps.joined(separator: [spacer])), others: [Fixture.downloads])
    }

    @Test func theGapBeforeRunningAppsIsAfterTheLastApp() throws {
        var dock = contents([["A", "B"], ["C"]])
        #expect(try #require(DockGeometry(contents: dock, extras: 2, tileSize: 53, screen: screen)).runningGap == nil)
        dock.apps.append(["tile-type": "small-spacer-tile", "tile-data": [String: Any]()])
        let geometry = try #require(DockGeometry(contents: dock, extras: 2, tileSize: 53, screen: screen))
        let last = try #require(geometry.items.last?.frame)
        // In the middle of the gap, which is half as wide as an app.
        #expect(abs(try #require(geometry.runningGap) - (last.maxX + last.width / 4)) < 0.01)
        // With nothing after it, there is nothing to set apart.
        #expect(try #require(DockGeometry(contents: dock, extras: 0, tileSize: 53, screen: screen)).runningGap == nil)
        // A wide gap is a large one and a small one side by side, with the line in the middle of both.
        dock.apps.insert(["tile-type": "spacer-tile", "tile-data": [String: Any]()], at: dock.apps.count - 1)
        let wide = try #require(DockGeometry(contents: dock, extras: 2, tileSize: 53, screen: screen))
        let end = try #require(wide.items.last?.frame)
        #expect(abs(try #require(wide.runningGap) - (end.maxX + end.width * 0.75)) < 0.01)
        #expect(wide.spaces.first { $0.minX == end.maxX }?.width == end.width * 1.5)
        // The Dock's own line comes after the two apps without a place, and its place is a gap as well.
        #expect(abs(try #require(wide.spaces.last).minX - (end.maxX + end.width * 3.5)) < 0.01)
        // With no such app open it is next to the gap, and one with it.
        let alone = try #require(DockGeometry(contents: dock, extras: 0, tileSize: 53, screen: screen))
        #expect(abs(try #require(alone.spaces.last).width - end.width * 1.95) < 0.01 && alone.ownLines.count == 1)
    }

    /// Compared with what the real Dock reported for the same apps, at 53 points per icon.
    @Test func matchesTheRealDock() throws {
        let dock = contents([["Spotify"], ["Firefox", "Chrome", "Edge", "Safari", "Search"], ["Mail"],
                             ["Gemini", "Antigravity", "ChatGPT", "Muse", "Orca", "claude"],
                             ["Terminal", "Code", "Xcode", "DeviceHub"], ["Fubon"]])
        let geometry = try #require(DockGeometry(contents: dock, extras: 5, tileSize: 53, screen: screen))
        #expect(abs(geometry.bar.minX - 127) < 0.5 && abs(geometry.bar.width - 1666) < 0.5)
        func x(_ name: String) -> CGFloat? {
            geometry.items.first { $0.url.lastPathComponent == "\(name).app" }?.frame.minX
        }
        for (name, real) in [("Spotify", 191.9), ("Firefox", 277.4), ("Mail", 590.9), ("claude", 961.4), ("Terminal", 1046.9), ("Fubon", 1303.4)] {
            #expect(abs(try #require(x(name)) - real) < 0.5, "\(name)")
        }
        let claude = try #require(geometry.items.first { $0.url.lastPathComponent == "claude.app" })
        #expect(claude.frame.minY == 0 && claude.frame.maxY == 78)
        let gaps = zip(geometry.items, geometry.items.dropFirst()).compactMap { geometry.gap(between: $0.frame, and: $1.frame) }
        #expect(gaps.count == 5)
        #expect(abs(gaps[0] - 263.15) < 0.5)
    }

    @Test func aLineAfterTheFinderGoesInTheGapBeforeTheFirstApp() {
        // The Finder is not among the items, so the first app has no neighbour to measure from.
        let safari = URL(fileURLWithPath: "/Applications/Safari.app")
        let measure = DockMeasure(start: 262, length: 200, thickness: 60, places: [
            DockMeasure.Place(kind: .item(nil), start: 270, length: 48), DockMeasure.Place(kind: .spacer, start: 318, length: 24),
            DockMeasure.Place(kind: .item(safari), start: 342, length: 48),
        ])
        let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        #expect(geometry.items.count == 1 && geometry.gap(before: geometry.items[0].frame) == 330)
        // Without a gap there, there is no place for a line.
        let close = DockGeometry(measure: DockMeasure(start: 262, length: 200, thickness: 60, places: [
            DockMeasure.Place(kind: .item(nil), start: 270, length: 48), DockMeasure.Place(kind: .item(safari), start: 318, length: 48),
        ]), endsWithGap: false, screen: screen)
        #expect(close.gap(before: close.items[0].frame) == nil)
    }

    @Test func givesUpWhenTheDockWouldShrink() {
        let many = contents([(0..<40).map(String.init)])
        #expect(DockGeometry(contents: many, extras: 0, tileSize: 53, screen: screen) == nil)
    }

    @Test func theDocksOwnPlacesAreUsedAsTheyAre() throws {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat = 48) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        let safari = URL(fileURLWithPath: "/Applications/Safari.app")
        let mail = URL(fileURLWithPath: "/Applications/Mail.app")
        let measure = DockMeasure(start: 262, length: 1396, thickness: 60, places: [
            place(.item(nil), 265), place(.item(safari), 313), place(.spacer, 361, 24), place(.item(mail), 385),
            place(.spacer, 433, 24), place(.item(nil), 457), place(.separator, 505, 21.6), place(.item(nil), 526.6),
        ])
        let geometry = DockGeometry(measure: measure, endsWithGap: true, screen: screen)
        #expect(geometry.bar == CGRect(x: 262, y: 5, width: 1396, height: 60))
        #expect(geometry.items.map(\.url) == [safari, mail])
        #expect(geometry.items[1].frame == CGRect(x: 385, y: 0, width: 48, height: 65))
        #expect(geometry.gap(between: geometry.items[0].frame, and: geometry.items[1].frame) == 373)
        // A line can be anywhere in its gap, which is from 361 to 385: from the item in front of it to the one
        // after it, and no closer to either than asked.
        let (safariFrame, mailFrame) = (geometry.items[0].frame, geometry.items[1].frame)
        #expect(geometry.gap(between: safariFrame, and: mailFrame, at: 0) == 361)
        #expect(geometry.gap(between: safariFrame, and: mailFrame, at: 1) == 385)
        #expect(geometry.gap(between: safariFrame, and: mailFrame, at: 0.25) == 367)
        #expect(geometry.gap(between: safariFrame, and: mailFrame, at: 0, margin: 3) == 364)
        #expect(geometry.gap(between: safariFrame, and: mailFrame, at: 1, margin: 3) == 382)
        // A margin that leaves no room puts it in the middle.
        #expect(geometry.gap(between: safariFrame, and: mailFrame, at: 0, margin: 50) == 373)
        #expect(geometry.runningGap == 445)
        #expect(DockGeometry(measure: measure, endsWithGap: false, screen: screen).runningGap == nil)
        // The last gap may be several side by side.
        let wide = DockMeasure(start: 262, length: 1396, thickness: 60, places: [
            place(.item(safari), 313), place(.spacer, 361, 24), place(.item(mail), 385), place(.spacer, 433),
            place(.spacer, 481, 24), place(.item(nil), 505), place(.separator, 553, 21.6), place(.item(nil), 574.6),
        ])
        #expect(DockGeometry(measure: wide, endsWithGap: true, screen: screen).runningGap == 469)
    }

    @Test func theDockIsFollowedFromItsPlaceToTheScreensEdge() {
        // As the Dock gave it: a row 74 high comes to rest 10 from the bottom of a screen 1080 high.
        var way = DockFollower.Way(dock: 1, side: .bottom, thickness: 74, screen: screen.size, isMagnified: false)
        #expect(way.length == 84 && way.rest == 996)
        #expect(way.distance(of: CGPoint(x: 170, y: 996), from: way.rest) == 0)
        #expect(way.distance(of: CGPoint(x: 170, y: 1040), from: way.rest) == 44)
        #expect(way.distance(of: CGPoint(x: 170, y: 1080), from: way.rest) == way.length)
        // At a side it leaves towards that side.
        way.side = .left
        #expect(way.distance(of: CGPoint(x: way.rest, y: 300), from: way.rest) == 0)
        #expect(way.distance(of: CGPoint(x: way.rest - way.length, y: 300), from: way.rest) == way.length)
        way.side = .right
        #expect(way.rest + way.thickness == 1910)
        #expect(way.distance(of: CGPoint(x: 1920, y: 300), from: way.rest) == way.length)
    }

    @Test func openAppsAreMarkedBetweenTheirPictureAndTheScreensEdge() {
        let urls = ["A", "B"].map { URL(fileURLWithPath: "/Applications/\($0).app") }
        let places = [
            DockMeasure.Place(kind: .item(urls[0]), start: 300, length: 56), DockMeasure.Place(kind: .item(urls[1]), start: 356, length: 56),
        ]
        let measure = DockMeasure(start: 292, length: 128, thickness: 70, places: places)
        let bottom = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        var style = IndicatorStyle()
        // A dot as the Dock has them: in the middle of its app, a little above the bar's lower edge.
        let dots = bottom.marks(for: bottom.items, style: style).map(\.frame)
        #expect(dots == [CGRect(x: 326, y: 8, width: 4, height: 4), CGRect(x: 382, y: 8, width: 4, height: 4)])
        // A bar is as long as chosen, relative to the app, and stays within the bar of the Dock however thick.
        style.shape = .bar
        style.size = 8
        style.length = 0.5
        #expect(bottom.marks(for: [bottom.items[0]], style: style).map(\.frame) == [CGRect(x: 314, y: 6, width: 28, height: 8)])
        // At the right of the screen it lies along the edge there.
        let right = DockGeometry(measure: measure, side: .right, endsWithGap: false, screen: screen)
        #expect(right.marks(for: [right.items[0]], style: style).map(\.frame) == [CGRect(x: 1906, y: 314, width: 8, height: 28)])
    }

    @Test func nothingIsDrawnOverAnItemThatGrowsUnderThePointer() {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        // As the Dock gave it at the right of the screen, with the pointer at the fourth item: a gap after
        // the second, and the items from the third on grown, the last one right before the next gap.
        let places = [
            place(.item(nil), 100, 35.5), place(.item(nil), 135.5, 35.5), place(.spacer, 171, 17.7), place(.item(nil), 188.7, 52.8),
            place(.item(nil), 241.5, 67.5), place(.item(nil), 309, 73.6), place(.spacer, 382.6, 17.7), place(.item(nil), 400.3, 35.5),
        ]
        let geometry = DockGeometry(measure: DockMeasure(start: 96, length: 344, thickness: 48, places: places), side: .right,
                                    endsWithGap: false, screen: screen)
        // Only the three that are longer than the others, each about as wide as its picture.
        #expect(geometry.grown.count == 3 && geometry.bar == CGRect(x: 1867, y: 96, width: 48, height: 344))
        let largest = geometry.grown[2]
        #expect(abs(largest.width - 73.6 * 0.796) < 0.01 && abs(largest.midY - 345.8) < 0.01)
        // It reaches beyond the bar, towards the middle of the screen.
        #expect(largest.minX < 1867 - 8 && largest.maxX < 1915 - 10)
        // The round corner of the block that ends at the gap lies beside it, and would be drawn across its edge.
        let cover = geometry.cover(inset: 2, radius: 12, margin: 6, beside: 1)
        var plain = geometry
        plain.grown = []
        let before = plain.cover(inset: 2, radius: 12, margin: 6, beside: 1)
        let corner = CGPoint(x: 1866.5, y: 374)
        #expect(largest.contains(corner) && before.contains(corner) && !cover.contains(corner))
        // The gap itself is covered as ever.
        #expect(cover.contains(CGPoint(x: 1890, y: 391)) && cover.contains(CGPoint(x: 1863, y: 391)))        // The line at the bar's edge is covered beside the items at rest, and at the edge by the screen.
        let trimmed = geometry.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1)
        #expect(trimmed.contains(CGPoint(x: 1867, y: 118)) && trimmed.contains(CGPoint(x: 1914.5, y: 345.8)))
        // It is left open all along the items that have grown as far as that edge, between them too: a cover
        // cut to each would lie on them whenever it is a frame behind, and flicker as they move.
        #expect(!trimmed.contains(CGPoint(x: 1867, y: 345.8)))
        let between = CGPoint(x: 1866, y: (geometry.grown[1].maxY + geometry.grown[2].minY) / 2)
        #expect(!geometry.grown.contains { $0.contains(between) } && !trimmed.contains(between))
        let open = try? #require(geometry.grownAtEdge)
        #expect(open.map { $0.minX == 1864 && $0.maxX == 1870 && $0.maxY > geometry.grown[2].maxY + 4 } == true)
        // An item that has grown but is still well inside the bar opens nothing.
        var inside = geometry
        inside.grown = [CGRect(x: 1871, y: 200, width: 32, height: 32)]
        #expect(inside.grownAtEdge == nil)
        #expect(inside.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1).contains(CGPoint(x: 1866, y: 216)))
        // One that has nearly reached the edge does, before it is across.
        inside.grown = [CGRect(x: 1869, y: 200, width: 34, height: 34)]
        #expect(!inside.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1).contains(CGPoint(x: 1866, y: 216)))
        // Where a mend takes the line out, nothing is covered along that edge at all, beside items at rest
        // and grown ones alike: nothing that could be a frame behind. The mend lies there, from beyond the line
        // into the bar.
        let mended = geometry.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1, mends: true)
        #expect(geometry.mendedEdge == 1920 - 1866 && geometry.mend() == CGRect(x: 1866, y: 96, width: 2, height: 344))
        for y in [118, 280, 345.8] as [CGFloat] {
            #expect(!mended.contains(CGPoint(x: 1866.5, y: y)) && !mended.contains(CGPoint(x: 1867.5, y: y)))
        }
        // While the Dock is not at rest under the pointer the line may be two points further into the bar.
        // The strip begins where it did, and shows what is as much further in.
        #expect(geometry.mend(slack: 2) == CGRect(x: 1866, y: 96, width: 6, height: 344))
        // Not along the items that have grown, which are nearer the edge and would be seen twice there:
        // from the first of them to the last, and six points more at both ends.
        let strips = geometry.mends(slack: 2)
        let first = geometry.grown.map(\.minY).min()! - 6, last = min(geometry.grown.map(\.maxY).max()! + 6, 440)
        #expect(geometry.grownAlong?.start == first && first > 96)
        #expect(strips == [
            CGRect(x: 1866, y: 96, width: 6, height: first - 96),
            CGRect(x: 1866, y: first, width: 2, height: last - first),
            CGRect(x: 1866, y: last, width: 6, height: 440 - last),
        ].filter { $0.height > 0 })
        #expect(strips.count >= 2)
        // A Dock that comes in may be ahead of what follows it, with its line beyond where the bar is thought
        // to begin: there the half of a strip next to the bar shows the ground further out. Not along the
        // items that have grown either.
        #expect(geometry.outerMends(slack: 2) == [
            CGRect(x: 1862, y: 96, width: 4, height: first - 96),
            CGRect(x: 1862, y: last, width: 4, height: 440 - last),
        ].filter { $0.height > 0 })
        #expect(plain.outerMends(slack: 2) == [CGRect(x: 1862, y: 96, width: 4, height: 344)])
        #expect(geometry.outerMends(slack: 0).isEmpty)
        // Once the pointer has left they are on their way back, and without slack there is one strip as ever.
        #expect(geometry.mends(slack: 2, grown: false) == [geometry.mend(slack: 2)])
        #expect(geometry.mends(slack: 0) == [geometry.mend()] && inside.mends(slack: 2).count == 3)
        // A bar that ends between two points may have the line at either, and the mend lies on both.
        let uneven = DockGeometry(measure: DockMeasure(start: 96, length: 344, thickness: 48.7, places: places), side: .right,
                                  endsWithGap: false, screen: screen)
        #expect(uneven.mendedEdge == 1920 - 1865 && uneven.mend() == CGRect(x: 1865, y: 96, width: 4, height: 344))
        // The edge by the screen is covered as ever, and so are the corners of the blocks, which begin
        // where the mended bar does.
        #expect(mended.contains(CGPoint(x: 1914.5, y: 280)))
        let round = plain.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1, mends: true)
        #expect(round.contains(CGPoint(x: 1866.5, y: 384)) && !round.contains(CGPoint(x: 1865.5, y: 384)))
        #expect(!round.contains(CGPoint(x: 1866.5, y: 368)))
        // While the Dock moves, more of the bar is covered at the edge by the screen, where no item grows
        // across, and all that is between the bar and the screen's edge: the line there may be as far off.
        // The side of the mend is as it was.
        let loose = plain.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1, mends: true, slack: 2)
        #expect(loose.contains(CGPoint(x: 1912.5, y: 280)) && loose.contains(CGPoint(x: 1919, y: 280)))
        #expect(!loose.contains(CGPoint(x: 1911.5, y: 280)) && !round.contains(CGPoint(x: 1913.5, y: 280)) && !round.contains(CGPoint(x: 1918, y: 280)))
        #expect(loose.contains(CGPoint(x: 1866.5, y: 384)) && !loose.contains(CGPoint(x: 1865.5, y: 384)) && !loose.contains(CGPoint(x: 1866.5, y: 280)))
        #expect(plain.mends(slack: 2) == [plain.mend(slack: 2)])
        // Slack is for a mended edge only.
        #expect(plain.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1, slack: 2) == plain.cover(inset: 2, radius: 12, margin: 6, beside: 1, trim: 1))
        // Without the line being covered there is nothing to mend.
        #expect(geometry.cover(inset: 2, radius: 12, margin: 6, beside: 1, mends: true) == cover)
    }

    @Test func theRowIsAsThickAsItsItemsAreAcross() {
        // As the Dock gave it at the right of the screen: the row in whole points, the items as they are.
        #expect(DockMeasure.thickness(row: 49, items: [48.7, 48.7, 48.7]) == 49)
        #expect(DockMeasure.thickness(row: 47, items: [47.46, 47.46]) == 47)
        // While it slides in, the row is a point off every other moment. The items are not.
        #expect(DockMeasure.thickness(row: 46, items: [47.46, 47.46]) == 47 && DockMeasure.thickness(row: 48, items: [47.46]) == 47)
        // Items that have grown under the pointer are further across. Those that have not tell.
        #expect(DockMeasure.thickness(row: 50, items: [48.7, 51.5, 71, 94, 48.7]) == 49)
        // With nothing to go by, or with all items grown, it is what the Dock says.
        #expect(DockMeasure.thickness(row: 49, items: []) == 49 && DockMeasure.thickness(row: 49, items: [71, 94]) == 49)
    }

    @MainActor @Test func theMendShowsWhatIsFurtherIntoTheBar() {
        // Its own x runs from beyond the line into the bar, wherever the Dock is.
        let into: [(side: DockEdge.Side, x: CGFloat, y: CGFloat)] = [(.right, 1, 0), (.left, -1, 0), (.bottom, 0, -1)]
        for way in into {
            let turned = CGPoint(x: 1, y: 0).applying(CATransform3DGetAffineTransform(EdgeMend.turn(for: way.side)))
            #expect(abs(turned.x - way.x) < 0.001 && abs(turned.y - way.y) < 0.001)
            // The other way for a line that is beyond the bar: from the bar outwards.
            let out = CGPoint(x: 1, y: 0).applying(CATransform3DGetAffineTransform(EdgeMend.turn(for: way.side, outwards: true)))
            #expect(abs(out.x + way.x) < 0.001 && abs(out.y + way.y) < 0.001)
        }
        // Not every system has what it takes.
        if let layer = EdgeMend.layer() {
            #expect(layer.filters == nil && layer.isHidden)
            EdgeMend.set(1, on: layer)
            #expect(layer.filters?.count == 1)
        }
    }

    @Test func theDockIsCutAtItsOwnLineInFrontOfTheFolders() {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        func geometry(_ places: [DockMeasure.Place], side: DockEdge.Side = .bottom) -> DockGeometry {
            DockGeometry(measure: DockMeasure(start: 592, length: 313, thickness: 66, places: places),
                         side: side, endsWithGap: false, screen: screen)
        }
        func spans(_ cuts: [CGRect]) -> [[CGFloat]] { cuts.map { [$0.minX, $0.maxX] } }
        let folder = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.item(nil), 817.25, 55)]
        // Two apps, the Dock's line, a folder and the Trash. The last two are a block of their own: the line's
        // place is the gap in front of it, and the line is under the cut however much room the blocks take.
        let plain = geometry([place(.item(nil), 627.5, 55), place(.item(nil), 682.5, 55)] + folder)
        #expect(spans(plain.cuts(inset: 5)) == [[742.5, 757.25]])
        let narrow = plain.cuts(inset: 24)
        #expect(narrow.count == 1 && narrow[0].minX <= 749.875 - 3 && narrow[0].maxX >= 749.875 + 3)
        // With a gap in front of the apps without a place, of which none is open, the line is next to that gap,
        // and the cut is as wide as both.
        let apps = [place(.item(nil), 600, 55), place(.item(nil), 655, 55), place(.spacer, 710, 27.5)]
        let alone = geometry(apps + folder)
        #expect(spans(alone.cuts(inset: 5)) == [[715, 757.25]])
        let wide = alone.cuts(inset: 24)
        #expect(wide.count == 1 && wide[0].minX <= 749.875 - 3 && wide[0].maxX >= 749.875 + 3 && wide[0].maxX < 757.25)
        // The same in a Dock at the left, which goes from the top down.
        #expect(geometry(apps + folder, side: .left).cuts(inset: 5).map { [$0.minY, $0.maxY] } == [[715, 757.25]])
        // With such an app open, it is a block of its own between the two.
        let open = geometry(apps + [place(.item(nil), 737.5, 55), place(.separator, 792.5, 24.75), place(.item(nil), 817.25, 55),
                                    place(.item(nil), 872.25, 55)])
        #expect(spans(open.cuts(inset: 5)) == [[715, 732.5], [797.5, 812.25]])
    }

    @Test func theTwoPlacesAfterTheLastAppAreCutAsChosen() {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        func geometry(_ places: [DockMeasure.Place], endsWithGap: Bool, side: DockEdge.Side = .bottom) -> DockGeometry {
            DockGeometry(measure: DockMeasure(start: 592, length: 368, thickness: 66, places: places),
                         side: side, endsWithGap: endsWithGap, screen: screen)
        }
        func spans(_ cuts: [CGRect]) -> [[CGFloat]] { cuts.map { [$0.minX, $0.maxX] } }
        // Two apps, a gap, an app that is open without a place, the Dock's line, a folder and the Trash.
        let apps = [place(.item(nil), 600, 55), place(.item(nil), 655, 55), place(.spacer, 710, 27.5)]
        let end = [place(.separator, 792.5, 24.75), place(.item(nil), 817.25, 55), place(.item(nil), 872.25, 55)]
        let open = geometry(apps + [place(.item(nil), 737.5, 55)] + end, endsWithGap: true)
        #expect(open.runningGap == 723.75)
        #expect(spans(open.ends(cutsRunning: true, cutsFolders: true).cuts(inset: 5)) == [[715, 732.5], [797.5, 812.25]])
        // With a thin line in the gap, that app is in the block of those before it.
        #expect(spans(open.ends(cutsRunning: false, cutsFolders: true).cuts(inset: 5)) == [[797.5, 812.25]])
        // With the Dock's own line left as it is, the folders and the Trash are in the block of what is before them.
        let joined = open.ends(cutsRunning: true, cutsFolders: false)
        #expect(spans(joined.cuts(inset: 5)) == [[715, 732.5]] && joined.ownLines.isEmpty)
        #expect(open.ends(cutsRunning: false, cutsFolders: false).cuts(inset: 5).isEmpty)
        // The same at a side.
        let side = geometry(apps + [place(.item(nil), 737.5, 55)] + end, endsWithGap: true, side: .left)
        #expect(side.ends(cutsRunning: false, cutsFolders: true).cuts(inset: 5).map { [$0.minY, $0.maxY] } == [[797.5, 812.25]])
        // With no such app open the two places are next to each other and one: cut when either is, with the
        // line under the cut, and only left whole when neither is.
        let rest = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.item(nil), 817.25, 55)]
        let alone = geometry(apps + rest, endsWithGap: false)
        for (running, folders) in [(true, true), (true, false), (false, true)] {
            let cut = alone.ends(cutsRunning: running, cutsFolders: folders)
            #expect(spans(cut.cuts(inset: 5)) == [[715, 757.25]] && cut.ownLines.count == 1)
        }
        let whole = alone.ends(cutsRunning: false, cutsFolders: false)
        #expect(whole.cuts(inset: 5).isEmpty && whole.ownLines.isEmpty)
        // Without a gap there, only what is chosen for the Dock's line counts.
        let plain = geometry([apps[0], apps[1]] + [place(.separator, 710, 24.75), place(.item(nil), 734.75, 55), place(.item(nil), 789.75, 55)],
                             endsWithGap: false)
        #expect(spans(plain.ends(cutsRunning: true, cutsFolders: true).cuts(inset: 5)) == [[715, 729.75]])
        #expect(plain.ends(cutsRunning: true, cutsFolders: false).cuts(inset: 5).isEmpty)
    }

    @Test func theDocksOwnLineInFrontOfRecentAppsIsCutToo() {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        func geometry(_ places: [DockMeasure.Place]) -> DockGeometry {
            DockGeometry(measure: DockMeasure(start: 592, length: 313, thickness: 66, places: places),
                         endsWithGap: false, screen: screen)
        }
        func spans(_ cuts: [CGRect]) -> [[CGFloat]] { cuts.map { [$0.minX, $0.maxX] } }
        // Two apps, the Dock's line, a recent app, the line in front of the folders, one of those and the Trash.
        // The gap in front of the apps without a place is as narrow as can be: the line's place is all of it.
        let rest = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.separator, 817.25, 24.75),
                    place(.item(nil), 842, 55), place(.item(nil), 897, 55)]
        let tight = geometry([place(.item(nil), 627.5, 55), place(.item(nil), 682.5, 55)] + rest)
        // Left alone, the Dock is cut in front of the folders only, and the first line is between the apps
        // and the recent one.
        #expect(spans(tight.cuts(inset: 5)) == [[822.25, 837]] && tight.cut(atRecents: false) == tight)
        // Cut there too, the first line's place is a gap as well.
        let cut = tight.cut(atRecents: true)
        #expect(spans(cut.cuts(inset: 5)) == [[742.5, 757.25], [822.25, 837]])
        // However much room the blocks take, the line stays under the cut.
        let narrow = cut.cuts(inset: 24)
        #expect(narrow.count == 2 && narrow[0].minX <= 749.875 - 3 && narrow[0].maxX >= 749.875 + 3)
        // With a wider gap, the line is next to it, and cut with it whatever is asked.
        let wide = geometry([place(.item(nil), 600, 55), place(.item(nil), 655, 55), place(.spacer, 710, 27.5)] + rest)
        #expect(spans(wide.cuts(inset: 5)) == [[715, 757.25], [822.25, 837]] && wide.cut(atRecents: true) == wide)
        // A Dock without recent apps has the one line, in front of the folders.
        let plain = geometry([place(.item(nil), 627.5, 55), place(.item(nil), 682.5, 55), place(.separator, 737.5, 24.75)])
        #expect(plain.recentsLine == nil && plain.cut(atRecents: true) == plain)
    }

    @Test func aBlockReachesAsFarBeyondThePicturesAtItsEnds() {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat = 55) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        let downloads = URL(fileURLWithPath: "/Users/someone/Downloads")
        // An app, the Dock's line, a folder and the Trash, in a bar that goes on 8 points beyond its items.
        let places = [place(.item(nil), 600), place(.separator, 655, 25), place(.item(downloads), 680), place(.item(nil), 735)]
        func geometry(_ places: [DockMeasure.Place], share: CGFloat?, side: DockEdge.Side = .bottom) -> DockGeometry {
            DockGeometry(measure: DockMeasure(start: 592, length: 206, thickness: 71, places: places),
                         side: side, endsWithGap: false, screen: screen) { _ in share }
        }
        func spans(_ cuts: [CGRect]) -> [[CGFloat]] { cuts.map { [($0.minX * 1000).rounded() / 1000, ($0.maxX * 1000).rounded() / 1000] } }
        // An app's picture takes 0.782 of its place. A folder that fills its place takes 0.92, which is 3.795
        // points more at each side, and the Trash 0.69, which is 2.53 less.
        let folder = geometry(places, share: 0.92)
        #expect(folder.bulges.map { ($0.amount * 1000).rounded() / 1000 } == [3.795, -2.53])
        #expect(folder.bulges.map(\.frame.minX) == [680, 735])
        // The block of the two begins 5 points in front of where an app's picture would be in the folder's
        // place: so much further in front of the place, and no further than where the Dock's line is, which
        // stays under the cut. After the app the cut is where it would be.
        #expect(spans(folder.cuts(inset: 5)) == [[660, 671.25]])
        #expect(spans(folder.cuts(inset: 4)) == [[659, 672.205]])
        // The bar would end 8 points beyond the Trash's place, and the block ends 5 less those 2.53 beyond it.
        let cover = folder.cover(inset: 5, radius: 18, margin: 6, roundsEnds: true, trim: 1)
        #expect(!cover.contains(CGPoint(x: 792, y: 40)) && cover.contains(CGPoint(x: 793, y: 40)))
        #expect(cover.contains(CGPoint(x: 670.5, y: 40)) && !cover.contains(CGPoint(x: 672, y: 40)))
        // Blocks that would take more than the Dock's line leaves in front of the folder take as little more
        // beyond the Trash: the block has as much room at both its ends, whatever is asked.
        let roomy = folder.cover(inset: 12, radius: 18, margin: 6, roundsEnds: true, trim: 1)
        #expect(spans(folder.cuts(inset: 12)) == [[663.75, 671.25]])
        #expect(!roomy.contains(CGPoint(x: 792, y: 40)) && roomy.contains(CGPoint(x: 793, y: 40)))
        // A gap without a line in it, with a folder after it: with more room for the blocks than the gap has,
        // both sides give way alike, and the least of it stays open.
        let gap = geometry([place(.item(nil), 600), place(.spacer, 655, 25), place(.item(downloads), 680)], share: 0.92)
        #expect(spans(gap.cuts(inset: 5)) == [[660, 671.205]] && spans(gap.cuts(inset: 7)) == [[662, 669.205]])
        let tight = gap.cuts(inset: 20)
        #expect(tight.count == 1 && abs(tight[0].width - DockGeometry.leastCut) < 0.001 && tight[0].minX < 665.5)
        // Without ends of the cover's making the bar ends where it does.
        #expect(!folder.cover(inset: 5, radius: 18, margin: 6, trim: 1).contains(CGPoint(x: 795, y: 40)))
        // A folder that is shown as a pile of what is in it is taken for an app.
        let pile = geometry(places, share: nil)
        #expect(pile.bulges.count == 1 && spans(pile.cuts(inset: 5)) == [[660, 675]])
        // The Trash alone is as far from both ends of its block.
        let alone = geometry([places[0], places[1], place(.item(nil), 680)], share: 0.92)
        #expect(spans(alone.cuts(inset: 5)) == [[660, 677.53]])
        // At a side the places are from the bottom up, and so are the cuts.
        #expect(geometry(places, share: 0.92, side: .right).cuts(inset: 4).map { [$0.minY, ($0.maxY * 1000).rounded() / 1000] } == [[659, 672.205]])
        // What a picture takes of its square is told from the icon: half of it here, and nothing of an empty one.
        let icon = NSImage(size: CGSize(width: 32, height: 32), flipped: false) { _ in
            NSColor.black.setFill()
            CGRect(x: 8, y: 4, width: 16, height: 20).fill()
            return true
        }
        #expect(DockGeometry.pictureShare(of: icon) == 0.5)
        #expect(DockGeometry.pictureShare(of: NSImage(size: CGSize(width: 32, height: 32))) == nil)
        // Only folders that the Dock shows as folders have such a picture.
        func tile(_ type: String, _ path: String, displayas: Int) -> [String: Any] {
            ["tile-type": type, "tile-data": ["displayas": displayas, "file-data": ["_CFURLString": "file://\(path)/"]]]
        }
        let others = [tile("directory-tile", "/tmp/shown-as-folder", displayas: 1), tile("directory-tile", "/tmp/pile", displayas: 0),
                      tile("file-tile", "/tmp/file", displayas: 1)]
        let shares = DockWatcher.folderShares(of: others, known: ["/tmp/shown-as-folder": 0.9])
        #expect(shares == ["/tmp/shown-as-folder": 0.9])
    }

    @Test func aGapWithAThinLineInItIsNotCut() {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat = 48) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        let urls = ["A", "B", "C"].map { URL(fileURLWithPath: "/Applications/\($0).app") }
        let places = [
            place(.item(urls[0]), 270), place(.spacer, 318, 24), place(.item(urls[1]), 342), place(.spacer, 390, 24),
            place(.item(urls[2]), 414),
        ]
        let geometry = DockGeometry(measure: DockMeasure(start: 262, length: 208, thickness: 60, places: places),
                                    endsWithGap: false, screen: screen)
        #expect(geometry.cuts(inset: 5).count == 2 && geometry.whole(before: []) == geometry)
        // The line in front of the last item is within a block, which goes on over its gap.
        let whole = geometry.whole(before: [urls[2]])
        #expect(whole.cuts(inset: 5) == [CGRect(x: 323, y: 0, width: 14, height: 65)])
        #expect(whole.items == geometry.items && whole.bar == geometry.bar)
        // The same in a Dock at the left, which goes from the top down: the gap is above its item.
        let left = DockGeometry(measure: DockMeasure(start: 262, length: 208, thickness: 60, places: places),
                                side: .left, endsWithGap: false, screen: screen)
        #expect(left.cuts(inset: 5).count == 2 && left.whole(before: [urls[2]]) == left)
        #expect(left.whole(before: [urls[0]]).spaces == [CGRect(x: 0, y: 390, width: 65, height: 24)])
    }

    @Test func theDockIsCutAtItsGaps() throws {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat = 48) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        // Two gaps side by side are one, and the place of the Dock's own line, in front of what follows the apps,
        // is one more.
        let measure = DockMeasure(start: 262, length: 440, thickness: 60, places: [
            place(.item(nil), 270), place(.spacer, 318, 24), place(.item(nil), 342), place(.spacer, 390, 24),
            place(.spacer, 414, 24), place(.item(nil), 438), place(.separator, 486, 21.6), place(.item(nil), 507.6),
            place(.spacer, 555.6, 8), place(.item(nil), 563.6), place(.item(nil), 611.6),
        ])
        let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        #expect(geometry.spaces == [CGRect(x: 318, y: 0, width: 24, height: 65), CGRect(x: 390, y: 0, width: 48, height: 65),
                                    CGRect(x: 486, y: 0, width: 21.6, height: 65), CGRect(x: 555.6, y: 0, width: 8, height: 65)])
        // A block reaches a little beyond its items. Of the narrow gap, which has no room for that on both sides,
        // a little stays open all the same: the blocks take less of it.
        let cuts = geometry.cuts(inset: 5)
        #expect(cuts.prefix(2) == [CGRect(x: 323, y: 0, width: 14, height: 65), CGRect(x: 395, y: 0, width: 38, height: 65)])
        #expect(cuts.count == 4 && abs(cuts[2].minX - 491) < 0.01 && abs(cuts[2].width - 11.6) < 0.01)
        #expect(abs(cuts[3].minX - 557.6) < 0.01 && abs(cuts[3].width - DockGeometry.leastCut) < 0.01)
        // A gap that is narrower than that is no cut.
        let tight = DockMeasure(start: 262, length: 200, thickness: 60, places: [
            place(.item(nil), 270), place(.spacer, 318, 3), place(.item(nil), 321),
        ])
        #expect(DockGeometry(measure: tight, endsWithGap: false, screen: screen).cuts(inset: 5).isEmpty)
        #expect(geometry.strip(of: screen, margin: 6) == CGRect(x: 0, y: 0, width: 1920, height: 71))
        // The same part of the screen as the Dock's settings give, for icons of 40 points.
        #expect(DockCover.strip(of: screen, at: DockEdge(thickness: 65)) == CGRect(x: 0, y: 0, width: 1920, height: 71))
        // What is recorded stays while the Dock is in it: a bar that is two points thicker while its items
        // grow is, and so is the thinner one again. A recording of another part begins without a picture.
        func side(_ thickness: CGFloat) -> DockGeometry {
            DockGeometry(measure: DockMeasure(start: 40, length: 1000, thickness: thickness, places: []), side: .right, endsWithGap: false, screen: screen)
        }
        let first = DockCover.part(for: side(47), of: screen, recorded: nil)
        #expect(first == CGRect(x: 1858, y: 0, width: 62, height: 1080))
        #expect(DockCover.part(for: side(49), of: screen, recorded: first) == first)
        #expect(DockCover.part(for: side(47), of: screen, recorded: first) == first)
        // Not one that is too small for the Dock, or much larger than it.
        #expect(DockCover.part(for: side(53), of: screen, recorded: first) == CGRect(x: 1852, y: 0, width: 68, height: 1080))
        #expect(DockCover.part(for: side(30), of: screen, recorded: first) == CGRect(x: 1875, y: 0, width: 45, height: 1080))

        // A small gap is half as long as an item, which is 44 points at this thickness. A block takes none of it
        // beyond its items, or a share, which is as much at a gap of any width.
        #expect(geometry.inset(taking: 0) == 0 && geometry.inset(taking: 0.25) == 5.5)
        let usual = DockGeometry(measure: DockMeasure(start: 0, length: 500, thickness: 70, places: []), endsWithGap: false, screen: screen)
        #expect(abs(usual.inset(taking: SorterSettings().blockPadding) - 5) < 0.01)

        let cover = geometry.cover(inset: 5, radius: 18, margin: 6)
        func isCovered(_ x: CGFloat, _ y: CGFloat) -> Bool { cover.contains(CGPoint(x: x, y: y)) }
        // The gap, from the screen's edge to beyond the bar.
        #expect(isCovered(330, 1) && isCovered(330, 35) && isCovered(330, 70) && !isCovered(330, 72))
        // The blocks on both sides, but not what their round corners leave free.
        #expect(!isCovered(318, 35) && !isCovered(342, 35) && !isCovered(300, 62))
        #expect(isCovered(321, 64) && isCovered(339, 6) && isCovered(321, 68))
        // Nothing where there is no gap.
        #expect(!isCovered(470, 35) && !isCovered(550, 35) && !isCovered(280, 68))
        // The Dock's own line is under a cut.
        #expect(isCovered(497, 35) && !isCovered(489, 35) && !isCovered(504, 35))
        // The narrow gap is one too.
        #expect(isCovered(559.6, 35))
        #expect(isCovered(414, 35))
        // Nor at the ends of the Dock, which keep the corners the Dock gives them.
        #expect(!isCovered(263, 6) && !isCovered(258, 35) && !isCovered(701, 64))
        // No further beyond the bar than its margin: above that is the name that the Dock shows for an item.
        #expect(isCovered(330, 68) && !isCovered(330, 100) && !isCovered(321, 100))
        // Beside a block whose items grow under the pointer, only the line at the bar's edge: such items
        // reach beyond the bar. The gap itself is covered as far as ever.
        let narrow = geometry.cover(inset: 5, radius: 18, margin: 6, beside: 1)
        #expect(cover.contains(CGPoint(x: 321, y: 68)) && !narrow.contains(CGPoint(x: 321, y: 68)))
        #expect(narrow.contains(CGPoint(x: 321, y: 64.5)) && narrow.contains(CGPoint(x: 330, y: 70)))
        // Blocks with square corners leave nothing free but the gaps themselves.
        let square = geometry.cover(inset: 5, radius: 0, margin: 6)
        #expect(square.contains(CGPoint(x: 330, y: 35)) && square.contains(CGPoint(x: 324, y: 70)))
        #expect(!square.contains(CGPoint(x: 321, y: 64)) && !square.contains(CGPoint(x: 339, y: 6)))
    }

    @Test func theLineAtTheEdgeOfTheBarIsCoveredAllAlongABlock() throws {
        let measure = DockMeasure(start: 262, length: 440, thickness: 60, places: [
            DockMeasure.Place(kind: .item(nil), start: 270, length: 48), DockMeasure.Place(kind: .spacer, start: 318, length: 24),
            DockMeasure.Place(kind: .item(nil), start: 342, length: 48),
        ])
        // The bar is from 5 to 65 above the screen's edge.
        let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        let cover = geometry.cover(inset: 5, radius: 18, margin: 6, roundsEnds: true, trim: 1)
        func isCovered(_ x: CGFloat, _ y: CGFloat) -> Bool { cover.contains(CGPoint(x: x, y: y)) }
        // Both long sides of both blocks, a little beyond the bar and a point into it, and no more.
        for x in [300.0, 500, 680] as [CGFloat] {
            #expect(isCovered(x, 4) && isCovered(x, 5.5) && isCovered(x, 64.5) && isCovered(x, 66))
            #expect(!isCovered(x, 6.5) && !isCovered(x, 35) && !isCovered(x, 63.5))
            // The shadow beyond the bar stays.
            #expect(!isCovered(x, 2) && !isCovered(x, 68))
        }
        // The bar goes on 8 points beyond its first item, and a block 5 beyond its items at a gap. The two ends
        // of the Dock are made that much nearer, for blocks with as much room at both their ends.
        #expect(geometry.endRoom == 8)
        #expect(isCovered(264.5, 35) && !isCovered(265.5, 35) && isCovered(699.5, 35) && !isCovered(698.5, 35))
        // No nearer than the line is, for blocks that take more at a gap than the bar has at its ends.
        let wide = geometry.cover(inset: 9, radius: 18, margin: 6, roundsEnds: true, trim: 1)
        #expect(wide.contains(CGPoint(x: 262.5, y: 35)) && !wide.contains(CGPoint(x: 263.5, y: 35)))
        // A Dock in one piece has the same room at both ends as it is, and keeps it.
        let piece = DockGeometry(
            measure: DockMeasure(start: 262, length: 64, thickness: 60, places: [DockMeasure.Place(kind: .item(nil), start: 270, length: 48)]),
            endsWithGap: false, screen: screen
        ).cover(inset: 5, radius: 18, margin: 6, roundsEnds: true, trim: 1)
        #expect(piece.contains(CGPoint(x: 262.5, y: 35)) && !piece.contains(CGPoint(x: 263.5, y: 35)))
        // Also without rounder ends, where only the bar itself is covered.
        let kept = geometry.cover(inset: 5, radius: 18, margin: 6, trim: 1)
        #expect(kept.contains(CGPoint(x: 262.5, y: 35)) && !kept.contains(CGPoint(x: 263.5, y: 35)) && !kept.contains(CGPoint(x: 258, y: 35)))
        // Left to a mend, the side that faces the middle of the screen is not covered. The other one is,
        // and so are the corners of the blocks at the gap.
        let mended = geometry.cover(inset: 5, radius: 18, margin: 6, roundsEnds: true, trim: 1, mends: true)
        #expect(geometry.mend() == CGRect(x: 262, y: 64, width: 440, height: 2))
        #expect(geometry.mend(slack: 2) == CGRect(x: 262, y: 60, width: 440, height: 6))
        #expect(geometry.outerMends(slack: 2) == [CGRect(x: 262, y: 66, width: 440, height: 4)])
        #expect(!mended.contains(CGPoint(x: 500, y: 64.5)) && !mended.contains(CGPoint(x: 500, y: 65.5)) && mended.contains(CGPoint(x: 500, y: 5.5)))
        #expect(mended.contains(CGPoint(x: 322.5, y: 66.5)) && mended.contains(CGPoint(x: 330, y: 66.5)))
        // Without it the sides are left alone.
        let plain = geometry.cover(inset: 5, radius: 18, margin: 6, roundsEnds: true)
        #expect(!plain.contains(CGPoint(x: 500, y: 5.5)) && !plain.contains(CGPoint(x: 500, y: 64.5)))
        // At a side the long sides are the left and right ones.
        let right = DockGeometry(measure: DockMeasure(start: 40, length: 1000, thickness: 46, places: []), side: .right, endsWithGap: false, screen: screen)
        let across = right.cover(inset: 5, radius: 12, margin: 6, roundsEnds: true, trim: 1)
        #expect(across.contains(CGPoint(x: 1869.5, y: 500)) && across.contains(CGPoint(x: 1914.5, y: 500)))
        #expect(!across.contains(CGPoint(x: 1871, y: 500)) && !across.contains(CGPoint(x: 1892, y: 500)))
        #expect(right.mend() == CGRect(x: 1868, y: 40, width: 2, height: 1000))
        let left = DockGeometry(measure: DockMeasure(start: 40, length: 1000, thickness: 46, places: []), side: .left, endsWithGap: false, screen: screen)
        #expect(left.bar.maxX == 51 && left.mend() == CGRect(x: 50, y: 40, width: 2, height: 1000)
                && left.mend(slack: 2) == CGRect(x: 46, y: 40, width: 6, height: 1000)
                && left.outerMends(slack: 2) == [CGRect(x: 52, y: 40, width: 4, height: 1000)]
                && right.outerMends(slack: 2) == [CGRect(x: 1864, y: 40, width: 4, height: 1000)])
    }

    @Test func theEndsOfTheDockCanBeRounder() throws {
        let measure = DockMeasure(start: 262, length: 440, thickness: 60, places: [
            DockMeasure.Place(kind: .item(nil), start: 270, length: 48), DockMeasure.Place(kind: .spacer, start: 318, length: 24),
            DockMeasure.Place(kind: .item(nil), start: 342, length: 48),
        ])
        let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        let cover = geometry.cover(inset: 5, radius: 30, margin: 6, roundsEnds: true)
        func isCovered(_ x: CGFloat, _ y: CGFloat) -> Bool { cover.contains(CGPoint(x: x, y: y)) }
        // The Dock's own corners at both ends, and its shadow beyond them.
        #expect(isCovered(263, 6) && isCovered(263, 64) && isCovered(701, 6) && isCovered(701, 64))
        #expect(isCovered(258, 35) && isCovered(706, 35) && !isCovered(255, 35) && !isCovered(709, 35))
        // The blocks themselves, which are half circles at their ends when they are this round.
        // They begin as far from the first item and end as far from the last as they are from those at the gap.
        #expect(isCovered(264, 35) && !isCovered(266, 35) && !isCovered(295, 6) && !isCovered(295, 35))
        #expect(isCovered(700, 35) && !isCovered(698, 35))
        // The shadow along the bar stays where the corners do not reach.
        #expect(!isCovered(500, 68) && isCovered(680, 68))
        // A Dock without gaps has ends all the same.
        let whole = DockGeometry(measure: DockMeasure(start: 262, length: 440, thickness: 60, places: []), endsWithGap: false, screen: screen)
        #expect(whole.cover(inset: 5, radius: 30, margin: 6).isEmpty)
        let round = whole.cover(inset: 5, radius: 30, margin: 6, roundsEnds: true)
        #expect(round.contains(CGPoint(x: 263, y: 6)) && !round.contains(CGPoint(x: 480, y: 35)))
        // At a side, the ends are at the top and bottom.
        let left = DockGeometry(measure: DockMeasure(start: 40, length: 1000, thickness: 46, places: []), side: .left, endsWithGap: false, screen: screen)
        let across = left.cover(inset: 5, radius: 23, margin: 6, roundsEnds: true)
        #expect(across.contains(CGPoint(x: 6, y: 41)) && across.contains(CGPoint(x: 50, y: 1039)) && across.contains(CGPoint(x: 28, y: 36)))
        #expect(!across.contains(CGPoint(x: 28, y: 41)) && !across.contains(CGPoint(x: 28, y: 500)) && !across.contains(CGPoint(x: 28, y: 33)))
    }

    /// A picture of the screen at a bar whose every row has a grey of its own, on a blue ground, drawn over
    /// with `fills`. Gives back the colour at a place on the screen.
    /// What a bar with a grey of its own in each row looks like on blue with `fills` over it, as a way to ask
    /// for the red, green and blue at a place on the screen. The bar's own corners are round.
    private func look(
        of geometry: DockGeometry, ownRadius: CGFloat, with fills: (DockGeometry.ScreenPicture) -> [DockGeometry.EndFill]
    ) throws -> (CGFloat, CGFloat) -> [UInt8] {
        let bar = geometry.bar
        let (width, height) = (Int(bar.width), Int(bar.height))
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        func context() throws -> CGContext {
            try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                   space: space, bitmapInfo: info))
        }
        let drawn = try context()
        drawn.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        drawn.fill(CGRect(x: 0, y: 0, width: width, height: height))
        drawn.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerWidth: ownRadius,
                             cornerHeight: ownRadius, transform: nil))
        drawn.clip()
        let along = geometry.side == .bottom ? height : width
        for row in 0..<along {
            let grey = CGFloat(row + 100) / 255
            drawn.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
            drawn.fill(geometry.side == .bottom ? CGRect(x: 0, y: row, width: width, height: 1)
                : CGRect(x: row, y: 0, width: 1, height: height))
        }
        let bytes = try #require(drawn.data).assumingMemoryBound(to: UInt8.self)
        let picture = DockGeometry.ScreenPicture(
            bytes: bytes, width: width, height: height, bytesPerRow: drawn.bytesPerRow, rect: bar, space: space, bitmapInfo: info
        )
        let result = try context()
        result.draw(try #require(drawn.makeImage()), in: CGRect(x: 0, y: 0, width: width, height: height))
        for fill in fills(picture) { result.draw(fill.image, in: fill.frame.offsetBy(dx: -bar.minX, dy: -bar.minY)) }
        let image = try #require(result.makeImage())
        let data = try #require(image.dataProvider?.data as Data?)
        return { x, y in
            let at = ((height - 1 - Int(y - bar.minY)) * image.bytesPerRow) + Int(x - bar.minX) * 4
            return Array(data[at..<at + 3])
        }
    }

    @Test func theEndsOfTheDockCanBeLessRound() throws {
        let measure = DockMeasure(start: 100, length: 400, thickness: 70, places: [])
        let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        #expect(geometry.bar == CGRect(x: 100, y: 5, width: 400, height: 70))
        func grey(_ row: Int) -> [UInt8] { [UInt8(row + 100), UInt8(row + 100), UInt8(row + 100)] }
        let blue: [UInt8] = [0, 0, 255]
        let round = try look(of: geometry, ownRadius: 21) { _ in [] }
        #expect(round(100, 74) == blue && round(499, 5) == blue && round(110, 40) == grey(35))
        // Square: the bar goes on into all four corners, each row in its own colour.
        var count = 0
        let square = try look(of: geometry, ownRadius: 21) { picture in
            let fills = geometry.endFills(from: picture, radius: 0, ownRadius: 21)
            count = fills.count
            return fills
        }
        #expect(count == 4)
        #expect(square(104, 70) == grey(65) && square(104, 9) == grey(4) && square(495, 70) == grey(65) && square(495, 9) == grey(4))
        #expect(square(102, 64) == grey(59) && square(497, 15) == grey(10))
        // At the very corner is the bar's edge, which has some of what is behind the bar.
        let corner = square(100, 74)
        #expect(corner != blue && corner[0] > 80 && corner[0] == corner[1])
        // What was the bar's stays as it was, and so does all that is not a corner.
        #expect(square(130, 74) == grey(69) && square(115, 60) == grey(55) && square(100, 40) == grey(35))
        // A little round: the bar goes on up to the new corner, and no further.
        let less = try look(of: geometry, ownRadius: 21) { picture in
            geometry.endFills(from: picture, radius: 10, ownRadius: 21)
        }
        #expect(less(100, 74) == blue && less(106, 68) == grey(63) && less(102, 62) == grey(57) && less(499, 5) == blue)
        // As round as the Dock has them or rounder, there is nothing to add.
        let nothing = try look(of: geometry, ownRadius: 21) { picture in
            geometry.endFills(from: picture, radius: 21, ownRadius: 21)
        }
        #expect(nothing(100, 74) == blue)
        // At a side, the rows of a corner go across the screen.
        let left = DockGeometry(measure: DockMeasure(start: 40, length: 400, thickness: 70, places: []), side: .left,
                                endsWithGap: false, screen: screen)
        let across = try look(of: left, ownRadius: 21) { picture in
            left.endFills(from: picture, radius: 0, ownRadius: 21)
        }
        #expect(left.bar == CGRect(x: 5, y: 40, width: 70, height: 400))
        #expect(across(9, 44) == grey(4) && across(70, 435) == grey(65) && across(9, 435) == grey(4) && across(40, 200) == grey(35))
    }

    @Test func aRowOfTheBarIsDrawnOutToALessRoundCorner() {
        func source(_ along: CGFloat, _ across: CGFloat, radius: CGFloat = 0) -> CGFloat? {
            DockGeometry.endSource(along: along, across: across, radius: radius, ownRadius: 18)
        }
        // Beside the icons' tops the Dock's own corner begins 6.7 from the bar's end, and its rim goes to the end.
        #expect(abs(source(0, 4)! - 6.686) < 0.001 && abs(source(2, 4)! - 8.686) < 0.001)
        // After the rim the row is stretched, up to where it is left as it is.
        #expect(abs(source(10, 4)! - 14.457) < 0.001 && abs(source(23.99, 4)! - 23.99) < 0.01 && source(24, 4) == nil)
        // A row in the rim of the bar's long side is stretched from beyond the Dock's own corner and its rim.
        #expect(abs(source(0, 0)! - 21) < 0.001 && abs(source(12, 0)! - 22.5) < 0.001 && source(24, 0) == nil)
        // Beside the icons there is less room, and no need for much: the corner is nearly at the end there.
        #expect(source(7.99, 12)! > 7.9 && source(8, 12) == nil && source(0, 12)! < 1.1)
        // A corner that is only less round begins further in, and before it nothing changes.
        #expect(source(2, 1, radius: 10) == nil && source(6, 1, radius: 10) != nil)
        // Beyond the Dock's own corner, and for one that is as round, there is nothing to do.
        #expect(source(3, 18) == nil && source(3, 40) == nil && source(3, 2, radius: 18) == nil)
    }

    @Test func aDockAtASideIsCutAcross() throws {
        let measure = DockMeasure(start: 40, length: 1000, thickness: 46, places: [
            DockMeasure.Place(kind: .item(nil), start: 900, length: 34),
            DockMeasure.Place(kind: .spacer, start: 880, length: 20),
            DockMeasure.Place(kind: .item(nil), start: 846, length: 34),
        ])
        let left = DockGeometry(measure: measure, side: .left, endsWithGap: false, screen: screen)
        #expect(left.cuts(inset: 5) == [CGRect(x: 0, y: 885, width: 51, height: 10)])
        #expect(left.strip(of: screen, margin: 6) == CGRect(x: 0, y: 0, width: 57, height: 1080))
        let cover = left.cover(inset: 5, radius: 14, margin: 6)
        #expect(cover.contains(CGPoint(x: 28, y: 890)) && cover.contains(CGPoint(x: 55, y: 890)))
        #expect(!cover.contains(CGPoint(x: 28, y: 870)) && !cover.contains(CGPoint(x: 58, y: 890)))
        let right = DockGeometry(measure: measure, side: .right, endsWithGap: false, screen: screen)
        #expect(right.strip(of: screen, margin: 6) == CGRect(x: 1863, y: 0, width: 57, height: 1080))
        #expect(right.cover(inset: 5, radius: 14, margin: 6).contains(CGPoint(x: 1865, y: 890)))
    }

    @Test func gapsAreWorkedOutWithoutTheDocksWord() throws {
        let geometry = try #require(DockGeometry(contents: contents([["A", "B"], ["C"]]), extras: 0, tileSize: 53, screen: screen))
        let space = try #require(geometry.spaces.first)
        // Between B and C, and half as wide as an app.
        #expect(space.minX == geometry.items[1].frame.maxX && space.maxX == geometry.items[2].frame.minX)
        #expect(abs(space.width - geometry.items[0].frame.width / 2) < 0.01)
        // And the place of the Dock's own line, after C: the folders and the Trash are a block of their own.
        let line = try #require(geometry.spaces.last)
        #expect(geometry.spaces.count == 2 && line.minX == geometry.items[2].frame.maxX)
        #expect(abs(line.width - geometry.items[0].frame.width * 0.45) < 0.01)
        #expect(geometry.ownLines.count == 1 && abs(geometry.ownLines[0].midX - line.midX) < 0.01)
    }

    @Test func aDockAtASideGoesFromTheTopDown() throws {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let safari = URL(fileURLWithPath: "/Applications/Safari.app")
        let mail = URL(fileURLWithPath: "/Applications/Mail.app")
        // Safari is above Mail, with a gap of 20 between them.
        let measure = DockMeasure(start: 40, length: 1000, thickness: 46, places: [
            DockMeasure.Place(kind: .item(safari), start: 900, length: 34),
            DockMeasure.Place(kind: .spacer, start: 880, length: 20),
            DockMeasure.Place(kind: .item(mail), start: 846, length: 34),
        ])
        let left = DockGeometry(measure: measure, side: .left, endsWithGap: false, screen: screen)
        #expect(left.bar == CGRect(x: 5, y: 40, width: 46, height: 1000))
        #expect(left.items[0].frame == CGRect(x: 0, y: 900, width: 51, height: 34))
        #expect(left.gap(between: left.items[0].frame, and: left.items[1].frame) == 890)
        // In front of a line is above it: at Safari, which is the upper end of the gap.
        #expect(left.gap(between: left.items[0].frame, and: left.items[1].frame, at: 0) == 900)
        #expect(left.gap(between: left.items[0].frame, and: left.items[1].frame, at: 1, margin: 2) == 882)
        #expect(left.gap(between: left.items[0].frame, and: left.items[1].frame, at: 0.25) == 895)
        let right = DockGeometry(measure: measure, side: .right, endsWithGap: false, screen: screen)
        #expect(right.bar == CGRect(x: 1869, y: 40, width: 46, height: 1000))
        #expect(right.items[1].frame == CGRect(x: 1869, y: 846, width: 51, height: 34))
    }
}

@Suite struct DockCoverWindowsTests {
    private let strip = CGRect(x: 0, y: 998, width: 1920, height: 82)
    private let dock: pid_t = 500
    private let own: pid_t = 600

    private func window(_ id: Int, of owner: pid_t, layer: Int, at bounds: CGRect) -> [String: Any] {
        [
            kCGWindowNumber as String: CGWindowID(id), kCGWindowOwnerPID as String: owner, kCGWindowLayer as String: layer,
            kCGWindowBounds as String: bounds.dictionaryRepresentation,
        ]
    }

    private func leftOut(_ windows: [[String: Any]]) -> Set<CGWindowID> {
        DockCover.leftOut(of: windows, near: strip, dock: dock, level: 20) { $0 == own }
    }

    /// Every process with a window that is left out costs the system's recorder time, each time the windows
    /// to leave out change: with the items of the menu bar among them, twenty processes and nine seconds.
    @Test func leavesOutOnlyWhatOfOthersCanBeInFrontOfTheDock() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let windows = [
            window(1, of: 700, layer: 25, at: CGRect(x: 1700, y: 0, width: 30, height: 30)),
            window(2, of: 701, layer: 101, at: CGRect(x: 300, y: 30, width: 200, height: 400)),
            window(3, of: 702, layer: 1000, at: screen),
            window(4, of: 703, layer: 101, at: CGRect(x: 300, y: 700, width: 200, height: 300)),
            window(5, of: 704, layer: 0, at: screen),
            window(6, of: 705, layer: 25, at: .zero),
        ]
        #expect(leftOut(windows) == [3, 4])
    }

    @Test func leavesOutTheDockAndThisAppWhereverTheyAre() {
        let windows = [
            window(1, of: dock, layer: 20, at: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
            window(2, of: dock, layer: -2147483624, at: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
            window(3, of: dock, layer: 20, at: .zero),
            window(4, of: own, layer: 21, at: .zero),
            window(5, of: own, layer: 19, at: .zero),
            window(6, of: own, layer: 0, at: CGRect(x: 0, y: 900, width: 800, height: 180)),
            window(7, of: 700, layer: 21, at: CGRect(x: 0, y: 1000, width: 100, height: 50)),
        ]
        #expect(leftOut(windows) == [1, 3, 4, 5])
    }
}
