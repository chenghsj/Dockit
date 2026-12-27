import Foundation

/// Decides when a group's popup opens and closes as the pointer moves.
struct HoverTracker {
    struct Target: Equatable {
        let url: URL
        let frame: CGRect
    }

    enum Action: Equatable { case show(Target), close }

    /// How long the pointer rests on a group before it opens.
    var delay = 0.1
    /// How long the popup stays after the pointer leaves, so that a small slip does not close it.
    static let grace = 0.25
    private(set) var shown: URL?
    private var candidate: (target: Target, since: TimeInterval)?
    private var lastInside: TimeInterval = 0

    mutating func update(target: Target?, isOverPopup: Bool, now: TimeInterval) -> Action? {
        if let target {
            lastInside = now
            guard target.url != shown else {
                candidate = nil
                return nil
            }
            // Also waits for the Dock to stop sliding in.
            if candidate?.target != target { candidate = (target, now) }
            guard let since = candidate?.since, now - since >= (shown == nil ? delay : min(delay, 0.05)) else { return nil }
            candidate = nil
            shown = target.url
            return .show(target)
        }
        candidate = nil
        if isOverPopup { lastInside = now }
        guard shown != nil, now - lastInside > Self.grace else { return nil }
        shown = nil
        return .close
    }

    /// The popup is gone, for example because an app was picked.
    mutating func reset() {
        shown = nil
        candidate = nil
    }
}
