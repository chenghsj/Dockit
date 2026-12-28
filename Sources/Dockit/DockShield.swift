import AppKit

/// Keeps the Dock from showing the names of some of its items, by changing what it hears of the pointer.
///
/// The Dock shows an item's name for as long as it hears that the pointer is on the item, and has no setting
/// against that. A group opens under the pointer and shows what is in it, so its own name says nothing more
/// and would lie between the group and its popup. So the pointer's movements over groups are passed on
/// to the Dock as if they were at the Dock's edge beside the items.
/// Clicks are left as they are, as is everything outside those items.
///
/// The same way keeps the Dock from sliding away while a group is open: see `hold`.
///
/// The Dock hears of the pointer through here, so nothing here may keep it waiting: the changes are made
/// on a thread of their own, never behind work on the main thread, and only while there is something to change.
/// Otherwise the Dock hears of the pointer directly.
@MainActor
final class DockShield {
    nonisolated fileprivate static let exited: UInt32 = 9

    /// What the thread that changes the events goes by.
    final class Rules: @unchecked Sendable {
        private let lock = NSLock()
        private var areas: [CGRect] = []
        private var band: CGRect?
        private var place = CGPoint.zero

        func set(areas: [CGRect]? = nil, band: CGRect?? = nil, place: CGPoint? = nil) {
            lock.withLock {
                if let areas { self.areas = areas }
                if let band { self.band = band }
                if let place { self.place = place }
            }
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
    /// The items, in the coordinates of `CGEvent`. Empty while nothing is kept from the Dock.
    private var areas: [CGRect] = [] { didSet { rules.set(areas: areas) } }
    /// The Dock's part of the screen, in the coordinates of `CGEvent`. Nil while the Dock may go as it likes.
    private var band: CGRect? { didSet { rules.set(band: .some(band)) } }

    /// Whether the Dock is hearing changed movements now.
    var isActive: Bool { !areas.isEmpty }

    /// `items` are in the coordinates of the screen, from its bottom left. False when the system does not allow it,
    /// which it only does with the permission under Accessibility.
    @discardableResult
    func cover(_ items: [CGRect], restingAt place: CGPoint, dock: pid_t) -> Bool {
        guard !items.isEmpty, let screen = NSScreen.screens.first?.frame, listen(to: dock) else {
            uncover()
            return false
        }
        rules.set(place: place)
        let areas = items.map { CGRect(x: $0.minX, y: screen.maxY - $0.maxY, width: $0.width, height: $0.height) }
        if areas != self.areas { self.areas = areas }
        listenWhileNeeded()
        return true
    }

    func uncover() {
        if !areas.isEmpty { areas = [] }
        listenWhileNeeded()
    }

    /// Keeps a Dock that hides itself from hearing that the pointer has left it, so that it does not start
    /// to slide away while a group is open. `band` is the Dock's part of the screen, from its bottom left.
    func hold(in band: CGRect, restingAt place: CGPoint, dock: pid_t) {
        guard let screen = NSScreen.screens.first?.frame, listen(to: dock) else { return letGo() }
        rules.set(place: place)
        let band = CGRect(x: band.minX, y: screen.maxY - band.maxY, width: band.width, height: band.height)
        if band != self.band { self.band = band }
        listenWhileNeeded()
    }

    func letGo() {
        if band != nil { band = nil }
        listenWhileNeeded()
    }

    /// Whether the Dock's hearing of the pointer can be changed, without changing anything yet.
    func isReady(for dock: pid_t) -> Bool { listen(to: dock) }

    /// The system also turns it off by itself when an answer once takes too long, so this is seen to every time.
    private func listenWhileNeeded() {
        guard let tap else { return }
        let isNeeded = !areas.isEmpty || band != nil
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
