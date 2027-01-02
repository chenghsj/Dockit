import CoreGraphics
import DockPopup
import DockitCore
import Foundation
import Testing
@testable import Dockit

/// What covers a Dock in blocks, for one look at it after another.
@Suite struct BlockCoverTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func place(_ kind: DockMeasure.Place.Kind, _ start: CGFloat, _ length: CGFloat) -> DockMeasure.Place {
        DockMeasure.Place(kind: kind, start: start, length: length)
    }

    private func dock(
        _ places: [DockMeasure.Place], from start: CGFloat, length: CGFloat, thickness: CGFloat, side: DockEdge.Side = .bottom,
        endsWithGap: Bool = false, folderShare: CGFloat? = nil
    ) -> DockGeometry {
        DockGeometry(measure: DockMeasure(start: start, length: length, thickness: thickness, places: places), side: side,
                     endsWithGap: endsWithGap, screen: screen) { _ in folderShare }
    }

    /// Blocks that reach `inset` beyond their items on `dock`. With corners of a fifth of the Dock's thickness,
    /// which is less round than its own, its ends stay as they are.
    private func blocks(
        on dock: DockGeometry, inset: Double = 5, corner: Double = 0.2, running: Separator = .none, folders: Separator = .small
    ) -> BlockLook {
        var settings = SorterSettings()
        settings.splitsDock = true
        settings.blockCorner = corner
        settings.blockPadding = inset / ((dock.thickness - 16) / 2)
        settings.blockRunning = running == .line ? .line : running == .none ? .none : .gap
        settings.blockSeparators = [DockLook.beforeFolders: folders]
        return BlockLook(settings.look, isAllowed: true)
    }

    private func scene(_ dock: DockGeometry?, isMagnified: Bool = false, _ change: (inout DockScene) -> Void = { _ in }) -> DockScene {
        var scene = DockScene(
            time: 0, edge: DockEdge(side: dock?.side ?? .bottom, thickness: 80),
            slide: DockPresence.Look(shown: dock, leaving: nil, away: 0, isToFollow: false, isKept: true), hides: true,
            isMagnified: isMagnified, isGrowing: false, showsRecents: false, arrangement: ["spacer:small-spacer-tile"], isAbout: true
        )
        change(&scene)
        return scene
    }

    private func drawn(_ blocks: BlockLook, _ scene: DockScene, before urls: [URL] = []) -> BlockLook.Drawn {
        blocks.drawn(urls.map { DockLine(url: $0, category: .other, style: DividerStyle()) }, showsRecents: scene.showsRecents,
                     arrangement: scene.arrangement)
    }

    /// The look at a Dock that has been at rest for long, with thin lines in front of the apps at `urls`.
    private func look(
        _ dock: DockGeometry, _ blocks: BlockLook, isMagnified: Bool = false, canMend: Bool = true, showsRecents: Bool = false,
        linesBefore urls: [URL] = []
    ) throws -> BlockCover.Look {
        let scene = scene(dock, isMagnified: isMagnified) { $0.showsRecents = showsRecents }
        var cover = BlockCover(canMend: canMend)
        let look = cover.look(at: { 100 }, scene, blocks, drawn(blocks, scene, before: urls), followed: { 0 })
        return try #require(look)
    }

    /// One more look with the same `cover`.
    private func look(
        with cover: inout BlockCover, at time: TimeInterval, _ scene: DockScene, _ blocks: BlockLook, followed: CGFloat?
    ) throws -> BlockCover.Look {
        let look = cover.look(at: { time }, scene, blocks, drawn(blocks, scene), followed: { followed })
        return try #require(look)
    }

    /// From where to where `dock` is cut, along it: what is covered half way across the bar, but for its two ends.
    private func cuts(_ look: BlockCover.Look, _ dock: DockGeometry) -> [[CGFloat]] {
        let bar = dock.axes.atDock(dock.bar)
        let band = dock.axes.onScreen(DockRect(from: bar.start + 2, to: bar.end - 2, near: bar.near + bar.depth / 2, far: bar.near + bar.depth / 2 + 1))
        func rounded(_ value: CGFloat) -> CGFloat { (value * 1000).rounded() / 1000 }
        return look.path.intersection(CGPath(rect: band, transform: nil)).componentsSeparated().map { part in
            let part = dock.axes.atDock(part.boundingBoxOfPath)
            return [rounded(part.start), rounded(part.end)]
        }
        .sorted { $0[0] < $1[0] }
    }

    // MARK: Before the Dock comes

    @Test func theCoverOfADockThatIsYetToComeWaitsOutOfSight() throws {
        let dock = dock([place(.item(nil), 600, 55), place(.spacer, 655, 27.5), place(.item(nil), 682.5, 55)], from: 592, length: 153.5, thickness: 66)
        let blocks = blocks(on: dock)
        for isMagnified in [false, true] {
            let away = scene(dock, isMagnified: isMagnified) { ($0.slide.shown, $0.slide.awaited) = (nil, dock) }
            var cover = BlockCover(canMend: true)
            let waiting = try look(with: &cover, at: 100, away, blocks, followed: nil)
            #expect(waiting.path.boundingBoxOfPath.maxY - waiting.distance <= 0 && waiting.next == nil)
            #expect((waiting.mends.inner + waiting.mends.outer).allSatisfy { $0.maxY - waiting.distance <= 0 })
            // The same cover as the one it comes in with.
            let coming = try look(with: &cover, at: 100.02, scene(dock, isMagnified: isMagnified) { $0.slide.away = 0.5 }, blocks, followed: 30)
            #expect(coming.path == waiting.path && coming.mends == waiting.mends)
        }
    }

    // MARK: Where the Dock is cut

    @Test func aDockWithRecentAppsAndLinesOfBothKindsIsCutAtTheRestOnly() throws {
        func rounded(_ cut: [CGFloat]) -> [CGFloat] { cut.map { ($0 * 1000).rounded() / 1000 } }
        let mail = URL(fileURLWithPath: "/Applications/Mail.app")
        // An app, a gap, another, a gap with a thin line, Mail, the Dock's line at the recent apps and one of those,
        // and the line in front of the folders, a folder and the Trash.
        let dock = dock([
            place(.item(nil), 600, 55), place(.spacer, 655, 27.5), place(.item(nil), 682.5, 55), place(.spacer, 737.5, 27.5),
            place(.item(mail), 765, 55), place(.separator, 820, 24.75), place(.item(nil), 844.75, 55), place(.separator, 899.75, 24.75),
            place(.item(nil), 924.5, 55), place(.item(nil), 979.5, 55),
        ], from: 592, length: 450.5, thickness: 66)
        // Cutting at the recent apps does not bring back the gap with the thin line, nor the place of the line in
        // front of the folders, which are left whole.
        let kept = blocks(on: dock, running: .small, folders: .line)
        #expect(cuts(try look(dock, kept, showsRecents: true, linesBefore: [mail]), dock).map(rounded) == [[660.677, 678.346], [824.154, 841.273]])
        // With nothing left whole it is cut at all four, and about as wide at the Dock's own lines as at the gaps.
        let all = blocks(on: dock, running: .small)
        #expect(cuts(try look(dock, all, showsRecents: true), dock).map(rounded) == [[659.7, 677.124], [742.876, 760.545], [824.455, 841.65], [902.85, 920.18]])
    }

    @Test func aDockThatIsNotInBlocksHasNoCover() {
        // Two apps with a gap between them, which is a cut for a Dock in blocks.
        let dock = dock([place(.item(nil), 600, 55), place(.spacer, 655, 27.5), place(.item(nil), 682.5, 55)], from: 592, length: 153.5, thickness: 66)
        let scene = scene(dock)
        var cover = BlockCover(canMend: true)
        let whole = BlockLook(SorterSettings().look, isAllowed: true)
        #expect(cover.look(at: { 100 }, scene, whole, drawn(whole, scene), followed: { 0 }) == nil)
        // Nor one that would be, without the permission to record the screen.
        var settings = SorterSettings()
        settings.splitsDock = true
        let heldBack = BlockLook(settings.look, isAllowed: false)
        #expect(cover.look(at: { 100 }, scene, heldBack, drawn(heldBack, scene), followed: { 0 }) == nil)
    }

    @Test func theTwoPlacesAfterTheLastAppAreCutAsChosen() throws {
        // Two apps, a gap, an app that is open without a place, the Dock's line, a folder and the Trash.
        let apps = [place(.item(nil), 600, 55), place(.item(nil), 655, 55), place(.spacer, 710, 27.5)]
        let end = [place(.item(nil), 737.5, 55), place(.separator, 792.5, 24.75), place(.item(nil), 817.25, 55), place(.item(nil), 872.25, 55)]
        func cuts(_ places: [DockMeasure.Place], endsWithGap: Bool, side: DockEdge.Side = .bottom, _ running: Separator, _ folders: Separator) throws -> [[CGFloat]] {
            let dock = dock(places, from: 592, length: 368, thickness: 66, side: side, endsWithGap: endsWithGap)
            return self.cuts(try look(dock, blocks(on: dock, running: running, folders: folders)), dock)
        }
        #expect(try cuts(apps + end, endsWithGap: true, .small, .small) == [[715, 732.5], [797.5, 812.25]])
        // With a thin line in the gap, that app is in the block of those before it.
        #expect(try cuts(apps + end, endsWithGap: true, .line, .small) == [[797.5, 812.25]])
        // With the Dock's own line left as it is, the folders and the Trash are in the block of what is before them.
        #expect(try cuts(apps + end, endsWithGap: true, .small, .line) == [[715, 732.5]])
        #expect(try cuts(apps + end, endsWithGap: true, .line, .line).isEmpty)
        #expect(try cuts(apps + end, endsWithGap: true, side: .left, .line, .small) == [[797.5, 812.25]])
        // With no such app open the two places are next to each other and one: cut when either is, with the
        // line under the cut, and only left whole when neither is.
        let rest = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.item(nil), 817.25, 55)]
        for (running, folders) in [(Separator.small, Separator.small), (.small, .line), (.line, .small)] {
            #expect(try cuts(apps + rest, endsWithGap: false, running, folders) == [[715, 757.25]])
        }
        #expect(try cuts(apps + rest, endsWithGap: false, .line, .line).isEmpty)
        // Without a gap there, only what is chosen for the Dock's line counts.
        let plain = Array(apps.prefix(2)) + [place(.separator, 710, 24.75), place(.item(nil), 734.75, 55), place(.item(nil), 789.75, 55)]
        #expect(try cuts(plain, endsWithGap: false, .small, .small) == [[715, 729.75]])
        #expect(try cuts(plain, endsWithGap: false, .small, .line).isEmpty)
    }

    /// The gap in front of the apps without a place is taken out of the Dock while none is open. What is chosen looks
    /// the same then as with the gap: see `theTwoPlacesAfterTheLastAppAreCutAsChosen`.
    @Test func theLastCategoryIsABlockOfItsOwnWithoutTheGapToo() throws {
        let apps = [place(.item(nil), 600, 55), place(.spacer, 655, 27.5), place(.item(nil), 682.5, 55)]
        let folders = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.item(nil), 817.25, 55)]
        func cuts(_ places: [DockMeasure.Place], _ running: Separator, _ folders: Separator, showsRecents: Bool = false) throws -> Int {
            let dock = dock(places, from: 592, length: 368, thickness: 66)
            let blocks = blocks(on: dock, running: running, folders: folders)
            let scene = scene(dock) { ($0.arrangement, $0.showsRecents) = (["app:a", "spacer:small-spacer-tile", "app:b"], showsRecents) }
            var cover = BlockCover(canMend: true)
            return self.cuts(try look(with: &cover, at: 100, scene, blocks, followed: 0), dock).count
        }
        // Between the two categories, and in front of the folders.
        #expect(try cuts(apps + folders, .small, .small) == 2 && cuts(apps + folders, .small, .line) == 2)
        #expect(try cuts(apps + folders, .line, .small) == 2)
        // Neither is a gap, or none was chosen in front of those apps.
        #expect(try cuts(apps + folders, .line, .line) == 1 && cuts(apps + folders, .none, .line) == 1)
        // With recent apps in between, the Dock is cut in front of those, and the line after them is left as chosen.
        let recent = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.separator, 817.25, 24.75), place(.item(nil), 842, 55)]
        #expect(try cuts(apps + recent, .small, .line, showsRecents: true) == 2 && cuts(apps + recent, .small, .small, showsRecents: true) == 3)
        // Without any for now there is only the one line.
        #expect(try cuts(apps + folders, .small, .line, showsRecents: true) == 2)
    }

    @Test func theDocksOwnLineInFrontOfRecentAppsIsCutToo() throws {
        // Two apps, the Dock's line, a recent app, the line in front of the folders, one of those and the Trash.
        // The gap in front of the apps without a place is as narrow as can be: the line's place is all of it.
        let rest = [place(.separator, 737.5, 24.75), place(.item(nil), 762.25, 55), place(.separator, 817.25, 24.75),
                    place(.item(nil), 842, 55), place(.item(nil), 897, 55)]
        let tight = dock([place(.item(nil), 627.5, 55), place(.item(nil), 682.5, 55)] + rest, from: 592, length: 368, thickness: 66)
        let apart = blocks(on: tight, running: .small)
        // Without the running apps set apart, the first line is between the apps and the recent one, in a block.
        #expect(cuts(try look(tight, blocks(on: tight), showsRecents: true), tight) == [[822.25, 837]])
        #expect(cuts(try look(tight, apart, showsRecents: true), tight) == [[742.5, 757.25], [822.25, 837]])
        // However much room the blocks take, the line stays under the cut.
        let narrow = cuts(try look(tight, blocks(on: tight, inset: 24, running: .small), showsRecents: true), tight)
        #expect(narrow.count == 2 && narrow[0][0] <= 749.875 - 3 && narrow[0][1] >= 749.875 + 3)
        // With a wider gap, the line is next to it, and cut with it whatever is asked.
        let wide = dock([place(.item(nil), 600, 55), place(.item(nil), 655, 55), place(.spacer, 710, 27.5)] + rest, from: 592, length: 368, thickness: 66)
        for showsRecents in [true, false] {
            #expect(cuts(try look(wide, apart, showsRecents: showsRecents), wide) == [[715, 757.25], [822.25, 837]])
        }
    }

    @Test func aGapWithAThinLineInItIsNotCut() throws {
        let urls = ["A", "B", "C"].map { URL(fileURLWithPath: "/Applications/\($0).app") }
        let bottom = dock([
            place(.item(urls[0]), 270, 48), place(.spacer, 318, 24), place(.item(urls[1]), 342, 48), place(.spacer, 390, 24),
            place(.item(urls[2]), 414, 48),
        ], from: 262, length: 208, thickness: 60)
        #expect(cuts(try look(bottom, blocks(on: bottom)), bottom) == [[323, 337], [395, 409]])
        // The line in front of the last item is within a block, which goes on over its gap.
        #expect(cuts(try look(bottom, blocks(on: bottom), linesBefore: [urls[2]]), bottom) == [[323, 337]])
        // A Dock at the left goes from the top down: the gap in front of an item is above it.
        let left = dock([
            place(.item(urls[0]), 414, 48), place(.spacer, 390, 24), place(.item(urls[1]), 342, 48), place(.spacer, 318, 24),
            place(.item(urls[2]), 270, 48),
        ], from: 262, length: 208, thickness: 60, side: .left)
        #expect(cuts(try look(left, blocks(on: left), linesBefore: [urls[2]]), left) == [[395, 409]])
    }

    // MARK: What is covered

    /// An app, a gap, an app, and a bar that goes on: from 5 to 65 above the screen's edge.
    private var twoBlocks: DockGeometry {
        dock([place(.item(nil), 270, 48), place(.spacer, 318, 24), place(.item(nil), 342, 48)], from: 262, length: 440, thickness: 60)
    }

    @Test func aCutIsCoveredWithTheCornersBesideIt() throws {
        let dock = dock([
            place(.item(nil), 270, 48), place(.spacer, 318, 24), place(.item(nil), 342, 48), place(.spacer, 390, 24),
            place(.spacer, 414, 24), place(.item(nil), 438, 48), place(.separator, 486, 21.6), place(.item(nil), 507.6, 48),
            place(.spacer, 555.6, 8), place(.item(nil), 563.6, 48), place(.item(nil), 611.6, 48),
        ], from: 262, length: 440, thickness: 60)
        let cover = try look(dock, blocks(on: dock)).path
        func isCovered(_ x: CGFloat, _ y: CGFloat) -> Bool { cover.contains(CGPoint(x: x, y: y)) }
        // The gap, from the screen's edge to beyond the bar, and no further than the margin: above that is the
        // name that the Dock shows for an item.
        #expect(isCovered(330, 1) && isCovered(330, 35) && isCovered(330, 70) && !isCovered(330, 72))
        // The blocks on both sides, but not what their round corners leave free.
        #expect(!isCovered(318, 35) && !isCovered(342, 35) && !isCovered(300, 62))
        #expect(isCovered(321, 63) && isCovered(339, 7) && isCovered(321, 68) && !isCovered(321, 100))
        // Nothing where there is no gap, nor beyond the ends of the Dock, which keep the corners the Dock gives them.
        #expect(!isCovered(470, 35) && !isCovered(550, 35) && !isCovered(280, 68) && !isCovered(258, 35))
        // The Dock's own line, a wide gap and one that is hardest to find room in.
        #expect(isCovered(497, 35) && !isCovered(489, 35) && !isCovered(504, 35) && isCovered(414, 35) && isCovered(559.6, 35))
        // Beside a block whose items grow under the pointer, only the line at the bar's edge: such items
        // reach beyond the bar. The gap itself is covered as far as ever.
        let narrow = try look(dock, blocks(on: dock), isMagnified: true, canMend: false).path
        #expect(!narrow.contains(CGPoint(x: 321, y: 68)))
        #expect(narrow.contains(CGPoint(x: 321, y: 64.5)) && narrow.contains(CGPoint(x: 330, y: 70)))
        // Blocks with square corners leave nothing free but the gaps themselves.
        let square = try look(dock, blocks(on: dock, corner: 0)).path
        #expect(square.contains(CGPoint(x: 330, y: 35)) && square.contains(CGPoint(x: 324, y: 70)))
        #expect(!square.contains(CGPoint(x: 321, y: 63)) && !square.contains(CGPoint(x: 339, y: 7)))
        // The same across a Dock at a side.
        let items = [place(.item(nil), 900, 34), place(.spacer, 880, 20), place(.item(nil), 846, 34)]
        let left = self.dock(items, from: 40, length: 1000, thickness: 46, side: .left)
        let across = try look(left, blocks(on: left)).path
        #expect(across.contains(CGPoint(x: 28, y: 890)) && across.contains(CGPoint(x: 55, y: 890)))
        #expect(!across.contains(CGPoint(x: 28, y: 870)) && !across.contains(CGPoint(x: 58, y: 890)))
        let right = self.dock(items, from: 40, length: 1000, thickness: 46, side: .right)
        #expect(try look(right, blocks(on: right)).path.contains(CGPoint(x: 1865, y: 890)))
    }

    @Test func theLineAtTheEdgeOfTheBarIsCoveredAllAlongABlock() throws {
        let dock = twoBlocks
        let cover = try look(dock, blocks(on: dock, corner: 0.3)).path
        func isCovered(_ x: CGFloat, _ y: CGFloat) -> Bool { cover.contains(CGPoint(x: x, y: y)) }
        // Both long sides of both blocks, a little beyond the bar and a point into it, and no more.
        for x in [300.0, 500, 670] as [CGFloat] {
            #expect(isCovered(x, 4) && isCovered(x, 5.5) && isCovered(x, 64.5) && isCovered(x, 66))
            #expect(!isCovered(x, 6.5) && !isCovered(x, 35) && !isCovered(x, 63.5))
            // The shadow beyond the bar stays.
            #expect(!isCovered(x, 2) && !isCovered(x, 68))
        }
        // The bar goes on 8 points beyond its first item, and a block 5 beyond its items at a gap. The two ends
        // of the Dock are made that much nearer, for blocks with as much room at both their ends.
        #expect(dock.endRoom == 8)
        #expect(isCovered(264.5, 35) && !isCovered(265.5, 35) && isCovered(699.5, 35) && !isCovered(698.5, 35))
        // No nearer than the line is, for blocks that take more at a gap than the bar has at its ends.
        let wide = try look(dock, blocks(on: dock, inset: 9, corner: 0.3)).path
        #expect(wide.contains(CGPoint(x: 262.5, y: 35)) && !wide.contains(CGPoint(x: 263.5, y: 35)))
        // A Dock in one piece has the same room at both ends as it is, and keeps it.
        let one = self.dock([place(.item(nil), 270, 48)], from: 262, length: 64, thickness: 60)
        let piece = try look(one, blocks(on: one, corner: 0.3)).path
        #expect(piece.contains(CGPoint(x: 262.5, y: 35)) && !piece.contains(CGPoint(x: 263.5, y: 35)))
        // Also without rounder ends, where only the bar itself is covered.
        let kept = try look(dock, blocks(on: dock)).path
        #expect(kept.contains(CGPoint(x: 262.5, y: 35)) && !kept.contains(CGPoint(x: 263.5, y: 35)) && !kept.contains(CGPoint(x: 258, y: 35)))
        // At a side the long sides are the left and right ones.
        let right = self.dock([], from: 40, length: 1000, thickness: 46, side: .right)
        let across = try look(right, blocks(on: right, corner: 0.3)).path
        #expect(across.contains(CGPoint(x: 1869.5, y: 500)) && across.contains(CGPoint(x: 1914.5, y: 500)))
        #expect(!across.contains(CGPoint(x: 1871, y: 500)) && !across.contains(CGPoint(x: 1892, y: 500)))
    }

    @Test func theEndsOfTheDockCanBeRounder() throws {
        let dock = twoBlocks
        let cover = try look(dock, blocks(on: dock, corner: 0.5)).path
        func isCovered(_ x: CGFloat, _ y: CGFloat) -> Bool { cover.contains(CGPoint(x: x, y: y)) }
        // The Dock's own corners at both ends, and its shadow beyond them.
        #expect(isCovered(263, 6) && isCovered(263, 64) && isCovered(701, 6) && isCovered(701, 64))
        #expect(isCovered(258, 35) && isCovered(706, 35) && !isCovered(255, 35) && !isCovered(709, 35))
        // The blocks themselves, which are half circles at their ends when they are this round.
        // They begin as far from the first item and end as far from the last as they are from those at the gap.
        #expect(isCovered(264, 35) && !isCovered(266, 35) && !isCovered(295, 7) && !isCovered(295, 35))
        #expect(isCovered(700, 35) && !isCovered(698, 35))
        // The shadow along the bar stays where the corners do not reach.
        #expect(!isCovered(500, 68) && isCovered(680, 68))
        // A Dock without gaps has ends all the same. Less round than its own, they are left to the Dock.
        let whole = self.dock([], from: 262, length: 440, thickness: 60)
        let round = try look(whole, blocks(on: whole, corner: 0.5)).path
        #expect(round.contains(CGPoint(x: 264, y: 7)) && !round.contains(CGPoint(x: 480, y: 35)))
        #expect(round.contains(CGPoint(x: 258, y: 35)))
        #expect(!(try look(whole, blocks(on: whole)).path.contains(CGPoint(x: 258, y: 35))))
        // At a side, the ends are at the top and bottom.
        let left = self.dock([], from: 40, length: 1000, thickness: 46, side: .left)
        let across = try look(left, blocks(on: left, corner: 0.5)).path
        #expect(across.contains(CGPoint(x: 6, y: 41)) && across.contains(CGPoint(x: 50, y: 1039)) && across.contains(CGPoint(x: 28, y: 36)))
        #expect(!across.contains(CGPoint(x: 28, y: 42)) && !across.contains(CGPoint(x: 28, y: 500)) && !across.contains(CGPoint(x: 28, y: 33)))
    }

    @Test func aBlockAtTheEndHasAsMuchRoomBesideTheTrashAsAtItsCut() throws {
        let downloads = URL(fileURLWithPath: "/Users/someone/Downloads")
        // An app, the Dock's line, a folder and the Trash, in a bar that goes on 8 points beyond its items.
        // The folder's picture takes 2.9325 points more of its place at each side than an app's, and the Trash's 1.4025 less.
        let dock = dock([place(.item(nil), 600, 55), place(.separator, 655, 25), place(.item(downloads), 680, 55), place(.item(nil), 735, 55)],
                        from: 592, length: 206, thickness: 71, folderShare: 0.92)
        // The bar would end 8 points beyond the Trash's place, and the block 5 less those 1.4025 beyond it. But it gives
        // way by 2.4144 at the Dock's line, where there is less room than at a small gap, and so by as much here.
        let cover = try look(dock, blocks(on: dock, corner: 0.3)).path
        #expect(!cover.contains(CGPoint(x: 790.9, y: 40)) && cover.contains(CGPoint(x: 791.5, y: 40)))
        #expect(cover.contains(CGPoint(x: 674, y: 40)) && !cover.contains(CGPoint(x: 675, y: 40)))
        // Blocks that would take more than the Dock's line leaves in front of the folder take as little more
        // beyond the Trash: the block has as much room at both its ends, whatever is asked.
        let roomy = try look(dock, blocks(on: dock, inset: 12, corner: 0.3)).path
        #expect(!roomy.contains(CGPoint(x: 794.1, y: 40)) && roomy.contains(CGPoint(x: 794.7, y: 40)))
        // Without ends of the cover's making the bar ends where it does.
        #expect(!(try look(dock, blocks(on: dock)).path.contains(CGPoint(x: 795, y: 40))))
    }

    @Test(arguments: [DockEdge.Side.bottom, .left, .right]) func theEndOfTheDockIsSeenFurtherFromTheApps(side: DockEdge.Side) throws {
        let (mail, downloads) = (URL(fileURLWithPath: "/Applications/Mail.app"), URL(fileURLWithPath: "/Users/someone/Downloads"))
        // An app, the Dock's line, a folder and the Trash: from the left, or from the top down. It is 5.4325 points short
        // of a gap in front of the folder.
        let starts: [CGFloat] = side == .bottom ? [600, 655, 680, 735] : [735, 710, 655, 600]
        let kinds: [(DockMeasure.Place.Kind, CGFloat)] = [(.item(mail), 55), (.separator, 25), (.item(downloads), 55), (.item(nil), 55)]
        let places = zip(kinds, starts).map { place($0.0, $1, $0.1) }
        let dock = DockGeometry(measure: DockMeasure(start: 592, length: 206, thickness: 71, places: places), side: side, endsWithGap: false,
                                screen: screen) { $0 == downloads ? 0.92 : nil }
        func look(corner: Double = 0.3, folders: Separator? = nil, isMagnified: Bool = false, canMend: Bool = true,
                  in room: (screen: CGRect, scale: CGFloat)?) throws -> BlockCover.Look {
            let blocks = folders.map { blocks(on: dock, corner: corner, folders: $0) } ?? blocks(on: dock, corner: corner)
            let scene = scene(dock, isMagnified: isMagnified)
            var cover = BlockCover(canMend: canMend)
            let look = cover.look(at: { 100 }, scene, blocks, drawn(blocks, scene), in: room, followed: { 0 })
            return try #require(look)
        }
        let wide = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        for (scale, by) in [(1, 5), (2, 5.5)] as [(CGFloat, CGFloat)] {
            let look = try look(in: (wide, scale))
            let moved = try #require(look.moved)
            let (place, bar) = (dock.axes.atDock(moved.frame), dock.axes.atDock(dock.bar))
            #expect(moved.by == by && moved.before >= by)
            #expect(abs(place.near - bar.near) < 1 && abs(place.far - bar.far) < 1 && place.near >= bar.near && place.far <= bar.far, "\(place), \(bar)")
            // On whole points, from under the cut to beyond where the bar is then seen to end.
            #expect([place.start, place.end].allSatisfy { $0 == $0.rounded() })
            let from = side == .bottom ? place.start + moved.before : place.end - moved.before
            let line = dock.axes.atDock(try #require(dock.ownLines.first))
            let cut = try #require(cuts(look, dock.opened(by: by)).first { $0[0] < line.start && line.end < $0[1] })
            // The Dock's line is not moved out of the cut, which no picture of an item is in either.
            #expect(side == .bottom ? from - by >= line.end && from < 680 + by : from + by <= line.start && from > 710 - by, "\(line), \(from)")
            #expect(side == .bottom ? place.end >= bar.end + by + 1 : place.start <= bar.start - by - 1)
            // The cut is as wide as one at a small gap, and both blocks have their room. So has the Trash.
            #expect(abs(cut[1] - cut[0] - 17.5) < 0.15)
        }
        // Also with so much room for the blocks that the cut is no wider than the line.
        for inset in [12, 24] as [Double] {
            let (blocks, scene) = (blocks(on: dock, inset: inset, corner: 0.3), scene(dock))
            var cover = BlockCover(canMend: true)
            let seen = cover.look(at: { 100 }, scene, blocks, drawn(blocks, scene), in: (wide, 1), followed: { 0 })
            let look = try #require(seen)
            let moved = try #require(look.moved)
            let line = dock.axes.atDock(try #require(dock.ownLines.first))
            let place = dock.axes.atDock(moved.frame)
            #expect(side == .bottom ? place.start + moved.before - moved.by >= line.end : place.end - moved.before + moved.by <= line.start)
            #expect(moved.by == 5 && look.path.contains(CGPoint(x: dock.ownLines[0].midX, y: dock.ownLines[0].midY)))
        }
        // Not where it cannot be, or need not.
        #expect(try look(in: nil).moved == nil && look(canMend: false, in: (wide, 1)).moved == nil)
        #expect(try look(isMagnified: true, in: (wide, 1)).moved == nil && look(corner: 0.1, in: (wide, 1)).moved == nil)
        #expect(try look(folders: .line, in: (wide, 1)).moved == nil)
        let narrow = side == .bottom ? CGRect(x: 0, y: 0, width: 805, height: 1080) : CGRect(x: 0, y: 590, width: 1920, height: 400)
        #expect(try look(in: (narrow, 1)).moved == nil)
    }

    @Test func aBlockAtTheEndHasAsMuchRoomBesideAFolderAsAtItsCut() throws {
        let downloads = URL(fileURLWithPath: "/Users/someone/Downloads")
        /// From where to where the block of the folder is, which is the last thing in the bar, after a gap. Its
        /// picture takes 2.9325 points more of its place at each side than an app's.
        func block(inset: Double, gap: CGFloat, side: DockEdge.Side = .bottom) throws -> [CGFloat] {
            let lengths = [55, gap, 55]
            let starts = side == .bottom ? [600, 655, 655 + gap] : [655 + gap, 655, 600]
            let kinds: [DockMeasure.Place.Kind] = [.item(nil), .spacer, .item(downloads)]
            let dock = dock(zip(kinds, zip(starts, lengths)).map { place($0, $1.0, $1.1) }, from: 592, length: 126 + gap,
                            thickness: 71, side: side, folderShare: 0.92)
            let bar = dock.axes.atDock(dock.bar)
            let middle = dock.axes.onScreen(DockRect(from: bar.start, to: bar.end, near: 40, far: 41))
            // What is left open of the bar half way across it, which is the two blocks.
            let open = CGPath(rect: middle, transform: nil).subtracting(try look(dock, blocks(on: dock, inset: inset, corner: 0.3)).path)
            let blocks = open.componentsSeparated().map { dock.axes.atDock($0.boundingBoxOfPath) }.sorted { $0.start < $1.start }
            #expect(blocks.count == 2)
            let last = side == .bottom ? blocks[1] : blocks[0]
            return [last.start, last.end].map { ($0 * 1000).rounded() / 1000 }
        }
        // The folder is from 680 to 735, and the block 2 and those 2.9325 points beyond it at both ends.
        #expect(zip(try block(inset: 2, gap: 25), [675.0675, 739.9325]).allSatisfy { abs($0 - $1) < 0.002 })
        // In a gap of 8 the two sides give way alike, for 4 to stay open: 2.45 are left for the folder's, of the
        // 7.9325 it would take. It takes no more at the end of the Dock.
        #expect(try block(inset: 5, gap: 8) == [660.546, 720.454])
        // A Dock at a side has the folder at the lower end.
        #expect(try block(inset: 2, gap: 25, side: .right) == [595.068, 659.933])
        #expect(try block(inset: 5, gap: 8, side: .left) == [597.546, 657.454])
    }

    // MARK: Items that grow

    /// As the Dock gave it at the right of the screen, with the pointer at the fourth item: a gap after the second,
    /// and the items from the third on grown, the last one right before the next gap.
    private func growing(thickness: CGFloat = 48) -> DockGeometry {
        dock([
            place(.item(nil), 100, 35.5), place(.item(nil), 135.5, 35.5), place(.spacer, 171, 17.7), place(.item(nil), 188.7, 52.8),
            place(.item(nil), 241.5, 67.5), place(.item(nil), 309, 73.6), place(.spacer, 382.6, 17.7), place(.item(nil), 400.3, 35.5),
        ], from: 96, length: 344, thickness: thickness, side: .right)
    }

    private func growingBlocks(on dock: DockGeometry) -> BlockLook { blocks(on: dock, inset: 2, corner: 0.25) }

    @Test func nothingIsCoveredOnAnItemThatGrowsUnderThePointer() throws {
        let dock = growing()
        var plain = dock
        plain.grown = []
        func cover(_ dock: DockGeometry) throws -> CGPath {
            try look(dock, growingBlocks(on: dock), isMagnified: true, canMend: false).path
        }
        let (path, before) = (try cover(dock), try cover(plain))
        // The round corner of the block that ends at the gap lies beside the last one, and would be across its edge.
        let corner = CGPoint(x: 1866.5, y: 374)
        #expect(dock.grown[2].contains(corner) && before.contains(corner) && !path.contains(corner))
        // The gap itself is covered as ever, and so is the line at the edge by the screen, and beside items at rest.
        #expect(path.contains(CGPoint(x: 1890, y: 391)) && path.contains(CGPoint(x: 1863, y: 391)))
        #expect(path.contains(CGPoint(x: 1867, y: 118)) && path.contains(CGPoint(x: 1914.5, y: 345.8)))
        // It is left open all along the items that have grown as far as that edge, between them too: a cover
        // cut to each would lie on them whenever it is a frame behind, and flicker as they move.
        #expect(!path.contains(CGPoint(x: 1867, y: 345.8)))
        let between = CGPoint(x: 1866, y: (dock.grown[1].maxY + dock.grown[2].minY) / 2)
        #expect(!dock.grown.contains { $0.contains(between) } && !path.contains(between) && before.contains(between))
        // An item that has grown but is still well inside the bar opens nothing.
        var inside = dock
        inside.grown = [CGRect(x: 1871, y: 200, width: 32, height: 32)]
        #expect(try cover(inside).contains(CGPoint(x: 1866, y: 216)))
        // One that has nearly reached the edge does, before it is across.
        inside.grown = [CGRect(x: 1869, y: 200, width: 34, height: 34)]
        #expect(!(try cover(inside).contains(CGPoint(x: 1866, y: 216))))
    }

    @Test func whereALineIsMendedNothingIsCoveredAlongIt() throws {
        let dock = growing()
        let look = try look(dock, growingBlocks(on: dock), isMagnified: true)
        // Beside items at rest and grown ones alike: nothing that could be a frame behind.
        for y in [118, 280, 345.8] as [CGFloat] {
            #expect(!look.path.contains(CGPoint(x: 1866.5, y: y)) && !look.path.contains(CGPoint(x: 1867.5, y: y)))
        }
        // The edge by the screen is covered as ever.
        #expect(look.path.contains(CGPoint(x: 1914.5, y: 280)))
        // The strips lie from beyond the line into the bar, wide enough for a line that is two points further in.
        // Not along the items that have grown, which are nearer the edge and would be seen twice there: from the
        // first of them to the last, and six points more at both ends. Nor is there one further out along those.
        let first = dock.grown[0].minY - 6, last = dock.grown[2].maxY + 6
        #expect(first > 96 && last < 440)
        #expect(look.mends.inner == [
            CGRect(x: 1866, y: 96, width: 6, height: first - 96), CGRect(x: 1866, y: first, width: 2, height: last - first),
            CGRect(x: 1866, y: last, width: 6, height: 440 - last),
        ])
        #expect(look.mends.outer == [
            CGRect(x: 1862, y: 96, width: 4, height: first - 96), CGRect(x: 1862, y: last, width: 4, height: 440 - last),
        ])
        #expect(look.mends.inner.count == BlockCover.mostMends.inner && look.mends.outer.count == BlockCover.mostMends.outer)
        // Up to the end of the Dock there is nothing beside them.
        var toTheEnd = dock
        toTheEnd.grown = [CGRect(x: 1860, y: 400, width: 38, height: 38)]
        let ended = try self.look(toTheEnd, growingBlocks(on: dock), isMagnified: true).mends
        #expect(ended.inner == [CGRect(x: 1866, y: 96, width: 6, height: 298), CGRect(x: 1866, y: 394, width: 2, height: 46)])
        #expect(ended.outer == [CGRect(x: 1862, y: 96, width: 4, height: 298)])
        // Without items that grow the cover does it alone, and so it does on a system that has no mends.
        for (isMagnified, canMend) in [(false, true), (true, false)] {
            let mends = try self.look(dock, growingBlocks(on: dock), isMagnified: isMagnified, canMend: canMend).mends
            #expect(mends.inner.isEmpty && mends.outer.isEmpty)
        }
    }

    @Test func theBlocksReachAsFarAsTheMendedEdge() throws {
        // A bar that ends between two points may have the line at either, and the mend lies on both.
        for (thickness, edge) in [(48, 1866), (48.7, 1865)] as [(CGFloat, CGFloat)] {
            var dock = growing(thickness: thickness)
            dock.grown = []
            let look = try look(dock, growingBlocks(on: dock), isMagnified: true)
            #expect(look.mends.inner == [CGRect(x: edge, y: 96, width: thickness == 48 ? 6 : 8, height: 344)])
            #expect(look.mends.outer == [CGRect(x: edge - 4, y: 96, width: 4, height: 344)])
            // The corner beside the gap begins at that edge, and the cover reaches a point beyond the bar there.
            #expect(look.path.contains(CGPoint(x: edge + 0.5, y: 384)) && !look.path.contains(CGPoint(x: edge - 0.7, y: 384)))
            #expect(!look.path.contains(CGPoint(x: edge + 0.5, y: 368)))
        }
        // The same at the other sides.
        let left = dock([], from: 40, length: 1000, thickness: 46, side: .left)
        let side = try look(left, blocks(on: left), isMagnified: true).mends
        #expect(side.inner == [CGRect(x: 46, y: 40, width: 6, height: 1000)] && side.outer == [CGRect(x: 52, y: 40, width: 4, height: 1000)])
        let bottom = try look(twoBlocks, blocks(on: twoBlocks, corner: 0.3), isMagnified: true)
        #expect(bottom.mends.inner == [CGRect(x: 262, y: 60, width: 440, height: 6)])
        #expect(bottom.mends.outer == [CGRect(x: 262, y: 66, width: 440, height: 4)])
        #expect(!bottom.path.contains(CGPoint(x: 500, y: 64.5)) && !bottom.path.contains(CGPoint(x: 500, y: 65.5)))
        #expect(bottom.path.contains(CGPoint(x: 500, y: 5.5)) && bottom.path.contains(CGPoint(x: 322.5, y: 65.5)) && bottom.path.contains(CGPoint(x: 330, y: 66.5)))
    }

    // MARK: From one look to the next

    /// Whether the cover takes two points more of the bar at the edge by the screen, and all that is between the two.
    private func hasSlack(_ look: BlockCover.Look) -> Bool {
        let points = [CGPoint(x: 1912.5, y: 280), CGPoint(x: 1919, y: 280)].map { look.path.contains($0) }
        #expect(points[0] == points[1] && !look.path.contains(CGPoint(x: 1911.5, y: 280)))
        return points[0]
    }

    @Test func moreIsCoveredUntilTheDockHasBeenAtItsPlaceForAMoment() throws {
        var dock = growing()
        dock.grown = []
        let blocks = growingBlocks(on: dock)
        var cover = BlockCover(canMend: true)
        func look(at time: TimeInterval, _ scene: DockScene, followed: CGFloat?) throws -> BlockCover.Look {
            try self.look(with: &cover, at: time, scene, blocks, followed: followed)
        }
        let coming = scene(dock, isMagnified: true) { $0.slide.away = 0.5 }
        let there = scene(dock, isMagnified: true)
        // On its way. It slides from as far as the scene has it, 26.5 of 53 points, while the Dock is not followed.
        let first = try look(at: 10, coming, followed: 20)
        #expect(hasSlack(first) && first.next != nil && first.distance == 27 && first.side == .right)
        // The side of the mend is as it is at rest, and so are the strips.
        #expect(first.path.contains(CGPoint(x: 1866.5, y: 384)) && !first.path.contains(CGPoint(x: 1865.3, y: 384)) && !first.path.contains(CGPoint(x: 1866.5, y: 280)))
        // It has arrived, and is seen a picture or two later.
        let arrived = try look(at: 10.02, there, followed: 0)
        let next = try #require(arrived.next)
        #expect(hasSlack(arrived) && next.wait > 0.02 && next.wait < 0.03 && arrived.mends == first.mends)
        // Nothing more is heard of it, and the look after the wait finds it at rest.
        let rested = try look(at: 10.02 + next.wait, next.scene, followed: nil)
        #expect(!hasSlack(rested) && rested.next == nil && rested.mends == first.mends)
        // Not when it has set off again by then.
        #expect(hasSlack(try look(at: 11, next.scene, followed: 3)))
    }

    @Test func aDockThatIsNotFollowedIsWhereTheTimePutsIt() throws {
        var dock = growing()
        dock.grown = []
        let blocks = growingBlocks(on: dock)
        var cover = BlockCover(canMend: true)
        let coming = scene(dock, isMagnified: true) { $0.slide.away = 0.5 }
        let first = try look(with: &cover, at: 10, coming, blocks, followed: nil)
        let next = try #require(first.next)
        // The scene to look with then is the same with the Dock at its place.
        #expect(hasSlack(first) && next.wait > 0.04 && next.scene.slide.away == 0 && next.scene.slide.places == dock)
        let rested = try look(with: &cover, at: 10 + next.wait, next.scene, blocks, followed: nil)
        #expect(!hasSlack(rested) && rested.next == nil && rested.distance == 0)
    }

    @Test func aDockThatLeavesIsNotWaitedFor() throws {
        let dock = growing()
        let blocks = growingBlocks(on: dock)
        let leaving = scene(nil, isMagnified: true) { $0.slide.leaving = dock }
        var cover = BlockCover(canMend: true)
        // It sets off any moment, also while it says that it is at its place.
        let look = try look(with: &cover, at: 10, leaving, blocks, followed: 0)
        #expect(hasSlack(look) && look.next == nil)
        // The items are on their way back to their size, so there is one strip all along, and none further out.
        #expect(look.mends.inner == [CGRect(x: 1866, y: 96, width: 6, height: 344)] && look.mends.outer.isEmpty)
    }

    @Test func aDockWhoseItemsDoNotGrowIsCoveredTheSameOnItsWay() throws {
        let dock = growing()
        let blocks = growingBlocks(on: dock)
        let coming = scene(dock) { $0.slide.away = 0.5 }
        var cover = BlockCover(canMend: true)
        var asked = 0
        func look(_ scene: DockScene) throws -> BlockCover.Look {
            let look = cover.look(at: { asked += 1; return 10 }, scene, blocks, drawn(blocks, scene), followed: { asked += 1; return 20 })
            return try #require(look)
        }
        let look = (coming: try look(coming), there: try look(scene(dock)))
        #expect(!hasSlack(look.coming) && look.coming.next == nil && look.coming.distance == 27 && look.there.distance == 0)
        // It is worked out once for both, and neither the time nor the Dock is asked for.
        #expect(look.coming.path === look.there.path && asked == 0)
    }

    @Test func aDockThatIsAwayIsNotCovered() {
        let blocks = blocks(on: twoBlocks)
        var cover = BlockCover(canMend: true)
        let look = cover.look(at: { 10 }, scene(nil), blocks, drawn(blocks, scene(nil)), followed: { nil })
        #expect(look == nil)
    }
}
