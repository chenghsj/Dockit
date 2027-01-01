import Foundation

/// The side of the screen the Dock is at, by the names the Dock itself has for them.
public enum DockSide: String, Codable, Sendable, CaseIterable {
    case left, bottom, right
}

/// Where the Dock is, how it hides and comes back, and whether it marks open apps.
/// Nil values leave the choice to macOS.
public struct DockTiming: Codable, Equatable, Sendable {
    public static let systemDelay = 0.2
    /// Measured: a Dock without a setting slides as one that is set to 1 does, and one set to 0.5 twice as fast.
    public static let systemDuration = 1.0

    public var hides: Bool
    /// Seconds the pointer waits at the edge before the Dock appears.
    public var delay: Double?
    /// Length of the sliding animation, as the Dock counts it: see `DockSlide.share`. Zero turns it off.
    public var duration: Double?
    /// The dots under open apps. Nil in backups from before this was kept.
    public var showsIndicators: Bool?
    /// Nil in backups from before this was kept, which leave the Dock where it is.
    public var side: DockSide?

    public init(
        hides: Bool = false, delay: Double? = nil, duration: Double? = nil, showsIndicators: Bool? = nil,
        side: DockSide? = nil
    ) {
        self.side = side
        self.showsIndicators = showsIndicators
        self.hides = hides
        self.delay = delay
        self.duration = duration
    }

    /// These choices for a Dock that was `old` when they were made and is `new` by now: what was chosen stays,
    /// and everything else is as the Dock has it.
    public func rebased(from old: DockTiming, onto new: DockTiming) -> DockTiming {
        func one<Value: Equatable>(_ path: KeyPath<DockTiming, Value>) -> Value {
            self[keyPath: path] == old[keyPath: path] ? new[keyPath: path] : self[keyPath: path]
        }
        return DockTiming(
            hides: one(\.hides), delay: one(\.delay), duration: one(\.duration), showsIndicators: one(\.showsIndicators),
            side: one(\.side)
        )
    }
}

/// How a Dock that hides itself slides in and out, as measured on the screen at 60 pictures a second,
/// with the Dock's own setting for its length. Only the Dock itself tells where it is while it slides,
/// and only with the permission under Accessibility. Without that, what goes with it has to work its place out
/// from the time, which is only close: when the Dock set off is not known well enough for more.
public enum DockSlide {
    /// The slide takes this much of the Dock's setting for it: 0.2 seconds with the setting it comes with.
    public static let share = 0.2
    /// The Dock sets off this long after its windows come to the screen, and after the pointer leaves it.
    public static let delay = 0.047
    /// What this app draws for a moment is seen about this much later.
    public static let drawingTime = 0.028
    /// How it gets there: a steady start that slows down as it arrives. A curve with these two control points
    /// is within a point of the Dock all the way.
    public static let curve = (0.33, 0.1, 0.58, 0.9)

    /// How long after it came to the screen, or was left by the pointer, the Dock is at rest for certain.
    public static func restsAfter(duration: TimeInterval) -> TimeInterval { delay + duration * share + 0.25 }

    /// How much of the Dock is still beyond the screen's edge, from 1 to 0, `time` after it came to the screen.
    /// `duration` is the Dock's setting.
    public static func away(arrivingFor time: TimeInterval, duration: TimeInterval) -> Double {
        1 - done(time, duration)
    }

    /// How much of the Dock is beyond the screen's edge already, from 0 to 1, `time` after the pointer left it.
    /// It leaves as it came, the other way round.
    public static func away(leavingFor time: TimeInterval, duration: TimeInterval) -> Double {
        let length = duration * share
        guard length > 0 else { return 1 }
        return 1 - eased(1 - min(max((time - delay) / length, 0), 1))
    }

    private static func done(_ time: TimeInterval, _ duration: TimeInterval) -> Double {
        let length = duration * share
        guard length > 0 else { return 1 }
        return eased(min(max((time - delay) / length, 0), 1))
    }

    /// The share of the way after `share` of the time.
    static func eased(_ share: Double) -> Double {
        guard share > 0 else { return 0 }
        guard share < 1 else { return 1 }
        func along(_ t: Double, _ first: Double, _ second: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * first + 3 * (1 - t) * t * t * second + t * t * t
        }
        // The curve gives time and way for a third value, which is looked for by halving.
        var (low, high) = (0.0, 1.0)
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if along(middle, curve.0, curve.2) < share { low = middle } else { high = middle }
        }
        return along((low + high) / 2, curve.1, curve.3)
    }
}
