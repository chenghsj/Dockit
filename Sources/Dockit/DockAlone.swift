import CoreGraphics
import Foundation

/// Whether a Dock that hides itself is on the screen with neither the pointer nor an open group keeping it
/// there. The system brings it out by itself while it shows all windows side by side (Mission Control), or
/// those of one app, and says nothing of it. So this goes by where the Dock says it is, from one look to the next.
struct DockAlone {
    /// Whether it is out by itself, or was when the pointer came to it.
    private(set) var isOut = false
    /// Whether it is on the screen with nobody keeping it, and may be about to leave as well as to stay.
    private(set) var isUnexplained = false
    private var last: (away: CGFloat, at: TimeInterval)?
    private var restsSince: TimeInterval?

    /// For this long a Dock that was let go may still be at its place before it sets off. After that it stays.
    static let patience = 0.1

    /// `away` is how far the Dock is from its place, by its own word, and nil while it is not followed. It is
    /// `length` when none of it is on the screen. `isKept` is whether the pointer or an open group keeps it.
    mutating func note(away: CGFloat?, length: CGFloat, isKept: Bool, at now: TimeInterval) {
        defer { isUnexplained = !isKept && !isOut && away.map { $0 < length } ?? false }
        guard let away else {
            restsSince = nil
            // Nothing is known of it any more. Not right away: it is asked anew once it has been let go.
            if !isKept, now - (last?.at ?? -Double.infinity) > Self.patience { isOut = false }
            // Until it is let go, that time does not begin.
            if isKept, let last { self.last = (last.away, now) }
            return
        }
        defer { last = (away, now) }
        // Where it goes says nothing while it is kept. A Dock that was out before most likely still is afterwards,
        // and is seen to leave if not.
        guard !isKept, away < length else {
            restsSince = nil
            if !isKept { isOut = false }
            return
        }
        if away <= 0 {
            let since = restsSince ?? now
            restsSince = since
            if now - since >= Self.patience { isOut = true }
            return
        }
        restsSince = nil
        guard let last, now - last.at < Self.patience, away != last.away else { return }
        isOut = away < last.away
    }
}
