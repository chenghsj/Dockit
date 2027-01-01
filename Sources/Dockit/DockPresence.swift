import CoreGraphics
import DockitCore
import Foundation

/// Whether the Dock is on the screen, and how much of it. A Dock that hides itself slides in and out and gives
/// no sign of leaving, so this is worked out from one look at it to the next. It is told what was seen and when,
/// and looks at nothing itself.
///
/// `DockLines` asks with each of its looks, and `DockHover` only for the places once the Dock has settled.
struct DockPresence {
    /// What is known of the Dock when it is asked whether it is on the screen.
    struct Sight {
        /// When it is asked.
        var time: TimeInterval
        /// Whether the Dock hides itself.
        var hides: Bool
        /// Whether the pointer, an open group or the system itself keeps it on the screen, see `DockAlone`.
        var isKept: Bool
        /// Whether an open group or the system keeps it there, or the pointer has called it at the screen's edge and it has
        /// not had the time to come yet. A pointer that only rests near the edge has not called it.
        var isCalled: Bool
        /// Whether it may come at any moment: the pointer is near it, or on its way there.
        var isExpected: Bool
        /// Where things are in it, when that is known.
        var geometry: DockGeometry?
        /// The Dock's setting for how long it takes to slide in or out.
        var slideTime: TimeInterval
        /// Whether its window is on the screen, and when that was answered. Asking takes a while, so it is only
        /// asked when it has to be.
        var isOnScreen: () -> (answer: Bool, at: TimeInterval)
    }

    /// What one look at the Dock tells about its slide.
    struct Look {
        /// Where things are while the Dock is on the screen. Nil while it is leaving or away.
        var shown: DockGeometry?
        /// Where things were when it was last on the screen, for as long as it is leaving.
        var leaving: DockGeometry?
        /// How much of it is beyond the screen's edge, from 0 to 1.
        var away: Double
        /// Whether it is to be followed now, as it may set off or is on its way.
        var isToFollow: Bool
        /// Whether the pointer, an open group or the system kept the Dock there, as this look had it. Whoever goes by the look
        /// is to go by this and not ask again: a pointer that leaves in between would have the Dock on the screen
        /// and nobody waiting for it to go.
        var isKept: Bool
        /// Where things will be once the Dock has come, while it is away and expected. It may come at
        /// any moment, and is at its place within a picture or two when it is set to slide fast, or not at all.
        /// What slides with it has to be ready by then, out of sight: put on the screen once the Dock is seen
        /// there, it is late by as much.
        var awaited: DockGeometry?

        var isLeaving: Bool { leaving != nil }
        /// Where things are for as long as any of the Dock is on the screen.
        var places: DockGeometry? { shown ?? leaving }
        /// The same and also before it comes, for what slides with it.
        var carried: DockGeometry? { places ?? awaited }
        /// `away` for that: all of it while the Dock is yet to come.
        var carriedAway: Double { places == nil ? 1 : away }
        /// `away` for what is only there while the Dock is shown, and not while it leaves.
        var coming: Double { shown == nil ? 0 : away }
        var isSliding: Bool { shown != nil && away > 0 || isLeaving }
    }

    // MARK: Arriving

    private var shownSince: TimeInterval?
    /// When the Dock was last looked for with the pointer at it, and was not on the screen.
    private var unseenAt: TimeInterval?
    /// Since when the Dock has not been counted as on the screen.
    private var goneSince: TimeInterval?
    /// When the Dock was last seen on the screen.
    private var seenAt: TimeInterval = -1

    // MARK: Leaving

    /// Where things were when the Dock was last on the screen, for the time it takes to slide away.
    private var lastShown: (geometry: DockGeometry, at: TimeInterval)?
    /// When the Dock was first found to be leaving.
    private var leftAt: TimeInterval?
    /// Where the pointer was at the last look.
    private var lastPointer = CGPoint.zero
    /// Whether the Dock has said that it is at its place, since it came.
    private var hasSaidItArrived = false

    /// Whether the Dock counted as on the screen at the last look.
    var isThere: Bool { shownSince != nil }

    /// Whether a Dock that may be away has to be looked for on the screen now. Looking takes a thousandth
    /// of a second or two each time, with the main thread waiting for the window server, and with the pointer
    /// near the screen's edge it is asked for some ninety times a second, for as long as the pointer rests there.
    /// A Dock that is away only comes once the pointer has called it at the very edge, after the wait it is set to.
    /// So it is looked for every time while it `isAbout`, which is there or called, and otherwise ten times
    /// a second, which is for a Dock that the keyboard calls.
    static func looks(now: TimeInterval, isAbout: Bool, unseenAt: TimeInterval?) -> Bool {
        // A little less than a tenth of a second, for a timer that comes that often and a moment early.
        isAbout || unseenAt.map { now - $0 > 0.09 } ?? true
    }

