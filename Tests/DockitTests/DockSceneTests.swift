import CoreGraphics
import DockPopup
import Foundation
import Testing
@testable import Dockit

@Suite struct DockSceneTests {
    private static let geometry = DockGeometry(
        measure: DockMeasure(start: 100, length: 400, thickness: 60, places: []), side: .bottom, endsWithGap: false,
        screen: CGRect(x: 0, y: 0, width: 1000, height: 800)
    )

    /// A Dock that hides and is away, with the pointer elsewhere.
    private func scene(_ change: (inout DockScene) -> Void = { _ in }) -> DockScene {
        var scene = DockScene(
            time: 0, edge: DockEdge(side: .bottom, thickness: 70),
            slide: DockPresence.Look(shown: nil, leaving: nil, away: 0, isToFollow: false), hides: true, isMagnified: false,
            isGrowing: false, showsRecents: false, arrangement: [], isKept: false, isAbout: false
        )
        change(&scene)
        return scene
    }

    private func pace(
        _ needs: DockNeeds = DockNeeds(hasLines: true), covers: Bool = false, isAppActive: Bool = false,
        _ change: (inout DockScene) -> Void = { _ in }
    ) -> DockPace {
        .after(scene(change), needs, covers: covers, isAppActive: isAppActive)
    }

    @Test func aDockLeftAloneIsSeldomLookedAt() {
        let seldom = DockPace(wait: 1, isFast: false)
        #expect(pace() == seldom)
        #expect(pace { $0.hides = false; $0.isKept = true } == seldom, "A Dock that stays, with the pointer on it")
        // With nothing drawn, whatever the pointer does.
        #expect(pace(DockNeeds(), isAppActive: true) { $0.isKept = true; $0.isAbout = true } == seldom)
    }

    @Test func aDockThatMayComeIsLookedAtAsOftenAsTheScreenIsDrawn() {
        let always = DockPace(wait: 1 / 60, isFast: true)
        #expect(pace { $0.isKept = true; $0.isAbout = true } == always)
        // A pointer that only rests near the edge is heard of when it moves, but not while this app is in front.
        #expect(pace { $0.isKept = true } == DockPace(wait: 1 / 10, isFast: false))
        #expect(pace(isAppActive: true) { $0.isKept = true } == always)
        #expect(pace(isAppActive: true) == DockPace(wait: 1 / 30, isFast: false))
    }

    @Test func aDockThatSlidesIsFollowedWithThePointerGone() throws {
        let always = DockPace(wait: 1 / 60, isFast: true)
        #expect(pace { $0.slide.shown = Self.geometry; $0.slide.away = 0.4 } == always)
        #expect(pace { $0.slide.leaving = Self.geometry } == always)
        #expect(pace { $0.slide.shown = Self.geometry }.wait == 1)
    }

    @Test func itemsThatGrowAreAskedForTwiceAsOften() {
        #expect(pace { $0.isGrowing = true; $0.isKept = true } == DockPace(wait: 1 / 120, isFast: true))
    }

    @Test func aCoverFollowsItemsThatMoveByThemselves() {
        let blocks = DockNeeds(hasBlocks: true, isSettling: true)
        #expect(pace(blocks, covers: true) == DockPace(wait: 1 / 30, isFast: false) && pace(blocks, covers: false).wait == 1)
        #expect(pace(DockNeeds(hasLines: true, isSettling: true), covers: false).wait == 1, "Lines can wait")
    }

    @Test func aColourBeingPickedIsFollowed() {
        #expect(pace(DockNeeds(hasTint: true), isAppActive: true) { $0.hides = false } == DockPace(wait: 1 / 30, isFast: false))
        #expect(pace(DockNeeds(hasTint: true)) { $0.hides = false }.wait == 1)
    }
}
