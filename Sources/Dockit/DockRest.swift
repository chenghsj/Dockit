import Foundation

/// For how long a Dock that hides has been away with nobody calling it, which is when it can start again unseen.
///
/// That takes about 0.3 s, and a Dock that is called meanwhile comes some 0.15 s late. The wait before it is for
/// someone who is not done: who opens the Dock again for the next app, or to put the last one back where it was,
/// which only finds its category while the gap is still there. A Dock that stays on the screen is never at rest,
/// as nothing tells there that its user is done.
struct DockRest {
    static let needed: TimeInterval = 1
    private var since: TimeInterval?

    /// `isKnown` is whether it can be told that the Dock is away, also when the system brings it out by itself.
    mutating func note(_ scene: DockScene, isKnown: Bool, isLeftAlone: Bool) {
        let isAway = isKnown && isLeftAlone && scene.hides && !scene.isNear && !scene.isStirred
        since = isAway ? since ?? scene.time : nil
    }

    /// How much longer it takes, down to 0. Nil while the Dock is not away.
    func remaining(at now: TimeInterval) -> TimeInterval? {
        since.map { max($0 + Self.needed - now, 0) }
    }
}
