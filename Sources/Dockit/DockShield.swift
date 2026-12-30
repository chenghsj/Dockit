import AppKit

/// Keeps the Dock from showing the names of some of its items, by changing what it hears of the pointer.
///
/// The Dock shows an item's name for as long as it hears that the pointer is on the item, and has no setting
/// against that. A group opens under the pointer and shows what is in it, so its own name says nothing more
/// and would lie between the group and its popup. So the pointer's movements over groups are passed on
/// to the Dock as if they were at the Dock's edge beside the items.
/// Clicks are left as they are, as is everything outside those items.
///
/// The same way keeps the Dock from sliding away while a group is open: see `Changes`. When to do either is for
/// `DockHold` to say.
///
/// The Dock hears of the pointer through here, so nothing here may keep it waiting: the changes are made
/// on a thread of their own, never behind work on the main thread, and only while there is something to change.
/// Otherwise the Dock hears of the pointer directly.
@MainActor
final class DockShield {
    nonisolated fileprivate static let exited: UInt32 = 9

    /// What is changed of what the Dock hears.
    struct Changes: Equatable {
        var dock: pid_t
        /// Where the Dock hears that the pointer is, when it is not to hear where it really is: a place at the Dock's
        /// edge without an item, in the coordinates of `CGEvent`.
        var place: CGPoint
        /// The items that the Dock does not hear the pointer is on, in the coordinates of the screen, from its bottom left.
        var items: [CGRect] = []
        /// The Dock's part of the screen, in the same coordinates, which a Dock that hides itself does not hear that
        /// the pointer has left, so that it does not start to slide away. Nil while the Dock may go as it likes.
        var band: CGRect?

        var isEmpty: Bool { items.isEmpty && band == nil }
    }

    /// What the thread that changes the events goes by.
    final class Rules: @unchecked Sendable {
        private let lock = NSLock()
        private var areas: [CGRect] = []
        private var band: CGRect?
        private var place = CGPoint.zero

        func set(areas: [CGRect], band: CGRect?, place: CGPoint) {
            lock.withLock { (self.areas, self.band, self.place) = (areas, band, place) }
        }

        /// Whether the Dock gets to hear of the event, which may be changed first.
        func passes(_ event: CGEvent, of type: CGEventType) -> Bool {
            lock.withLock {
                if type.rawValue == DockShield.exited { return band == nil }
                guard type == .mouseMoved else { return true }
                let location = event.location
                let isAway = band.map { !$0.contains(location) } ?? false
                if isAway || areas.contains(where: { $0.contains(location) }) { event.location = place }
                return true
            }
        }
    }

    /// Runs on the thread of its own. Written where it is used, it would belong to the main thread like the rest
    /// of this class, and Swift ends the app when such code runs on another one.
    nonisolated static let hear: CGEventTapCallBack = { _, type, event, rules in
        guard let rules else { return Unmanaged.passUnretained(event) }
        let passes = Unmanaged<Rules>.fromOpaque(rules).takeUnretainedValue().passes(event, of: type)
        return passes ? Unmanaged.passUnretained(event) : nil
    }

    private let rules = Rules()
    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    private var pid: pid_t = 0
    /// Whether anything is changed now.
    private var isNeeded = false

    /// Has the Dock hear of the pointer with these changes, or directly. Also directly when the system does not allow
    /// changes, which it only does with the permission under Accessibility. Whether anything is changed after it.
    @discardableResult
    func change(_ changes: Changes?) -> Bool {
        if let changes, !changes.isEmpty, let screen = NSScreen.screens.first?.frame, listen(to: changes.dock) {
            func heard(_ rect: CGRect) -> CGRect {
                CGRect(x: rect.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
            }
            rules.set(areas: changes.items.map(heard), band: changes.band.map(heard), place: changes.place)
            isNeeded = true
        } else if isNeeded {
            rules.set(areas: [], band: nil, place: .zero)
            isNeeded = false
        }
        listenWhileNeeded()
        return isNeeded
    }

    /// Whether the Dock's hearing of the pointer can be changed, without changing anything yet.
    func isReady(for dock: pid_t) -> Bool { listen(to: dock) }

    /// The system also turns it off by itself when an answer once takes too long, so this is seen to every time.
    private func listenWhileNeeded() {
        guard let tap else { return }
        if CGEvent.tapIsEnabled(tap: tap) != isNeeded { CGEvent.tapEnable(tap: tap, enable: isNeeded) }
    }

    /// Sets up the way in, which stays closed until there is something to change.
    private func listen(to dock: pid_t) -> Bool {
        if let tap, pid == dock, CFMachPortIsValid(tap) { return true }
        remove()
        // 9 is the pointer leaving one of the Dock's areas. `CGEventType` has no name for it.
        let events = CGEventMask(1 << CGEventType.mouseMoved.rawValue) | CGEventMask(1 << DockShield.exited)
        guard let tap = CGEvent.tapCreateForPid(
            pid: dock, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: events,
            callback: Self.hear,
            userInfo: Unmanaged.passUnretained(rules).toOpaque()
        ) else { return false }
        CGEvent.tapEnable(tap: tap, enable: false)
        nonisolated(unsafe) let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        let started = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var loop: CFRunLoop?
        let thread = Thread {
            loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            started.signal()
            CFRunLoopRun()
        }
        thread.name = "Dock pointer"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
        (self.tap, self.loop, pid) = (tap, loop, dock)
        return true
    }

    private func remove() {
        if let tap { CFMachPortInvalidate(tap) }
        if let loop { CFRunLoopStop(loop) }
        (tap, loop, pid) = (nil, nil, 0)
    }
}
