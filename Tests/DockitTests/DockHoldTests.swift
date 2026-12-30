import CoreGraphics
import Foundation
import Testing
@testable import Dockit

/// Stands in for the Dock, and for the time: what is to be done later is done when the test says so.
@MainActor
private final class Recorder: HoldSystem {
    enum Told: Equatable { case change(DockShield.Changes?), at(CGPoint, pid_t), left(pid_t) }

    /// Whether the system lets what the Dock hears be changed. It may not, although the permission is given.
    var allowsChanges = true
    /// Whether a change still takes, once it was said that it can be made.
    var takesChanges = true
    /// What happens while what the Dock hears is being changed.
    var whileChanging: (() -> Void)?
    /// For which Dock that was asked, and what the Dock hears changed now.
    private(set) var asked: [pid_t] = []
    private(set) var inForce: DockShield.Changes?
    /// All that was told, in order. Of the changes only those that are other ones than before.
    private(set) var told: [Told] = []
    private(set) var keepsNamesAway: Bool?
    private var timer: (@MainActor () -> Void)?
    private var later: [(delay: TimeInterval, act: @MainActor () -> Void)] = []

    var hasTimer: Bool { timer != nil }
    var delays: [TimeInterval] { later.map(\.delay) }
    /// How often the Dock was told where the pointer is.
    var tellings: Int { told.filter { if case .at = $0 { true } else { false } }.count }

    func fireTimer() { timer?() }
    func fireNext() { later.removeFirst().act() }
    func forget() { told = [] }

    func isReady(for dock: pid_t) -> Bool {
        asked.append(dock)
        return allowsChanges
    }
    func change(_ changes: DockShield.Changes?) -> Bool {
        let changes = allowsChanges && takesChanges ? changes : nil
        if changes != inForce { told.append(.change(changes)) }
        inForce = changes
        whileChanging?()
        return changes != nil
    }
    func tell(_ dock: pid_t, thePointerIsAt place: CGPoint) { told.append(.at(place, dock)) }
    func tellThePointerLeft(_ dock: pid_t) { told.append(.left(dock)) }
    func say(keepsNamesAway: Bool) { self.keepsNamesAway = keepsNamesAway }
    func tick(_ act: (@MainActor () -> Void)?) { timer = act }
    func after(_ delay: TimeInterval, _ act: @escaping @MainActor () -> Void) { later.append((delay, act)) }
}

private let bar = CGRect(x: 100, y: 0, width: 400, height: 65)
private let place = CGPoint(x: 102, y: 799)
private let places = [CGRect(x: 150, y: 0, width: 50, height: 65)]

/// A Dock that hides itself with a group in it, the pointer at it, and nothing open.
@MainActor
private final class Held {
    let system = Recorder()
    var isPointerNear = true
    var groups = places
    var facts: DockHold.Facts!
    private(set) var hold: DockHold!

    init() {
        facts = DockHold.Facts(
            keepsDock: true, opensOnHover: true, isOpenHere: false, isAllowed: true, dock: 7, hides: true, isMagnified: false,
            bar: bar, place: place, isPointerNear: { [unowned self] in isPointerNear }, groups: { [unowned self] in groups }
        )
        hold = DockHold(system: system) { [unowned self] in facts }
        hold.update()
        system.forget()
    }

    /// The popup here comes or goes.
    func open() {
        facts.isOpenHere = true
        hold.tick()
    }
    func close() {
        facts.isOpenHere = false
        hold.update()
    }
}

/// How the Dock is kept while a group is open.
@MainActor @Suite struct DockHoldTests {
    private let names = DockShield.Changes(dock: 7, place: place, items: places)
    private let both = DockShield.Changes(dock: 7, place: place, items: places, band: bar)
    private let band = DockShield.Changes(dock: 7, place: place, band: bar)

    // MARK: Opened by the pointer

    @Test func aGroupThatOpensKeepsTheDockUntilItCloses() {
        let held = Held()
        #expect(!held.hold.isHolding && held.hold.hidesNames && held.system.inForce == names)
        held.open()
        #expect(held.hold.isHolding && held.system.told == [.change(both)], "The Dock sees the pointer by itself")
        held.isPointerNear = false
        held.hold.tick()
        held.hold.tick()
        held.close()
        // It is let go of first, or it would not get to hear that the pointer has left.
        #expect(held.system.told == [.change(both), .at(place, 7), .at(place, 7), .change(names), .left(7)])
        held.hold.update()
        #expect(!held.hold.isHolding && held.system.told.count == 5, "Told once")
    }

    @Test func aPointerThatIsAtTheDockLeavesItByItself() {
        let held = Held()
        held.open()
        held.close()
        #expect(held.system.told == [.change(both), .change(names)], "Never told anything")
        held.open()
        held.isPointerNear = false
        held.hold.tick()
        held.isPointerNear = true
        held.system.forget()
        held.close()
        #expect(held.system.told == [.change(names)])
    }

