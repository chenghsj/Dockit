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
        let spacer = DockItem.gaps(halves: 1)[0].raw
        let apps = groups.map { $0.map { Fixture.tile($0, $0) } }
        return DockContents(apps: Array(apps.joined(separator: [spacer])), others: [Fixture.downloads])
    }

    @Test func theGapBeforeRunningAppsIsAfterTheLastApp() throws {
        var dock = contents([["A", "B"], ["C"]])
        #expect(try #require(DockGeometry(contents: dock, extras: 2, tileSize: 53, screen: screen)).runningGap == nil)
        dock.apps.append(DockItem.gaps(halves: 1)[0].raw)
        let geometry = try #require(DockGeometry(contents: dock, extras: 2, tileSize: 53, screen: screen))
        let last = try #require(geometry.items.last?.frame)
        // In the middle of the gap, which is half as wide as an app.
        #expect(abs(try #require(geometry.runningGap) - (last.maxX + last.width / 4)) < 0.01)
        // With nothing after it, there is nothing to set apart.
        #expect(try #require(DockGeometry(contents: dock, extras: 0, tileSize: 53, screen: screen)).runningGap == nil)
        // A wide gap is a large one and a small one side by side, with the line in the middle of both.
        dock.apps.insert(DockItem.gaps(halves: 2)[0].raw, at: dock.apps.count - 1)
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
        // A line in front of each app has a place where there is a gap. The gap after Spotify is around 263.15.
        let lines = geometry.places(of: geometry.items.map { line(before: $0.url) })
        #expect(lines.map(\.line.url?.lastPathComponent) == ["Firefox.app", "Mail.app", "Gemini.app", "Terminal.app", "Fubon.app"])
        #expect(abs(lines[0].frame.midX - 263.15) <= 1)
    }

    /// The Dock and this app's settings need not write a place the same way.
    @Test func aLineFindsItsItemHoweverThePlaceIsWritten() throws {
        let geometry = try #require(DockGeometry(contents: contents([["Spotify"], ["Mail"]]), extras: 0, tileSize: 53, screen: screen))
        let mail = try #require(geometry.items.last)
        let folder = mail.url.deletingLastPathComponent()
        let other = URL(fileURLWithPath: folder.path + "/../" + folder.lastPathComponent + "/" + mail.url.lastPathComponent)
        #expect(other.path != mail.path)
        #expect(geometry.places(of: [line(before: other)]).map(\.frame) == geometry.places(of: [line(before: mail.url)]).map(\.frame))
        #expect(geometry.places(of: [line(before: other)]).count == 1)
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

    // MARK: Lines

    private func line(before url: URL?, at position: Double = 0.5, shape: DividerStyle.Shape = .solid, thickness: Double = 1) -> DockLine {
        var style = DividerStyle()
        (style.shape, style.thickness) = (shape, thickness)
        return DockLine(url: url, category: .other, style: style, position: position)
    }

    private let safari = URL(fileURLWithPath: "/Applications/Safari.app")
    private let mail = URL(fileURLWithPath: "/Applications/Mail.app")

    /// The Finder, a gap from 318 to 342, Safari, a gap from 390 to 414, Mail, and a gap from 462 to 486 in front of an
    /// app that is open without a place. The Finder is first at a side as well, where it is at the top.
    private func dockWithGaps(side: DockEdge.Side = .bottom, thickness: CGFloat = 60, endsWithGap: Bool = true) -> DockGeometry {
        let kinds: [(DockMeasure.Place.Kind, CGFloat)] = [
            (.item(nil), 48), (.spacer, 24), (.item(safari), 48), (.spacer, 24), (.item(mail), 48), (.spacer, 24), (.item(nil), 48),
        ]
        var at: CGFloat = 270
        let places = kinds.map { kind, length in
            defer { at += length }
            return DockMeasure.Place(kind: kind, start: side == .bottom ? at : 804 - at - length, length: length)
        }
        return DockGeometry(measure: DockMeasure(start: 262, length: 280, thickness: thickness, places: places), side: side,
                            endsWithGap: endsWithGap, screen: screen)
    }

    @Test func aLineIsWhereItWasPutInItsGap() {
        let dock = dockWithGaps()
        func middle(_ line: DockLine) -> CGFloat? { dock.places(of: [line]).first?.frame.midX }
        // A square as large as the bar is thick, in the middle of it.
        #expect(dock.places(of: [line(before: mail)]).map(\.frame) == [CGRect(x: 372, y: 5, width: 60, height: 60)])
        // From the item in front of the gap to the one after it, and no closer to either than its own half and two points.
        #expect(middle(line(before: mail, at: 0, thickness: 2)) == 393 && middle(line(before: mail, at: 1, thickness: 2)) == 411)
        #expect(middle(line(before: mail, at: 0.25, thickness: 4)) == 398)
        // A dot is wider than a line of the same thickness.
        #expect(middle(line(before: mail, at: 0, shape: .dot, thickness: 2)) == 395)
        // One that leaves no room is in the middle, wherever it was put.
        #expect(middle(line(before: mail, at: 0, shape: .dot, thickness: 12)) == 402)
        // The Finder is not among the items, so the first app has no neighbour to measure from.
        #expect(middle(line(before: safari)) == 330 && middle(line(before: safari, at: 1, thickness: 2)) == 339)
        // In front of the apps without a place it is the same.
        #expect(middle(line(before: nil)) == 474)
        #expect(middle(line(before: nil, at: 0, thickness: 2)) == 465 && middle(line(before: nil, at: 1, thickness: 2)) == 483)
    }

    @Test func aLineWithoutAGapIsLeftOut() {
        let dock = dockWithGaps(endsWithGap: false)
        let gone = URL(fileURLWithPath: "/Applications/Gone.app")
        let places = dock.places(of: [line(before: nil), line(before: mail), line(before: gone), line(before: safari)])
        #expect(places.map(\.line.url) == [mail, safari])
        // Apps that touch, as before the gap is in the Dock, and a first app right after the Finder.
        let close = DockGeometry(measure: DockMeasure(start: 262, length: 200, thickness: 60, places: [
            DockMeasure.Place(kind: .item(nil), start: 270, length: 48), DockMeasure.Place(kind: .item(safari), start: 318, length: 48),
            DockMeasure.Place(kind: .item(mail), start: 366, length: 48),
        ]), endsWithGap: false, screen: screen)
        #expect(close.places(of: [line(before: safari), line(before: mail)]).isEmpty)
    }

    @Test func aLineInADockAtASideIsAboveItsApp() {
        // From the top down the gaps are from 486 to 462, 414 to 390 and 342 to 318.
        let left = dockWithGaps(side: .left)
        #expect(left.places(of: [line(before: mail)]).map(\.frame) == [CGRect(x: 5, y: 372, width: 60, height: 60)])
        let lines = [line(before: safari), line(before: mail, at: 0, thickness: 2), line(before: mail, at: 1, thickness: 2), line(before: nil)]
        #expect(left.places(of: lines).map(\.frame.midY) == [474, 411, 393, 330])
        let right = dockWithGaps(side: .right)
        #expect(right.places(of: [line(before: mail)]).map(\.frame) == [CGRect(x: 1855, y: 372, width: 60, height: 60)])
        // On whole points, also in a bar that ends between two.
        let uneven = dockWithGaps(side: .right, thickness: 60.7).places(of: [line(before: mail)])
        #expect(uneven.map(\.frame) == [CGRect(x: 1854, y: 372, width: 61, height: 61)])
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

    @Test func itemsThatGrowReachBeyondTheBar() {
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

    @Test(arguments: [0, 1, 2] as [CGFloat])
    func everyBlockHasItsPicturesInTheMiddleAlsoWhereTheDockLeavesLessRoom(scale: CGFloat) {
        // With a scale, as the Dock is seen with its end moved by whole pixels: then all of them are alike.
        // A Dock as it was found, in blocks of 3, 5, 7, 5 and 1 apps, with its own line, a folder and the Trash last. From
        // one picture to the next there are 39.36 points at a gap, and 5.36 less at the line.
        var (places, start, pictures) = ([DockMeasure.Place](), CGFloat(298.3), [(first: CGFloat, last: CGFloat)]())
        func add(_ kind: DockMeasure.Place.Kind, _ length: CGFloat) {
            places.append(DockMeasure.Place(kind: kind, start: start, length: length))
            start += length
        }
        func add(pictures widths: [CGFloat]) {
            pictures.append((start + (52 - widths[0]) / 2, start + 52 * CGFloat(widths.count) - (52 - widths.last!) / 2))
        }
        let (app, downloads) = (URL(fileURLWithPath: "/Applications/Some.app"), URL(fileURLWithPath: "/Users/someone/Downloads"))
        for count in [3, 5, 7, 5, 1] {
            if !places.isEmpty { add(.spacer, 26) }
            add(pictures: Array(repeating: 48 * 0.805, count: count))
            for _ in 0..<count { add(.item(app), 52) }
        }
        add(.separator, 23.4)
        add(pictures: [48 * 0.92, 48 * 0.75])
        add(.item(downloads), 52)
        add(.item(nil), 52)
        var dock = DockGeometry(measure: DockMeasure(start: 290, length: 1340, thickness: 68, places: places), endsWithGap: false, screen: screen) {
            $0 == downloads ? 0.92 : nil
        }
        let inset = dock.inset(taking: 0.185)
        // The same whatever room the blocks take, and while an app's place is still growing.
        #expect([inset, 0, 13, 26].allSatisfy { abs(dock.lackAtFolders(inset: $0) - 5.36) < 0.001 })
        var growing = dock
        growing.items[4].frame.size.width = 20
        #expect(abs(growing.lackAtFolders(inset: inset) - 5.36) < 0.001)
        if scale > 0 {
            let more = (dock.lackAtFolders(inset: inset) * scale).rounded() / scale
            dock = dock.opened(by: more)
            pictures[5] = (pictures[5].first + more, pictures[5].last + more)
            #expect(dock.bar == CGRect(x: 290, y: dock.bar.minY, width: 1340 + more, height: 68))
        }
        let cuts = dock.cuts(inset: inset)
        #expect(cuts.count == 5)
        for index in 1..<cuts.count {
            let before = pictures[index].first - cuts[index - 1].maxX, after = cuts[index].minX - pictures[index].last
            #expect(abs(before - after) < 0.01 && before > 9, "block \(index): \(before), \(after)")
            #expect(abs(cuts[index].width - cuts[index - 1].width) < 1.4, "\(cuts.map(\.width))")
        }
        #expect(cuts.allSatisfy { abs($0.width - 16.38) < (scale > 0 ? 0.2 : 1) }, "\(cuts.map(\.width))")
        // The room in a block, 11.49 points of it, is then the same everywhere as well.
        if scale > 0 {
            let rooms = (1...5).map { pictures[$0].first - cuts[$0 - 1].maxX }
            #expect(rooms.allSatisfy { abs($0 - 11.49) < 0.25 }, "\(rooms)")
        }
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
        // An icon is drawn in a square 4 points shorter than its place, and an app's picture takes 0.805 of that. A
        // folder's takes 0.92, which is 2.9325 points more at each side, and the Trash's 0.75, which is 1.4025 less.
        let folder = geometry(places, share: 0.92)
        #expect(folder.bulges.map { ($0.amount * 1000).rounded() / 1000 } == [2.932, -1.403])
        #expect(folder.bulges.map(\.frame.minX) == [680, 735])
        // The block of the two would begin 5 points in front of where an app's picture would be in the folder's
        // place. But that would leave 5.4325 points less open than of a small gap, which is 27.5 points here: each
        // of the two blocks gives way by four ninths of that, whatever room they take, and the cut by the last.
        #expect(spans(folder.cuts(inset: 5)) == [[657.586, 674.482]])
        #expect(spans(folder.cuts(inset: 4)) == [[656.586, 675.482]])
        for inset in [0, 3, 5, 8] as [CGFloat] {
            #expect(folder.cuts(inset: inset).allSatisfy { abs($0.width - (27.5 - 2 * inset - 5.4325 / 9)) < 0.001 }, "\(inset)")
        }
        // With more room for the blocks than that leaves, the least of it stays open, and all of the Dock's line.
        #expect(folder.cuts(inset: 20).allSatisfy { $0.width >= DockGeometry.leastCut && $0.minX <= 663.75 && $0.maxX >= 671.25 })
        // A gap without a line in it, with a folder after it: with more room for the blocks than the gap has,
        // both sides give way alike, and the least of it stays open.
        let gap = geometry([place(.item(nil), 600), place(.spacer, 655, 25), place(.item(downloads), 680)], share: 0.92)
        #expect(spans(gap.cuts(inset: 5)) == [[660, 672.068]] && spans(gap.cuts(inset: 7)) == [[662, 670.068]])
        let tight = gap.cuts(inset: 20)
        #expect(tight.count == 1 && abs(tight[0].width - DockGeometry.leastCut) < 0.001 && tight[0].minX < 665.5)
        // A folder that is shown as a pile of what is in it is taken for an app.
        let pile = geometry(places, share: nil)
        #expect(pile.bulges.count == 1 && spans(pile.cuts(inset: 5)) == [[658.889, 676.111]])
        // The Trash alone is as far from both ends of its block. With no app that is known, nor is how long a small gap is.
        let alone = geometry([places[0], places[1], place(.item(nil), 680)], share: 0.92)
        #expect(spans(alone.cuts(inset: 5)) == [[660, 676.403]])
        // At a side the places are from the bottom up, and so are the cuts.
        #expect(geometry(places, share: 0.92, side: .right).cuts(inset: 4).map { [($0.minY * 1000).rounded() / 1000, ($0.maxY * 1000).rounded() / 1000] } == [[656.586, 675.482]])
        // What a picture takes of its square is told from the icon: half of it here, and nothing of an empty one.
        let icon = NSImage(size: CGSize(width: 32, height: 32), flipped: false) { _ in
            NSColor.black.setFill()
            CGRect(x: 8, y: 4, width: 16, height: 20).fill()
            return true
        }
        #expect(DockGeometry.pictureShare(of: icon) == 0.5)
        #expect(DockGeometry.pictureShare(of: NSImage(size: CGSize(width: 32, height: 32))) == nil)
        // Only folders that the Dock shows as folders have such a picture. By hand, as this app makes no pile and
        // no file with the setting of a folder.
        func tile(_ type: String, _ path: String, displayas: Int) -> [String: Any] {
            ["tile-type": type, "tile-data": ["displayas": displayas, "file-data": ["_CFURLString": "file://\(path)/"]]]
        }
        let shown = DockItem.folder(at: URL(filePath: "/tmp/shown-as-folder", directoryHint: .isDirectory), name: "Shown").raw
        let others = [shown, tile("directory-tile", "/tmp/pile", displayas: 0), tile("file-tile", "/tmp/file", displayas: 1)]
        let shares = DockWatcher.folderShares(of: others, known: ["/tmp/shown-as-folder": 0.9])
        #expect(shares == ["/tmp/shown-as-folder": 0.9])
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
        let right = DockGeometry(measure: measure, side: .right, endsWithGap: false, screen: screen)
        #expect(right.strip(of: screen, margin: 6) == CGRect(x: 1863, y: 0, width: 57, height: 1080))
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

    /// A window above the Dock that was far from it at the last look at all windows and is at it now.
    @Test func findsWhatHasComeInFrontOfTheDockAmongTheWindowsOnTheScreen() {
        let windows = [
            window(1, of: dock, layer: 20, at: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
            window(2, of: own, layer: 21, at: strip),
            window(3, of: 700, layer: 500, at: CGRect(x: 900, y: 1000, width: 64, height: 64)),
            window(4, of: 700, layer: 500, at: CGRect(x: 900, y: 400, width: 64, height: 64)),
            window(5, of: 701, layer: 0, at: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        ]
        #expect(DockCover.arrivals(of: windows, near: strip, level: 20) == [3])
    }

    @Test func glancesAtTheScreenBetweenLooksAtAllWindowsWhileTheDockIsThere() {
        var looks = WindowLooks()
        #expect(looks.due(at: 100) == .all)
        #expect(looks.due(at: 100.05) == nil)
        #expect(looks.due(at: 100.11) == .onScreen)
        #expect(looks.due(at: 100.15) == nil)
        #expect(looks.due(at: 100.22) == .onScreen)
        #expect(looks.due(at: 101.01) == .all)
        #expect(looks.due(at: 101.05) == nil, "A look at all windows has those on the screen too")
    }

    /// A drag asks by itself, however seldom the Dock is looked at.
    @Test func aDragGlancesNoMoreOftenThanTheDockDoes() {
        var looks = WindowLooks()
        #expect(looks.due(at: 100) == .all)
        let glanced = [100.05, 100.11, 100.15].map { looks.glances(at: $0) }
        #expect(glanced == [false, true, false])
        #expect(looks.due(at: 100.2) == nil, "The drag has just glanced")
        let later = looks.glances(at: 100.25)
        #expect(later)
    }

    /// A Dock that is always there is looked at once a second: too seldom for what comes in front of it.
    @Test func glancesByItselfOnlyAtADockThatIsAlwaysThere() {
        #expect(WindowLooks.glancesByItself(dockHides: false))
        #expect(!WindowLooks.glancesByItself(dockHides: true), "Looked at often enough while it is there")
    }
}
