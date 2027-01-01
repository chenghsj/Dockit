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
            slide: DockPresence.Look(shown: nil, leaving: nil, away: 0, isToFollow: false, isKept: false), hides: true,
            isMagnified: false, isGrowing: false, showsRecents: false, arrangement: [], isAbout: false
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
        #expect(pace { $0.hides = false; $0.slide.isKept = true } == seldom, "A Dock that stays, with the pointer on it")
        // With nothing drawn, whatever the pointer does.
        #expect(pace(DockNeeds(), isAppActive: true) { $0.slide.isKept = true; $0.isAbout = true } == seldom)
    }

    @Test func aDockThatMayComeIsLookedAtAsOftenAsTheScreenIsDrawn() {
        let always = DockPace(wait: 1 / 60, isFast: true)
        #expect(pace { $0.slide.isKept = true; $0.isAbout = true } == always)
        // A pointer that only rests near the edge is heard of when it moves, but not while this app is in front.
        #expect(pace { $0.slide.isKept = true } == DockPace(wait: 1 / 10, isFast: false))
        #expect(pace(isAppActive: true) { $0.slide.isKept = true } == always)
        #expect(pace(isAppActive: true) == DockPace(wait: 1 / 30, isFast: false))
    }

    @Test func aDockThatMayComeByItselfIsWaitedForWhereAnythingIsDrawn() {
        #expect(pace { $0.isStirred = true } == DockPace(wait: 1 / 60, isFast: true))
        #expect(pace(DockNeeds()) { $0.isStirred = true } == DockPace(wait: 1, isFast: false))
    }

    /// A recording keeps a film from playing, whose buttons are where the pointer would be near the Dock.
    @Test func whatIsBehindTheDockIsRecordedOnlyOnceTheDockComes() {
        #expect(!scene().isToRecord)
        #expect(!scene { $0.slide.isKept = true; $0.isAbout = true }.isToRecord, "The pointer is only near")
        #expect(!scene { $0.isStirred = true }.isToRecord, "Another app came to the front")
        #expect(scene { $0.isCalled = true; $0.slide.isKept = true }.isToRecord)
        #expect(!scene { $0.isCalled = true }.isToRecord, "The pointer has left again")
        #expect(scene { $0.isUnexplained = true }.isToRecord)
        #expect(scene { $0.slide.shown = Self.geometry }.isToRecord)
        #expect(scene { $0.slide.leaving = Self.geometry }.isToRecord)
    }

    /// The windows are on the move then, and the last picture has them where they were.
    @MainActor @Test func theCoverOfADockThatComesByItselfBeginsWithANewPicture() {
        func waits(isShown: Bool = false, age: TimeInterval = 0.4, _ change: (inout DockScene) -> Void = { _ in }) -> Bool {
            DockCover.awaitsPicture(scene {
                ($0.isAlone, $0.slide.shown, $0.slide.away) = (true, Self.geometry, 0.5)
                change(&$0)
            }, isShown: isShown, age: age)
        }
        #expect(waits() && !waits(age: 0.01) && !waits(isShown: true))
        #expect(!waits { $0.slide.away = 0 }, "Nothing may move any more, and no picture come")
        #expect(!waits { $0.isAlone = false }, "What is behind a Dock that the pointer calls is as it was")
    }

    @Test func aDockThatSlidesIsFollowedWithThePointerGone() throws {
        let always = DockPace(wait: 1 / 60, isFast: true)
        #expect(pace { $0.slide.shown = Self.geometry; $0.slide.away = 0.4 } == always)
        #expect(pace { $0.slide.leaving = Self.geometry } == always)
        #expect(pace { $0.slide.shown = Self.geometry; $0.hides = false }.wait == 1)
    }

    /// The pointer may leave at any moment, also while the Dock is being looked at. As long as the Dock is drawn at,
    /// the next look has to come soon, or the colour behind it stays when it has gone.
    @Test func aDockThatIsStillDrawnAtIsLookedAtAgainSoon() {
        var presence = DockPresence()
        func look(at time: TimeInterval, isKept: Bool) -> DockPresence.Look {
            let sight = DockPresence.Sight(
                time: time, hides: true, isKept: isKept, isCalled: isKept, isExpected: isKept, geometry: Self.geometry, slideTime: 0.2
            ) { (true, time) }
            return presence.look(at: time, sight, followed: { nil }, pointer: .zero, isPointerAtEdge: false, isNeeded: true)
        }
        for time in [10, 10.5, 11] { _ = look(at: time, isKept: true) }
        // The last look that finds the pointer at the Dock, which is at rest.
        let last = look(at: 11.1, isKept: true)
        #expect(last.shown != nil && !last.isSliding)
        #expect(pace(DockNeeds(hasTint: true)) { $0.slide = last; $0.isAbout = true } == DockPace(wait: 1 / 60, isFast: true))
        // The next one finds it gone, and the Dock on its way.
        let next = look(at: 11.12, isKept: false)
        #expect(next.shown == nil && next.isLeaving && !next.isKept)
    }

    @Test func aDockIsAtRestOnceItHasBeenAwayForASecond() {
        var rest = DockRest()
        func note(_ time: TimeInterval, isKnown: Bool = true, isLeftAlone: Bool = true, _ change: (inout DockScene) -> Void = { _ in }) -> TimeInterval? {
            rest.note(scene { $0.time = time; change(&$0) }, isKnown: isKnown, isLeftAlone: isLeftAlone)
            return rest.remaining(at: time)
        }
        #expect(note(10) == 1 && note(10.75) == 0.25 && note(11) == 0 && note(15) == 0)
        // Each of these begins it anew.
        #expect(note(16) { $0.slide.leaving = Self.geometry } == nil, "None of it may be seen any more")
        #expect(note(17) == 1 && note(17.5) { $0.slide.isKept = true } == nil && note(18) == 1)
        #expect(note(18.5) { $0.isStirred = true } == nil && note(19) == 1 && note(19.5, isLeftAlone: false) == nil)
        // And with these it never is.
        #expect(note(20, isKnown: false) == nil && note(25, isKnown: false) == nil)
        #expect(note(26) { $0.hides = false } == nil && note(30) { $0.hides = false } == nil)
    }

    @Test func itemsThatGrowAreAskedForTwiceAsOften() {
        #expect(pace { $0.isGrowing = true; $0.slide.isKept = true } == DockPace(wait: 1 / 120, isFast: true))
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