    @Test func aDockThatStartsAgainIsHeldAgainAndToldInTheEnd() {
        let held = Held()
        held.isPointerNear = false
        held.open()
        let known = held.facts!
        (held.facts.dock, held.facts.bar, held.facts.place) = (nil, nil, nil)
        held.system.forget()
        held.hold.tick()
        #expect(!held.hold.isHolding && held.system.told == [.change(nil)] && held.system.keepsNamesAway == false)
        held.facts = known
        held.hold.update()
        #expect(held.hold.isHolding)
        held.close()
        #expect(held.system.told == [.change(nil), .change(both), .change(names), .left(7)])
    }

    // MARK: Opened by a click

    @Test func aClickKeepsTheDockByATimerOfItsOwn() {
        let held = Held()
        held.hold.hear(openByClick: ["a"])
        #expect(held.hold.isHolding && held.system.hasTimer && held.system.delays == [0, 0.08, 0.2])
        held.system.forget()
        held.system.fireTimer()
        #expect(held.system.told.isEmpty, "The pointer is at the Dock")
        held.isPointerNear = false
        held.system.fireTimer()
        #expect(held.system.told == [.at(place, 7)])
        // From one group to the next there are two for a moment.
        held.hold.hear(openByClick: ["a", "b"])
        held.hold.hear(openByClick: ["b"])
        #expect(held.hold.isHolding && held.system.hasTimer && held.system.told == [.at(place, 7)])
        held.hold.hear(openByClick: [])
        #expect(!held.hold.isHolding && !held.system.hasTimer)
        #expect(held.system.told == [.at(place, 7), .change(names), .left(7)])
    }

    @Test func aDockWithoutAnAnswerIsNotLetGoOfByTheTimer() {
        let held = Held()
        held.hold.hear(openByClick: ["a"])
        held.isPointerNear = false
        (held.facts.bar, held.facts.place) = (nil, nil)
        held.system.forget()
        held.system.fireTimer()
        #expect(held.hold.isHolding && held.system.told.isEmpty)
    }

    /// The pointer rests on the group that was clicked, with the name showing.
    @Test func theNameGoesOnceTheDockHearsOfThePointerAgain() {
        let held = Held()
        held.hold.hear(openByClick: ["a"])
        held.system.forget()
        // As the Dock was when the group was clicked, whatever becomes of it meanwhile.
        held.facts.dock = 8
        held.facts.place = .zero
        held.system.fireNext()
        held.system.fireNext()
        #expect(held.system.told == [.at(place, 7), .at(place, 7)])
        held.hold.hear(openByClick: [])
        held.system.forget()
        held.system.fireNext()
        #expect(held.system.told.isEmpty, "Closed between two of them")
    }

    @Test func takingTheNameAwayIsNotKeepingTheDock() {
        let held = Held()
        held.hold.hear(openByClick: ["a"])
        for _ in 0..<3 { held.system.fireNext() }
        held.isPointerNear = false
        held.system.forget()
        held.hold.hear(openByClick: [])
        #expect(held.system.told == [.change(names)], "It was never told that the pointer stays, and so not that it left")
    }

    @Test func theNameGoesForADockThatIsNotKeptAsWell() {
        for change in [{ $0.facts.hides = false }, { $0.facts.keepsDock = false }] as [(Held) -> Void] {
            let held = Held()
            change(held)
            held.hold.hear(openByClick: ["a"])
            #expect(!held.hold.isHolding && held.hold.hidesNames && held.system.delays.count == 3)
            for _ in 0..<3 { held.system.fireNext() }
            #expect(held.system.tellings == 3)
            held.isPointerNear = false
            held.system.fireTimer()
            held.hold.tick()
            #expect(held.system.tellings == 3, "Not kept")
            held.hold.hear(openByClick: [])
            #expect(!held.system.told.contains(.left(7)))
        }
    }

    // MARK: Both ways at once

    @Test func thePopupHereClosesWithAnotherGroupOpenByAClick() {
        let held = Held()
        held.isPointerNear = false
        held.open()
        held.hold.hear(openByClick: ["a"])
        held.system.forget()
        // Each of the two tells by itself.
        held.hold.tick()
        held.system.fireTimer()
        #expect(held.system.tellings == 2)
        held.system.forget()
        held.close()
        #expect(held.hold.isHolding && held.system.inForce == both && held.system.told.isEmpty)
        held.hold.hear(openByClick: [])
        #expect(!held.hold.isHolding && held.system.told == [.change(names), .left(7)])
    }

    @Test func aGroupOpenByAClickClosesWithThePopupHereStillOpen() {
        let held = Held()
        held.isPointerNear = false
        held.hold.hear(openByClick: ["a"])
        held.system.fireTimer()
        held.open()
        held.system.forget()
        held.hold.hear(openByClick: [])
        #expect(held.hold.isHolding && !held.system.hasTimer && held.system.told.isEmpty)
        held.close()
        #expect(!held.hold.isHolding && held.system.told == [.change(names), .left(7)])
    }

    // MARK: The setting

