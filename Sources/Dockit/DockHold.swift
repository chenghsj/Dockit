import AppKit
import DockPopup

/// Keeps an open group from being disturbed by the Dock's own habits: the Dock would slide away as the pointer goes
/// to the popup, and show the group's name where the popup is. Works out what the Dock is to hear of the pointer
/// from which groups are open and where things are, and has it hear that.
/// All of it needs the permission under Accessibility. Without that, nothing is done.
///
/// It goes by the places as `DockWatcher` last read them, so those are read first.
@MainActor
final class DockHold {
    /// What it goes by, as of one moment.
    struct Facts {
        /// Whether the user has an open group keep the Dock, and whether groups open under the pointer.
        var keepsDock: Bool
        var opensOnHover: Bool
        /// Whether this app shows a group's popup itself. Of the groups' own apps it is told by `hear`.
        var isOpenHere: Bool
        /// Whether the system lets the Dock be told of the pointer.
        var isAllowed: Bool
        /// The Dock's process. Nil while the Dock starts again.
        var dock: pid_t?
        var hides: Bool
        var isMagnified: Bool
        /// The bar out to the screen's edge, in the coordinates of the screen. The Dock counts the pointer as gone
        /// right beside it. Nil while that is not known.
        var bar: CGRect?
        /// A place at the Dock's edge without an item under it, in the coordinates of `CGEvent`.
        var place: CGPoint?
        /// Whether the pointer is at the Dock, and where the groups are. Only asked when it has to be.
        var isPointerNear: () -> Bool
        var groups: () -> [CGRect]
    }

    /// What is remembered from one step to the next.
    struct Memory: Equatable {
        /// Whether groups' own apps show their popups now, after a click.
        var isOpenByClick = false
        /// Whether the Dock was told that the pointer is still at its edge, and so has to be told once it is not.
        var hasTold = false
    }

    /// What one look at the facts comes to.
    struct Step: Equatable {
        /// What is changed of what the Dock hears from now on. Nil while it hears of the pointer directly.
        var changes: DockShield.Changes?
        /// Whether the names of groups can be kept from showing, also while they are not.
        var keepsNamesAway = false
        /// The Dock that is to hear that the pointer has left it, unless the pointer is at it by then.
        var left: pid_t?

        var isHolding: Bool { changes?.band != nil }
        var hidesNames: Bool { changes?.items.isEmpty == false }
    }

    private let system: any HoldSystem
    private let facts: () -> Facts
    private var memory = Memory()

    /// Whether an open group keeps the Dock on the screen, with the pointer elsewhere.
    private(set) var isHolding = false
    /// Whether the names of groups are kept from showing now, so that a popup needs no room for them.
    private(set) var hidesNames = false

    init(system: any HoldSystem = DockHearing(), facts: @escaping () -> Facts) {
        self.system = system
        self.facts = facts
    }

    /// Brings what the Dock hears of the pointer in line with where the groups are and whether one is open.
    func update() { update(facts()) }

    /// The same for each moment that a group is open here, and says to the Dock again that the pointer is there.
    func tick() {
        let facts = facts()
        update(facts)
        stay(facts)
    }

    /// The groups whose own apps show their popups now, with every word that comes of one of them.
    func hear(openByClick groups: Set<String>) {
        memory.isOpenByClick = !groups.isEmpty
        let facts = facts()
        update(facts)
        // The group's own app may not tell the Dock anything, so the Dock is kept from here.
        system.tick(nil)
        guard memory.isOpenByClick else { return }
        // Only that, and no `update`: while the Dock gives no answer for a moment, that would let go of it.
        system.tick { [weak self] in
            guard let self else { return }
            stay(self.facts())
        }
        // The pointer is at rest on the group, with the name showing. The Dock only takes the name away
        // when it hears of the pointer again. That is so for any Dock, also for one that is not kept.
        guard hidesNames, let dock = facts.dock, let place = facts.place else { return }
        for delay in [0, 0.08, 0.2] {
            system.after(delay) { [weak self] in
                guard let self, memory.isOpenByClick else { return }
                system.tell(dock, thePointerIsAt: place)
            }
        }
    }

    private func update(_ facts: Facts) {
        let step = Self.step(facts, &memory, isReady: system.isReady)
        let isChanged = system.change(step.changes)
        // The names only count as away when they really are: the way to the Dock can go between two looks at it.
        (isHolding, hidesNames) = (step.isHolding, step.hidesNames && isChanged)
        // The groups' own apps read this, to know whether their popup has to leave room for the name.
        system.say(keepsNamesAway: step.keepsNamesAway)
        // After the change: while the Dock is held, it does not get to hear of this. The pointer is looked for
        // after it as well. With the pointer really in the Dock, the Dock sees it leave by itself, but only
        // once it is let go of.
        if let dock = step.left, !facts.isPointerNear() { system.tellThePointerLeft(dock) }
    }

