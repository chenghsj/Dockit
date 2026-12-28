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
