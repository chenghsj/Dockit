import CoreGraphics
import DockPopup
import DockitCore
import Foundation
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
        #expect(wide.spaces.last?.width == end.width * 1.5)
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

    @Test func theDockIsCutAtItsGaps() throws {
        func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat = 48) -> DockMeasure.Place {
            DockMeasure.Place(kind: kind, start: start, length: length)
        }
        // Two gaps side by side are one, and the Dock's own line is no gap.
        let measure = DockMeasure(start: 262, length: 440, thickness: 60, places: [
            place(.item(nil), 270), place(.spacer, 318, 24), place(.item(nil), 342), place(.spacer, 390, 24),
            place(.spacer, 414, 24), place(.item(nil), 438), place(.separator, 486, 21.6), place(.item(nil), 507.6),
            place(.spacer, 555.6, 8), place(.item(nil), 563.6),
        ])
        let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: screen)
        #expect(geometry.spaces == [CGRect(x: 318, y: 0, width: 24, height: 65), CGRect(x: 390, y: 0, width: 48, height: 65),
                                    CGRect(x: 555.6, y: 0, width: 8, height: 65)])
        // A block reaches a little beyond its items, which leaves nothing of the narrow gap.
        #expect(geometry.cuts(inset: 5) == [CGRect(x: 323, y: 0, width: 14, height: 65), CGRect(x: 395, y: 0, width: 38, height: 65)])
        #expect(geometry.strip(of: screen, margin: 6) == CGRect(x: 0, y: 0, width: 1920, height: 71))
        // The same part of the screen as the Dock's settings give, for icons of 40 points.
        #expect(DockCover.strip(of: screen, at: DockEdge(thickness: 65)) == CGRect(x: 0, y: 0, width: 1920, height: 71))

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
        #expect(!isCovered(497, 35) && !isCovered(560, 35) && !isCovered(280, 68))
        #expect(isCovered(414, 35))
        // Nor at the ends of the Dock, which keep the corners the Dock gives them.
        #expect(!isCovered(263, 6) && !isCovered(258, 35) && !isCovered(701, 64))
        // No further beyond the bar than its margin: above that is the name that the Dock shows for an item.
        #expect(isCovered(330, 68) && !isCovered(330, 100) && !isCovered(321, 100))
        // Blocks with square corners leave nothing free but the gaps themselves.
        let square = geometry.cover(inset: 5, radius: 0, margin: 6)
        #expect(square.contains(CGPoint(x: 330, y: 35)) && square.contains(CGPoint(x: 324, y: 70)))
        #expect(!square.contains(CGPoint(x: 321, y: 64)) && !square.contains(CGPoint(x: 339, y: 6)))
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
        #expect(!isCovered(264, 35) && !isCovered(292, 6) && !isCovered(292, 35) && !isCovered(700, 35))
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
        #expect(geometry.spaces.count == 1)
        // Between B and C, and half as wide as an app.
        #expect(space.minX == geometry.items[1].frame.maxX && space.maxX == geometry.items[2].frame.minX)
        #expect(abs(space.width - geometry.items[0].frame.width / 2) < 0.01)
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
        let right = DockGeometry(measure: measure, side: .right, endsWithGap: false, screen: screen)
        #expect(right.bar == CGRect(x: 1869, y: 40, width: 46, height: 1000))
        #expect(right.items[1].frame == CGRect(x: 1869, y: 846, width: 51, height: 34))
    }
}
