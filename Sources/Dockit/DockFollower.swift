import AppKit
import ApplicationServices
import DockPopup

/// Tells where the Dock is while it slides in or out, and carries along what has to slide with it.
///
/// The Dock moves itself step by step, some hundred times a second, and says where its row of items is
/// at each step, a moment before that is seen on the screen. So it is asked, again and again, for as long as
/// it may be moving, and what slides with it is put where the Dock says it is. That is done on a thread of its own:
/// the Dock moves on whenever this app is busy. It needs the permission under Accessibility. Working the place
/// out from the time since the Dock set off does not do: when it set off is only known to within a picture or so,
/// which at the Dock's speed is a good part of a corner.
final class DockFollower: @unchecked Sendable {
    /// What the Dock's way depends on: the Dock's process, the side it is at, how far its row reaches
    /// in from the screen's edge, the screen's size, and whether items grow under the pointer.
    struct Way: Equatable {
        var dock: pid_t
        var side: DockEdge.Side
        var thickness: CGFloat
        var screen: CGSize
        var isMagnified: Bool

        /// From its place to where none of it is on the screen. The row is this far from the screen's edge.
        var length: CGFloat { Self.length(thickness: thickness) }
        static func length(thickness: CGFloat) -> CGFloat { thickness + 10 }

        /// Where the row is across the Dock once it has arrived, as the Dock counts: from the top left of the screen.
        var rest: CGFloat {
            switch side {
            case .bottom: screen.height - length
            case .left: length - thickness
            case .right: screen.width - length
            }
        }

        /// How far a row at `place` is from there, towards the screen's edge.
        func distance(of place: CGPoint, from rest: CGFloat) -> CGFloat {
            switch side {
            case .bottom: place.y - rest
            case .left: rest - place.x
            case .right: place.x - rest
            }
        }
    }

    private let lock = NSLock()
    private let wake = DispatchSemaphore(value: 0)
    private var isAsleep = false
    private var hasThread = false
    private var way: Way?
    private var attendedUntil = -Double.infinity
    /// Where the row was found to be at rest, which goes before what `Way` works out.
    private var rest: CGFloat?
    /// How far the Dock is from its place, when that was last asked, and how fast it was going, in points a second.
    private var found: (away: CGFloat, at: TimeInterval, speed: CGFloat)?
    /// What slides with the Dock: the cover of a Dock in blocks, and the thin lines.
    private var riders: [(layer: CALayer, home: CGPoint, side: DockEdge.Side)] = []