    @Test func turnedOffTheDockIsLetGoOfAtOnce() {
        let held = Held()
        held.open()
        held.system.forget()
        held.facts.keepsDock = false
        held.hold.update()
        #expect(!held.hold.isHolding && held.system.told == [.change(names)], "With the pointer at the Dock")

        held.facts.keepsDock = true
        held.isPointerNear = false
        held.hold.tick()
        held.system.forget()
        held.facts.keepsDock = false
        held.hold.update()
        #expect(!held.hold.isHolding && held.system.told == [.change(names), .left(7)], "With the pointer away")
    }

    @Test func turnedOffNothingStaysInForceWithoutPlaces() {
        let held = Held()
        held.isPointerNear = false
        held.open()
        held.system.forget()
        held.facts.keepsDock = false
        (held.facts.bar, held.facts.place) = (nil, nil)
        held.hold.update()
        #expect(!held.hold.isHolding && held.system.told == [.change(nil), .left(7)])
        // Nobody is there to be told.
        let other = Held()
        other.isPointerNear = false
        other.open()
        other.system.forget()
        (other.facts.keepsDock, other.facts.dock) = (false, nil)
        other.hold.update()
        #expect(other.system.told == [.change(nil)])
    }

    // MARK: Docks

    @Test func aDockThatDoesNotHideIsNotHeld() {
        let held = Held()
        held.facts.hides = false
        held.isPointerNear = false
        held.open()
        #expect(!held.hold.isHolding && held.system.inForce == names && held.system.told.isEmpty)
    }

    /// It would grow at its end, where it is told that the pointer is.
    @Test func aDockThatMagnifiesIsHeldButShowsTheNames() {
        let held = Held()
        held.facts.isMagnified = true
        held.hold.update()
        #expect(held.system.inForce == nil && !held.hold.hidesNames && held.system.keepsNamesAway == false)
        let asked = held.system.asked.count
        held.open()
        held.hold.hear(openByClick: ["a"])
        #expect(held.hold.isHolding && held.system.inForce == band && held.system.keepsNamesAway == false)
        #expect(held.system.asked.count == asked, "Nothing to be ready for but the hold itself")
        #expect(held.system.delays.isEmpty && held.system.tellings == 0, "The pointer is on the group")
        held.isPointerNear = false
        held.system.fireTimer()
        #expect(held.system.tellings == 1)
    }

    @Test func withoutThePermissionTheDockIsLeftAlone() {
        let held = Held()
        held.facts.isAllowed = false
        held.isPointerNear = false
        held.hold.update()
        held.system.forget()
        let asked = held.system.asked.count
        held.open()
        held.hold.hear(openByClick: ["a"])
        held.system.fireTimer()
        held.close()
        #expect(held.system.told.isEmpty && held.system.inForce == nil && !held.hold.isHolding)
        #expect(held.system.delays.isEmpty && held.system.asked.count == asked && held.system.keepsNamesAway == false)
    }

    /// The permission is there, and the system still does not let the pointer's events be changed.
    @Test func withoutTheEventsTheDockIsStillTold() {
        let held = Held()
        held.system.allowsChanges = false
        held.hold.update()
        #expect(!held.hold.hidesNames && held.system.keepsNamesAway == false)
        held.isPointerNear = false
        held.open()
        #expect(held.system.inForce == nil && held.hold.isHolding && held.system.tellings == 1)
        held.close()
        #expect(held.system.told.last == .left(7))
    }

    /// What can be done is one thing, for the groups' own apps to know, and whether it is done now another.
    @Test func withGroupsOpeningOnAClickTheirNamesShowUntilThen() {
        let held = Held()
        held.facts.opensOnHover = false
        held.hold.update()
        #expect(held.system.keepsNamesAway == true && !held.hold.hidesNames && held.system.inForce == nil)
        held.hold.hear(openByClick: ["a"])
        #expect(held.system.keepsNamesAway == true && held.hold.hidesNames && held.system.inForce == both)
        held.hold.hear(openByClick: [])
        #expect(held.system.keepsNamesAway == true && !held.hold.hidesNames && held.system.inForce == nil)
        held.groups = []
        held.hold.update()
        #expect(held.system.keepsNamesAway == false, "No group in the Dock")
    }

    /// While the Dock is held, it does not hear the pointer leave. So where the pointer is counts as of after that.
    @Test func aPointerThatLeavesAsTheDockIsLetGoOfIsToldOf() {
        let held = Held()
        held.open()
        held.isPointerNear = false
        held.hold.tick()
        held.isPointerNear = true
        held.system.forget()
        held.system.whileChanging = { [unowned held] in held.isPointerNear = false }
        held.close()
        #expect(held.system.told == [.change(names), .left(7)])
    }

    /// The way to the Dock can go between being asked for and being used.
    @Test func namesThatCouldNotBeKeptAwayCountAsShowing() {
        let held = Held()
        held.system.takesChanges = false
        held.hold.update()
        #expect(!held.hold.hidesNames && held.system.inForce == nil)
        held.hold.hear(openByClick: ["a"])
        #expect(held.system.delays.isEmpty, "Nothing to take away")
        held.system.takesChanges = true
        held.hold.update()
        #expect(held.hold.hidesNames && held.system.inForce == both)
    }
}