    /// Where things are while the Dock is on the screen, and how much of it is still beyond the screen's edge
    /// while it slides in, from 1 to 0, as far as the time since it came tells. Nil while it is away.
    private mutating func shown(_ dock: Sight) -> (geometry: DockGeometry, away: Double)? {
        // It slides away as soon as the pointer leaves, and gives no sign of that.
        if dock.hides, !dock.isKept {
            (shownSince, goneSince) = (nil, nil)
            return nil
        }
        var now = dock.time
        // Asking takes a while, and this is asked many times a second. Once the Dock has arrived it is not
        // asked as often: the pointer leaving is what sends it away, and that is seen above.
        let hasArrived = shownSince.map { now - $0 > DockSlide.restsAfter(duration: dock.slideTime) } ?? false
        let wasJustSeen = hasArrived && now - seenAt < 0.1
        // Also for a Dock that does not hide: where an app fills the screen it is away, and called like one that does.
        let isAbout = shownSince != nil || dock.isCalled
        guard wasJustSeen || Self.looks(now: now, isAbout: isAbout, unseenAt: unseenAt) else { return nil }
        var isShown = true
        if !wasJustSeen { (isShown, now) = dock.isOnScreen() }
        if isShown {
            if !wasJustSeen { seenAt = now }
            goneSince = nil
            // It came between the last look and this one. Halfway is the closest guess, also when this app
            // was busy in between and only looks late.
            if shownSince == nil { shownSince = unseenAt.map { now - $0 < 0.3 ? ($0 + now) / 2 : now } ?? now }
        } else {
            unseenAt = now
            // While desktops are switched the Dock stays where it is, but is not counted as on the screen
            // for a moment or two. Only being away for longer is taken as gone.
            if goneSince == nil { goneSince = now }
            if shownSince == nil || now - (goneSince ?? now) > 1.2 {
                shownSince = nil
                return nil
            }
        }
        guard let geometry = dock.geometry, let shownSince else { return nil }
        guard dock.hides else { return (geometry, 0) }
        // For what is drawn now, which is seen a moment later.
        let time = now - shownSince + DockSlide.drawingTime
        return (geometry, DockSlide.away(arrivingFor: time, duration: dock.slideTime))
    }

    /// Where things are, once the Dock has finished sliding in. Nil while it is away or moving.
    /// Changes nothing about its leaving.
    mutating func settled(_ dock: Sight) -> DockGeometry? {
        shown(dock).flatMap { $0.away <= 0 ? $0.geometry : nil }
    }

    /// One look, which began at `now`: `dock.time` may be a little later, when the places were read in between.
    ///
    /// `followed` is how far the Dock is from its place, in points, by its own word, and nil while it is not
    /// followed. It is asked after the Dock's window has been looked for, as the Dock moves on meanwhile.
    /// While nothing is drawn, `isNeeded` is false: the Dock is then not asked for, and not to be followed.
    mutating func look(
        at now: TimeInterval, _ dock: Sight, followed: () -> CGFloat?, pointer: CGPoint, isPointerAtEdge: Bool, isNeeded: Bool
    ) -> Look {
        let shown = isNeeded ? shown(dock) : nil
        if let shown { lastShown = (shown.geometry, now) }
        // The Dock slides away once the pointer has left it, and gives no sign of that but where it says it is.
        let followed = isNeeded ? followed() : nil
        let reach = lastShown?.geometry.reach
        var isLeaving = false
        if shown == nil, dock.hides, let last = lastShown, let reach {
            if let followed {
                // Still there for as long as any of it is, and a moment more: it is seen later than it says.
                let isThere = followed < reach && now - last.at < 0.3
                if isThere { lastShown?.at = now }
                isLeaving = isThere || now - last.at < 0.05
            } else {
                isLeaving = now - last.at < DockSlide.restsAfter(duration: dock.slideTime) + 0.1
            }
        }
        // The pointer left between the last look and this one. Halfway is the closest guess.
        if !isLeaving { leftAt = nil } else if leftAt == nil { leftAt = lastShown.map { ($0.at + now) / 2 } ?? now }
        // How much of the Dock is beyond the screen's edge. Without its word, as far as can be told from the time
        // since it came or since the pointer left.
        let told = shown != nil
            ? shown?.away ?? 0
            : leftAt.map { DockSlide.away(leavingFor: now - $0, duration: dock.slideTime) } ?? 0
        let away = followed.flatMap { followed in reach.map { min(Double(followed / $0), 1) } } ?? told
        // The Dock is asked where it is while it may set off or is on its way: when the pointer calls it or moves
        // where it may leave it, and until it has come to rest.
        let mayMove = shown != nil || isLeaving || isPointerAtEdge
        // Once it has come to rest it stays, until the pointer moves.
        if shown == nil { hasSaidItArrived = false } else if let followed { hasSaidItArrived = followed <= 0 }
        // Near the edge the pointer may be about to call it, and a Dock that is set not to wait comes right then. A
        // pointer that only rests there does not call it.
        let awaited = isNeeded && dock.hides && dock.isExpected && shown == nil && !isLeaving ? dock.geometry : nil
        let hasMoved = pointer != lastPointer
        let isToFollow = isNeeded
            && (mayMove && (hasMoved || followed.map { $0 > 0 } ?? !hasSaidItArrived) || awaited != nil && hasMoved)
        lastPointer = pointer
        return Look(
            shown: shown?.geometry, leaving: isLeaving ? lastShown?.geometry : nil, away: away, isToFollow: isToFollow,
            isKept: dock.isKept, awaited: awaited
        )
    }
}