    /// How much further than the Dock anything that slides with it may reach.
    private static let spare: CGFloat = 10

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Has the Dock followed for the next moments. To be said again and again for as long as it may move.
    func attend(_ way: Way, for time: TimeInterval = 0.3) {
        lock.lock()
        if way != self.way { (self.way, rest, found) = (way, nil, nil) }
        attendedUntil = Self.now + time
        let wakes = isAsleep
        isAsleep = false
        let starts = !hasThread
        hasThread = true
        lock.unlock()
        if wakes { wake.signal() }
        guard starts else { return }
        let thread = Thread { [self] in run() }
        thread.name = "local.docksorter.app.follower"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// How far the Dock is from its place, in points: 0 once it has arrived, up to `Way.length` when it is away.
    /// `ahead` is for what is only seen that much later than the Dock at this place. Nil while the Dock is not followed.
    func away(ahead: TimeInterval = 0) -> CGFloat? {
        lock.lock()
        defer { lock.unlock() }
        return fresh(ahead: ahead)
    }

    private func fresh(ahead: TimeInterval = 0) -> CGFloat? {
        guard let found, let way, Self.now - found.at < 0.06 else { return nil }
        return min(max(found.away + found.speed * ahead, 0), way.length)
    }

    /// Has `layer` slide with the Dock from now on: at `home` once the Dock has arrived, and as far from there
    /// as the Dock is from its place. While the Dock is not followed, it is put `otherwise` from home.
    func carry(_ layer: CALayer, home: CGPoint, side: DockEdge.Side, otherwise: CGFloat) {
        lock.lock()
        defer { lock.unlock() }
        riders.removeAll { $0.layer === layer }
        riders.append((layer, home, side))
        put(fresh() ?? otherwise, only: layer)
    }

    func drop(_ layer: CALayer) {
        lock.lock()
        riders.removeAll { $0.layer === layer }
        lock.unlock()
    }

    /// With the lock held. All that slides with the Dock, or `only` one of them.
    private func put(_ away: CGFloat, only: CALayer? = nil) {
        // With none of the Dock on the screen, nothing of what slides with it is, which may reach further in than the Dock.
        let away = way.map { away >= $0.length ? away + Self.spare : away } ?? away
        var hasMoved = false
        for rider in riders where only == nil || rider.layer === only {
            let outwards = rider.side.outwards
            let place = CGPoint(x: rider.home.x + outwards.dx * away, y: rider.home.y + outwards.dy * away)
            guard rider.layer.position != place else { continue }
            if !hasMoved { CATransaction.begin() }
            hasMoved = true
            CATransaction.setDisableActions(true)
            rider.layer.position = place
        }
        guard hasMoved else { return }
        CATransaction.commit()
        // Not at the end of some turn of a run loop, which this thread does not have.
        if !Thread.isMainThread { CATransaction.flush() }
    }

    private func run() {
        var list: AXUIElement?
        var listOf: pid_t = 0
        var soughtAt = -Double.infinity
        // The row's place as the Dock gave it, since when it has been that, and the place before with its time.
        var last: (place: CGFloat, since: TimeInterval)?
        var before: (away: CGFloat, at: TimeInterval)?
        var changedAt = -Double.infinity
        while true {
            lock.lock()
            let now = Self.now
            guard let way, now < attendedUntil else {
                isAsleep = true
                lock.unlock()
                wake.wait()
                (last, before) = (nil, nil)
                continue
            }
            lock.unlock()
            if list == nil || listOf != way.dock {
                // A Dock that is starting again has nothing to say yet.
                guard now - soughtAt > 0.5 else {
                    usleep(20000)
                    continue
                }
                soughtAt = now
                let app = AXUIElementCreateApplication(way.dock)
                AXUIElementSetMessagingTimeout(app, 0.1)
                var children: CFTypeRef?
                AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children)
                (list, listOf) = ((children as? [AXUIElement])?.first, way.dock)
                continue
            }
            var value: CFTypeRef?
            var place = CGPoint.zero
            guard let row = list, AXUIElementCopyAttributeValue(row, kAXPositionAttribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetValue(value as! AXValue, .cgPoint, &place) else {
                list = nil
                lock.lock()
                found = nil
                lock.unlock()
                continue
            }
            let read = Self.now
            let across = way.side == .bottom ? place.y : place.x
            if across != last?.place {
                last = (across, read)
                changedAt = read
            }
            lock.lock()
            // Still the same Dock at the same side as was asked about.
            guard way == self.way else {
                lock.unlock()
                continue
            }
            // Where it comes to rest is where it has been for a while, close to where that was expected.
            // Not with items that grow under the pointer, which may take the row with them.
            if !way.isMagnified, let last, read - last.since > 0.3, abs(way.distance(of: place, from: way.rest)) <= 12 {
                rest = across
            }
            let distance = way.distance(of: place, from: rest ?? way.rest)
            // A Dock on another screen, or one that has been moved to another side just now.
            if distance < -12 || distance > way.length + 12 {
                found = nil
            } else {
                let away = min(max(distance, 0), way.length)
                var speed = found?.speed ?? 0
                if away != found?.away {
                    speed = before.map { read - $0.at < 0.03 ? (away - $0.away) / (read - $0.at) : 0 } ?? 0
                    before = (away, read)
                    put(away)
                } else if read - changedAt > 0.03 {
                    speed = 0
                }
                found = (away, read, speed)
            }
            lock.unlock()
            // Its steps are some 9 thousandths of a second apart. Asked often enough to be right behind each,
            // while it moves, and otherwise often enough to see the first one.
            usleep(read - changedAt < 0.08 ? 400 : 4000)
        }
    }
}
