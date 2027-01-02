import DockitCore
import Foundation
import os

/// Has the gaps tidied that are wrong in the Dock: those that an emptied category left, and the one after the last app,
/// which comes and goes with the apps that it sets apart. See `AppliedDock.hasLeftoverGaps` and `followsExtras`.
///
/// The Dock has to start again for that, which nobody asked for, so it must not be noticed. All that says when is here.
/// It is told of each look at the Dock, and says how soon it wants another one. What is then written is for
/// `DockModel.tidyGaps`.
@MainActor
final class GapTidier {
    /// For how long a Dock that hides has to have been away with nobody calling it.
    ///
    /// Starting again takes about 0.3 s, and a Dock that is called meanwhile comes some 0.15 s late. The wait before it
    /// is for someone who is not done: who opens the Dock again for the next app, or to put the last one back where it
    /// was, which only finds its category while the gap is still there. A Dock that stays on the screen is never at
    /// rest, as nothing tells there that its user is done.
    static let rest: TimeInterval = 1
    /// For how long apps without a place of their own have to have been open, or none of them. One that is only open for
    /// a moment should make no difference. Shorter for the last one that quits, which leaves a hole that is seen the
    /// next time the Dock comes. It is no longer than `rest`, so that the gap is gone as soon as the Dock may start again.
    static let settling = (toCome: 3.0, toGo: 1.0)
    /// For how long it is not tried again where windows are minimized.
    static let pause: TimeInterval = 5

    private let watcher: DockWatcher
    private let model: DockModel
    private var awaySince: TimeInterval?
    /// Whether apps are open that have no place of their own in the Dock, and since when.
    private var extras: (areOpen: Bool, since: TimeInterval)?
    /// The same once it has been so for long enough. Nil until then.
    private var settledExtras: Bool?
    private var triesFrom = -Double.infinity
    /// The Dock that did not keep it. That one is not asked again and again: its gap then waits for "apply" like any
    /// other change.
    private var refused: [String]?
    /// While the Dock is being written.
    private(set) var tidying: Task<Void, Never>?
    private static let log = Logger(subsystem: "local.docksorter.app", category: "lines")

    init(watcher: DockWatcher, model: DockModel) {
        self.watcher = watcher
        self.model = model
    }

    /// Whether the Dock has to be looked at for this, also with nothing drawn at it. Only where looking can lead to
    /// something: otherwise a Dock with nothing to draw is left alone.
    var needsLook: Bool { watcher.mayReadDock && model.applied.timing.hides && isSomethingWrong }

    private var isSomethingWrong: Bool { model.applied.signature != refused && model.canTidyGaps(hasExtras: settledExtras) }

    /// Takes note of a look at the Dock, and has the gaps tidied once it is time. `isLooked` is whether the Dock was
    /// looked at for it at all. Tells how much longer it takes. Nil with nothing to tidy, or while the Dock is not away.
    func note(_ scene: DockScene, isLooked: Bool) -> TimeInterval? {
        let mayTidyEnd = watcher.mayTidyEnd
        if model.applied.mayTidyEnd != mayTidyEnd { model.applied.mayTidyEnd = mayTidyEnd }
        // Without the permission it cannot be told that the Dock is away, as the system also brings it out by itself.
        let isAway = isLooked && scene.hides && !scene.isNear && !scene.isStirred && watcher.mayReadDock && watcher.isLeftAlone
        awaySince = isAway ? awaySince ?? scene.time : nil
        settle(model.applied.followsExtras ? watcher.hasExtras() : nil, at: scene.time)
        // What is wrong comes last: it takes working the arrangement out.
        guard tidying == nil, scene.time >= triesFrom, let awaySince, isSomethingWrong else { return nil }
        let wait = awaySince + Self.rest - scene.time
        guard wait <= 0 else { return wait }
        tidying = Task {
            await tidy()
            tidying = nil
        }
        return nil
    }

    private func settle(_ areOpen: Bool?, at now: TimeInterval) {
        guard let areOpen else { return (extras, settledExtras) = (nil, nil) }
        if extras?.areOpen != areOpen { extras = (areOpen, now) }
        let needed = areOpen ? Self.settling.toCome : Self.settling.toGo
        settledExtras = extras.map { now - $0.since >= needed } == true ? areOpen : nil
    }

    private func tidy() async {
        let (dock, hasExtras) = (model.applied.signature, settledExtras)
        let isKept = await model.tidyGaps(hasExtras: hasExtras) { mayStartAgain(hasExtras: hasExtras) }
        if let isKept { refused = isKept ? nil : dock }
    }

    /// Asked right before the Dock is written, as everything may be different since the last look.
    private func mayStartAgain(hasExtras: Bool?) -> Bool {
        // The Dock shows the open apps to switch between while ⌘ is down. It may also have come out by itself before
        // it was looked at, as with nothing drawn at it.
        guard watcher.isLeftAlone, !watcher.isCommandDown, !watcher.isOnScreen else { return false }
        guard hasExtras == nil || watcher.hasExtras(isFresh: true) == hasExtras else { return false }
        guard watcher.mayStartAgain else {
            triesFrom = watcher.now + Self.pause
            return false
        }
        Self.log.notice("tidying gaps extras=\(hasExtras.map(String.init) ?? "unsettled", privacy: .public)")
        return true
    }
}
