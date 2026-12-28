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