    private func stay(_ facts: Facts) {
        guard let (dock, place) = Self.stay(facts, &memory) else { return }
        system.tell(dock, thePointerIsAt: place)
    }

    // MARK: Deciding

    /// `isReady` is whether what this Dock hears can be changed. Asking sets up the way to do that, so it is
    /// only asked for a Dock whose names could be kept away.
    static func step(_ facts: Facts, _ memory: inout Memory, isReady: (pid_t) -> Bool) -> Step {
        var step = Step()
        let isWanted = isWanted(facts, memory)
        if facts.isAllowed, let dock = facts.dock, let place = facts.place {
            var changes = DockShield.Changes(dock: dock, place: place)
            // Without a place for each group there is nothing to go by, as with a Dock that magnifies
            // while the permission is missing.
            // A Dock that magnifies takes the place it is told for the pointer, and would grow at its end instead.
            let groups = facts.isMagnified ? [] : facts.groups()
            step.keepsNamesAway = !groups.isEmpty && isReady(dock)
            // With groups opening under the pointer, always: the name would show for a moment each time the pointer
            // comes to a group, right where the popup comes. With groups opening on a click, the name shows as for
            // any other item, until the click opens the group.
            if step.keepsNamesAway, facts.opensOnHover || memory.isOpenByClick { changes.items = groups }
            // While a group is open, a Dock that hides itself does not hear that the pointer has left it.
            // Told so, it would start to slide away before it could be told otherwise.
            // From now, and not only once the pointer has left: the lines in the Dock would go for a moment.
            if isWanted, facts.hides { changes.band = facts.bar }
            if !changes.isEmpty { step.changes = changes }
        }
        // Only once no group is open any more, or the Dock is not to be kept: not when the Dock gives no answer.
        if !isWanted, memory.hasTold {
            memory.hasTold = false
            step.left = facts.dock
        }
        return step
    }

    /// The Dock is also told, again and again, that the pointer is still at its edge, until the popup closes.
    /// Only while the pointer is really away from the Dock.
    static func stay(_ facts: Facts, _ memory: inout Memory) -> (dock: pid_t, place: CGPoint)? {
        guard isWanted(facts, memory), facts.isAllowed, facts.hides, !facts.isPointerNear(),
              let dock = facts.dock, let place = facts.place else { return nil }
        memory.hasTold = true
        return (dock, place)
    }

    /// Whether a group shows its apps now, opened from here or by a click on it, and the Dock is to stay for it.
    private static func isWanted(_ facts: Facts, _ memory: Memory) -> Bool {
        facts.keepsDock && (facts.isOpenHere || memory.isOpenByClick)
    }
}

/// What `DockHold` acts on: the Dock itself, or a stand-in for it in tests, where also the time is a stand-in.
@MainActor
protocol HoldSystem: AnyObject {
    /// Whether what the Dock hears of the pointer can be changed, without changing anything yet.
    func isReady(for dock: pid_t) -> Bool
    /// Changes what the Dock hears of the pointer, or no longer does. Whether anything is changed after it.
    @discardableResult func change(_ changes: DockShield.Changes?) -> Bool
    func tell(_ dock: pid_t, thePointerIsAt place: CGPoint)
    func tellThePointerLeft(_ dock: pid_t)
    /// Tells the groups' own apps whether the names of groups can be kept from showing.
    func say(keepsNamesAway: Bool)
    /// Does this again and again from now, in place of what it did before, or nothing any more.
    func tick(_ act: (@MainActor () -> Void)?)
    func after(_ delay: TimeInterval, _ act: @escaping @MainActor () -> Void)
}

/// The real Dock.
@MainActor
final class DockHearing: HoldSystem {
    private let shield = DockShield()
    private var timer: Timer?

    func isReady(for dock: pid_t) -> Bool { shield.isReady(for: dock) }

    func change(_ changes: DockShield.Changes?) -> Bool { shield.change(changes) }

    func tell(_ dock: pid_t, thePointerIsAt place: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: place, mouseButton: .left)?.postToPid(dock)
    }

    func tellThePointerLeft(_ dock: pid_t) {
        NSEvent.enterExitEvent(
            with: .mouseExited, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        )?.cgEvent?.postToPid(dock)
    }

    func say(keepsNamesAway: Bool) { ShownPopups.say(keepsNamesAway: keepsNamesAway) }

    func tick(_ act: (@MainActor () -> Void)?) {
        timer?.invalidate()
        timer = nil
        guard let act else { return }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { _ in
            MainActor.assumeIsolated { act() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func after(_ delay: TimeInterval, _ act: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { act() }
    }
}
