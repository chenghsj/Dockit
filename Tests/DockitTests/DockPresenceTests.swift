import CoreGraphics
import DockitCore
import Foundation
import Testing
@testable import Dockit

/// A Dock that is looked at again and again, at times that are given.
private final class LookedAt {
    var presence = DockPresence()
    var hides = true
    /// Whether the pointer or an open group keeps the Dock on the screen.
    var isKept = true
    /// Whether an open group keeps it there or the pointer has called it at the screen's edge.
    var isCalled = true
    var isOnScreen = true
    var geometry: DockGeometry?
    /// How often the window list was looked at, and how long it takes to answer.
    private(set) var asks = 0
    var answersAfter: TimeInterval = 0
    let slideTime = 1.0

    init() {
        let safari = URL(fileURLWithPath: "/Applications/Safari.app")
        geometry = DockGeometry(measure: DockMeasure(start: 262, length: 200, thickness: 60, places: [
            DockMeasure.Place(kind: .item(safari), start: 270, length: 48),
        ]), endsWithGap: false, screen: CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    private func sight(at time: TimeInterval) -> DockPresence.Sight {
        DockPresence.Sight(
            time: time, hides: hides, isKept: isKept, isCalled: isCalled, isExpected: isKept, geometry: geometry, slideTime: slideTime
        ) { [self] in
            asks += 1
            return (isOnScreen, time + answersAfter)
        }
    }

    @discardableResult
    func look(
        at time: TimeInterval, followed: CGFloat? = nil, pointer: CGFloat = 0, isAtEdge: Bool = false, isNeeded: Bool = true
    ) -> DockPresence.Look {
        presence.look(at: time, sight(at: time), followed: { followed }, pointer: CGPoint(x: pointer, y: 0),
                      isPointerAtEdge: isAtEdge, isNeeded: isNeeded)
    }

    func settled(at time: TimeInterval) -> DockGeometry? { presence.settled(sight(at: time)) }

    /// Has it come at 10 and be at its place, last looked at at 12.
    func arrive(followed: CGFloat? = nil) {
        for time in [10, 11, 12.0] { look(at: time, followed: followed) }
    }
}

/// How much is beyond the edge, `time` after it came or after the pointer left, for a Dock with the setting above.
private func arriving(_ time: TimeInterval) -> Double { DockSlide.away(arrivingFor: time + DockSlide.drawingTime, duration: 1) }
private func leaving(_ time: TimeInterval) -> Double { DockSlide.away(leavingFor: time, duration: 1) }
private func isClose(_ one: Double, _ other: Double) -> Bool { abs(one - other) < 0.000001 }

/// Whether the Dock is on the screen and how much of it, from one look to the next.
@Suite struct DockPresenceTests {
    @Test func aDockThatStaysIsAllThere() {
        let dock = LookedAt()
        (dock.hides, dock.isKept) = (false, false)
        for time in [10, 10.02, 10.5, 12, 40.0] {
            let look = dock.look(at: time)
            #expect(look.shown == dock.geometry && look.away == 0 && !look.isLeaving && !look.isSliding, "\(time)")
        }
        // Not even once its window is gone: it does not slide.
        dock.isOnScreen = false
        dock.look(at: 41)
        let gone = dock.look(at: 42.5)
        #expect(gone.shown == nil && gone.places == nil && !gone.isLeaving && gone.away == 0)
        // Nothing to show without its places.
        (dock.isOnScreen, dock.geometry) = (true, nil)
        #expect(dock.look(at: 43).shown == nil)
    }

    @Test func aDockThatHidesComesOnceItsWindowIsThere() {
        let dock = LookedAt()
        dock.isOnScreen = false
        #expect(dock.look(at: 10).places == nil)
        #expect(dock.look(at: 10.02).places == nil)
        dock.isOnScreen = true
        // It came halfway between the last look and this one.
        var last = dock.look(at: 10.06)
        #expect(last.shown == dock.geometry && isClose(last.away, arriving(0.02)) && last.away > 0.99)
        #expect(last.isSliding && !last.isLeaving)
        for time in [10.1, 10.13, 10.17, 10.21] {
            let look = dock.look(at: time)
            #expect(isClose(look.away, arriving(time - 10.04)) && look.away < last.away, "\(time)")
            #expect(look.coming == look.away && look.isSliding)
            last = look
        }
        let arrived = dock.look(at: 10.3)
        #expect(arrived.shown == dock.geometry && arrived.away == 0 && !arrived.isSliding)
    }

    @Test func aDockNotLookedForInAWhileCameJustNow() {
        let dock = LookedAt()
        dock.isOnScreen = false
        dock.look(at: 10)
        dock.isOnScreen = true
        // From halfway, 0.2 seconds ago, it would be there by now.
        #expect(dock.look(at: 10.4).away == 1)
        #expect(isClose(dock.look(at: 10.5).away, arriving(0.1)))
        // The time that counts is the one when the window list has answered.
        let slow = LookedAt()
        slow.answersAfter = 0.01
        slow.look(at: 10)
        slow.answersAfter = 0.03
        #expect(isClose(slow.look(at: 10.1).away, arriving(0.12)))
    }

    @Test func theWindowListIsSeldomAskedOnceTheDockHasArrived() {
        let dock = LookedAt()
        // With each look while it slides in.
        for (index, time) in [10, 10.01, 10.02, 10.4].enumerated() {
            dock.look(at: time)
            #expect(dock.asks == index + 1)
        }
        dock.look(at: 10.6)
        #expect(dock.asks == 5)
        // Just seen, by either of those who ask.
        dock.look(at: 10.65)
        #expect(dock.settled(at: 10.69) == dock.geometry && dock.asks == 5)
        dock.look(at: 10.71)
        #expect(dock.asks == 6)
        // The pointer leaving is seen without it.
        dock.isKept = false
        dock.look(at: 10.9)
        #expect(dock.asks == 6)
    }

    @Test func aDockThatIsAwayIsLookedForOnlyNowAndThenUntilItIsCalled() {
        #expect(DockPresence.looks(now: 10, isAbout: false, unseenAt: nil), "Never looked for yet")
        #expect(!DockPresence.looks(now: 10.05, isAbout: false, unseenAt: 10), "The pointer rests near the edge without calling it")
        #expect(DockPresence.looks(now: 10.1, isAbout: false, unseenAt: 10), "A Dock that the keyboard calls is still found soon")
        #expect(DockPresence.looks(now: 10.01, isAbout: true, unseenAt: 10), "Called at the edge, on the screen, or kept there")
        // The pointer rests near the edge for a second with the Dock away, looked at sixty times.
        let dock = LookedAt()
        (dock.isOnScreen, dock.isCalled) = (false, false)
        for step in 0..<60 { #expect(dock.look(at: 10 + Double(step) / 60).shown == nil) }
        #expect(dock.asks == 10)
        // Called at the edge, it is looked for with every look.
        dock.isCalled = true
        for step in 0..<6 { dock.look(at: 11 + Double(step) / 60) }
        #expect(dock.asks == 16)
        // The keyboard brings it up while the pointer only rests there. Once found it is looked for with every look.
        (dock.isOnScreen, dock.isCalled) = (true, false)
        #expect(dock.look(at: 12).shown == dock.geometry && dock.asks == 17)
        #expect(dock.look(at: 12.02).shown == dock.geometry && dock.asks == 18)
    }

    @Test func theDockIsStillThereWhileDesktopsAreSwitched() {
        let dock = LookedAt()
        dock.arrive()
        dock.isOnScreen = false
        for time in [12.2, 12.8, 13.39] {
            let look = dock.look(at: time)
            #expect(look.shown == dock.geometry && look.away == 0, "\(time)")
        }
        #expect(dock.look(at: 13.41).shown == nil)
        // Seen in between, the time starts over.
        let other = LookedAt()
        other.arrive()
        for (time, isOnScreen) in [(12.2, false), (13, true), (13.2, false), (14.3, false)] {
            other.isOnScreen = isOnScreen
            #expect(other.look(at: time).shown != nil, "\(time)")
        }
    }

    @Test func theDockLeavesWithThePointerAsFarAsTheTimeTells() {
        let dock = LookedAt()
        dock.arrive()
        dock.isKept = false
        // The pointer left halfway between the last look and this one, which is at 12.02.
        for time in [12.04, 12.1, 12.15, 12.2, 12.4, 12.59] {
            let look = dock.look(at: time)
            #expect(look.shown == nil && look.isLeaving && look.leaving == dock.geometry && look.places == dock.geometry)
            #expect(isClose(look.away, leaving(time - 12.02)) && look.coming == 0 && look.isSliding, "\(time)")
        }
        let gone = dock.look(at: 12.61)
        #expect(gone.places == nil && !gone.isLeaving && !gone.isSliding && gone.away == 0)
    }

    @Test func theDockLeavesByItsOwnWordWhileItIsFollowed() {
        let dock = LookedAt()
        dock.arrive(followed: 0)
        dock.isKept = false
        // It reaches 65 in. It is there for longer than the time alone would have it, for as long as it says so.
        for (time, followed) in [(12.02, 0), (12.3, 13), (12.55, 26), (12.8, 64)] as [(TimeInterval, CGFloat)] {
            let look = dock.look(at: time, followed: followed)
            #expect(look.isLeaving && look.leaving == dock.geometry && look.away == Double(followed / 65), "\(time)")
        }
        // And a moment more, no further than all the way.
        let last = dock.look(at: 12.84, followed: 70)
        #expect(last.isLeaving && last.away == 1)
        #expect(!dock.look(at: 12.86, followed: 70).isLeaving)
        // Not when it was last there too long ago.
        let late = LookedAt()
        late.arrive(followed: 0)
        late.isKept = false
        #expect(!late.look(at: 12.31, followed: 13).isLeaving)
        // Its word also goes before the time while it arrives.
        let coming = LookedAt()
        #expect(coming.look(at: 10, followed: 13).away == 0.2)
    }

    @Test func theDockIsFollowedWhileItMayMove() {
        let dock = LookedAt()
        // It has not said yet that it has arrived.
        #expect(dock.look(at: 10).isToFollow)
        #expect(dock.look(at: 11).isToFollow)
        // On its way, and then at rest.
        #expect(dock.look(at: 11.1, followed: 3).isToFollow)
        #expect(!dock.look(at: 11.2, followed: 0).isToFollow)
        #expect(!dock.look(at: 11.3).isToFollow)
        // The pointer has moved, and then has not.
        #expect(dock.look(at: 11.4, followed: 0, pointer: 5).isToFollow)
        #expect(!dock.look(at: 11.5, followed: 0, pointer: 5).isToFollow)
        // On its way out.
        dock.isKept = false
        #expect(dock.look(at: 11.52, followed: 20, pointer: 5).isToFollow)
        // Away, it is only followed when the pointer calls it.
        #expect(!dock.look(at: 13, pointer: 9).isToFollow)
        #expect(dock.look(at: 13.1, pointer: 9, isAtEdge: true).isToFollow)
        #expect(!dock.look(at: 13.2, followed: 0, pointer: 9, isAtEdge: true).isToFollow)
    }

    /// Set to slide fast, or not at all, it is at its place by the time it is first seen on the screen.
    @Test func whatSlidesWithTheDockIsReadyBeforeItComes() {
        let dock = LookedAt()
        (dock.isOnScreen, dock.isCalled) = (false, false)
        // The pointer comes near, and does not call it yet.
        let near = dock.look(at: 10, pointer: 1)
        #expect(near.awaited == dock.geometry && near.carried == dock.geometry && near.carriedAway == 1)
        #expect(near.places == nil && near.coming == 0 && !near.isSliding, "Nothing is drawn of it yet")
        #expect(near.isToFollow && !dock.look(at: 10.02, pointer: 1).isToFollow, "Not for a pointer that only rests there")
        // It comes, and is carried by its own place from there.
        (dock.isOnScreen, dock.isCalled) = (true, true)
        let coming = dock.look(at: 10.04, followed: 13, pointer: 2, isAtEdge: true)
        #expect(coming.awaited == nil && coming.carried == dock.geometry && coming.carriedAway == 0.2)
        // It leaves, and is not waited for with the pointer elsewhere.
        dock.look(at: 11, followed: 0)
        dock.isKept = false
        let leaving = dock.look(at: 11.02, followed: 13)
        #expect(leaving.awaited == nil && leaving.carriedAway == 0.2)
        #expect(dock.look(at: 12, followed: 70).carried == nil)
        // Nor is a Dock that does not hide, or one at which nothing is drawn.
        let other = LookedAt()
        other.isOnScreen = false
        #expect(other.look(at: 10, isNeeded: false).carried == nil)
        other.hides = false
        #expect(other.look(at: 10.02).carried == nil)
    }

    @Test func aDockWithNothingDrawnAtItIsNotAskedFor() {
        let dock = LookedAt()
        dock.arrive(followed: 0)
        let asks = dock.asks
        // Its leaving is still brought up to date, by the time alone.
        let look = dock.look(at: 12.1, followed: 13, pointer: 5, isAtEdge: true, isNeeded: false)
        #expect(look.shown == nil && look.isLeaving && isClose(look.away, leaving(0.05)) && !look.isToFollow)
        #expect(!dock.look(at: 12.7, pointer: 6, isAtEdge: true, isNeeded: false).isLeaving && dock.asks == asks)
        // So is where the pointer was, and that the Dock has to say again that it has arrived.
        #expect(!dock.look(at: 13, followed: 0, pointer: 6).isToFollow)
        dock.look(at: 13.1, pointer: 6, isNeeded: false)
        #expect(dock.look(at: 13.2, pointer: 6).isToFollow)
    }

    @Test func theDockHasSettledOnceAllOfItIsThere() {
        let dock = LookedAt()
        dock.isOnScreen = false
        #expect(dock.settled(at: 10) == nil)
        dock.isOnScreen = true
        #expect(dock.settled(at: 10.02) == nil && dock.settled(at: 10.1) == nil)
        // What was seen for that counts for the looks as well: it came at 10.01.
        #expect(isClose(dock.look(at: 10.12).away, arriving(0.11)))
        #expect(dock.settled(at: 10.3) == dock.geometry)
        // But it says nothing about the leaving, which goes by the last look: halfway from 10.12 to 10.32.
        dock.isKept = false
        #expect(dock.settled(at: 10.31) == nil)
        #expect(isClose(dock.look(at: 10.32).away, leaving(0.1)))
    }
}
