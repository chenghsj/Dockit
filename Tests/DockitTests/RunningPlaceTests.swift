import AppKit
import DockPopup
import DockitCore
import SwiftUI
import Testing
@testable import Dockit

/// The place after the last app, in front of the apps that are open without a place of their own.
@MainActor @Suite struct RunningPlaceTests {
    private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome")]

    @Test func followingTakesTheKindTheWidthAndThePlaceOfTheLine() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(Separator(.line, halves: 3, position: 0.2))
        model.setRunning(.overall)
        await model.apply()
        let wide = ["spacer:spacer-tile", "spacer:small-spacer-tile"]
        let (browser, mail) = (["app:com.apple.Safari", "app:com.google.Chrome"], ["app:com.apple.mail"])
        #expect(try fixture.dock == browser + wide + mail + wide)
        #expect(model.applied.drawing.lines.map(\.position) == [0.2, 0.2] && !model.hasChanges)
        // The place is the line's own there as well, and nothing in the Dock itself.
        model.setSpacer(Separator(.line, halves: 3, position: 0.8))
        #expect(!model.changes.changesDock && model.changeCount == 1)
        // A divider is no choice there, and a thin line does for it.
        model.setSpacer(.divider)
        #expect(model.runningNote != nil)
        await model.apply()
        #expect(try fixture.dock == browser + ["spacer:local.docksorter.divider.thin.1"] + mail + ["spacer:small-spacer-tile"])
        model.setSpacer(.none)
        #expect(model.runningNote == nil && model.settings.runningSeparator == .none)
        // Something of its own stays when the others change, and when those are all to follow again.
        model.setRunning(.line)
        model.setSpacer(.large)
        #expect(model.settings.runningSeparator == .line && !model.hasOwnSeparators)
        model.setSeparator(.small, before: "communication")
        model.resetSeparators()
        #expect(model.settings.running == .line)
        let undo = UndoManager()
        model.undoManager = undo
        model.setRunning(.none)
        undo.undo()
        #expect(model.settings.running == .line)
    }

    @Test func theLineIsWhereItWasPutInItsGap() throws {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mail = URL(fileURLWithPath: "/Applications/Mail.app")
        func middle(_ side: DockEdge.Side, at position: Double) throws -> CGFloat {
            let places: [DockMeasure.Place] = [
                .init(kind: .item(mail), start: 300, length: 48), .init(kind: .spacer, start: 348, length: 48),
                .init(kind: .spacer, start: 396, length: 24), .init(kind: .item(nil), start: 420, length: 48),
            ]
            // At a side the Dock goes from the top down, and places along it are from the bottom.
            let turned = side == .bottom ? places : places.map { .init(kind: $0.kind, start: 1000 - $0.start - $0.length, length: $0.length) }
            let geometry = DockGeometry(
                measure: DockMeasure(start: side == .bottom ? 292 : 524, length: 184, thickness: 64, places: turned), side: side, endsWithGap: true, screen: screen
            )
            let line = DockLine(url: nil, category: .other, style: DividerStyle(), position: position)
            let frame = try #require(geometry.places(of: [line]).first).frame
            return side == .bottom ? frame.midX : 1000 - frame.midY
        }
        for side in [DockEdge.Side.bottom, .left, .right] {
            #expect(try abs(middle(side, at: 0.5) - 384) <= 1)
            // Clear of the items on both sides.
            #expect(try (348 + 1...348 + 5).contains(middle(side, at: 0)), "\(side)")
            #expect(try (420 - 5...420 - 1).contains(middle(side, at: 1)), "\(side)")
        }
    }

    /// From where to where there is red in the preview, in points, from the left.
    private func red(_ model: DockModel) throws -> [ClosedRange<Int>] {
        let view = NSHostingView(rootView: DockPreview(model: model, state: WindowState()).frame(width: 700).background(.white))
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 130)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = bitmap.pixelsWide / 700
        let columns = (0..<700).filter { x in
            (0..<bitmap.pixelsHigh).contains { y in
                guard let color = bitmap.colorAt(x: x * scale, y: y)?.usingColorSpace(.sRGB) else { return false }
                return color.redComponent > 0.8 && color.greenComponent < 0.3 && color.blueComponent < 0.3
            }
        }
        return columns.reduce(into: []) { runs, x in
            if let last = runs.last, last.upperBound == x - 1 { runs[runs.count - 1] = last.lowerBound...x } else { runs.append(x...x) }
        }
    }

    @Test func thePreviewHasTheLineAsItWillBe() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        var style = DividerStyle()
        (style.shape, style.thickness, style.opacity, style.tint) = (.dot, 6, 1, .custom("FF0000"))
        model.setDividerStyle(style)
        let alone = try red(model)
        #expect(alone.count == 1, "Only between the categories")
        model.setRunning(.line)
        let both = try red(model)
        #expect(both.count == 2 && both.map(\.count) == [alone[0].count, alone[0].count], "As large a dot in front of the running apps")
        // As wide a gap moves what is after it as far, and the line in it goes to where it is put.
        model.setRunning(.overall)
        model.setSpacer(Separator(.line, halves: 4, position: 0))
        let first = try red(model)
        model.setSpacer(Separator(.line, halves: 4, position: 1))
        let last = try red(model)
        let moved = zip(first, last).map { $1.lowerBound - $0.lowerBound }
        #expect(moved.count == 2 && moved[0] > 40 && abs(moved[0] - moved[1]) <= 1)
        // The Dock's own line is what is there with suggested and recent apps, whatever is chosen.
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanTrue, fixture.preferences.domain as CFString)
        model.reload()
        #expect(try red(model).count == 1 && model.runningNote != nil)
    }

    /// It was missed in the strip under the preview, and the permission that this asks for would not have brought it.
    @Test func theDocksOwnLineIsNotMissedAsOneOfOurs() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        model.setRunning(.line)
        await model.apply()
        #expect(model.applied.drawnThings == [.lines] && model.runningPlace.mark == .line)
        func setRecents(_ shows: Bool) {
            CFPreferencesSetAppValue(DockPreferences.recents as CFString, shows as CFBoolean, fixture.preferences.domain as CFString)
            model.reload()
        }
        setRecents(true)
        #expect(model.applied.drawnThings.isEmpty && model.runningPlace.mark == .docksLine)
        // What the Dock is made of stays the same with these turned off again, and the line is back.
        await model.apply()
        setRecents(false)
        #expect(model.applied.drawnThings == [.lines])
        // A gap alone has no line to draw, and nothing to look at the Dock for.
        model.setRunning(.gap)
        await model.apply()
        #expect(model.applied.drawing.lines.isEmpty && model.applied.drawnThings.isEmpty)
    }

    @Test func theLineAtTheFoldersIsOnlySaidToBeCoveredWhereItIs() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSplitsDock(true)
        model.setRunning(.gap)
        #expect(!model.coversFoldersLine)
        model.setFoldersSeparator(.line)
        #expect(model.coversFoldersLine)
        // Those are between the two places.
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanTrue, fixture.preferences.domain as CFString)
        model.reload()
        #expect(!model.coversFoldersLine)
        model.setRunning(.line)
        #expect(!model.coversFoldersLine)
    }
}
