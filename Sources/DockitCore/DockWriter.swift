import Foundation

/// Writes to the Dock, each time as one transaction, and says how it went: the Dock must still be as the caller
/// knows it, is backed up, written and restarted, and has to have kept what was written.
///
/// Also keeps the two records that outlast quitting: how the Dock was arranged by the last "apply", and the
/// Dock from before it was made plain.
@MainActor
public struct DockWriter {
    public enum Outcome: Equatable {
        case success, failure(DockError)
    }

    /// Lets some time pass. Tests do not wait.
    public typealias Wait = @MainActor (Duration) async -> Void

    private let store: any DockStore
    private let storage: Storage
    private let wait: Wait
    private var root: URL { storage.folderDirectory }

    public init(store: any DockStore, storage: Storage, wait: @escaping Wait) {
        self.store = store
        self.storage = storage
        self.wait = wait
    }

    /// Writes an arrangement, whose helpers must be there already. What its user keeps on the right side stays.
    /// `known` is the signature of the Dock as the caller last read it, and `settings` are those it was
    /// arranged with, for the backup. Without `timing`, that stays as it is.
    public func apply(
        _ plan: DockPlan, timing: DockTiming? = nil, over known: [String], settings: SorterSettings?, backsUp: Bool = true
    ) async -> Outcome {
        await write(over: known, backup: backsUp ? .with(settings) : .none, isArrangement: true) { current in
            DockContents(apps: plan.apps, others: plan.folders + current.foreignOthers(folders: root), timing: timing)
        }
    }

    /// Writes what a backup has. Without `others`, as in early backups, keeps what is on the right side now,
    /// except for folders made by this app.
    ///
    /// `isArrangement` for a backup of a Dock that this app had arranged, which is then its arrangement
    /// again: made plain at quitting, gaps included. Not for the Dock from before this app was first used,
    /// whose gaps are its user's.
    public func restore(
        apps: [[String: Any]], others: [[String: Any]]?, timing: DockTiming?, over known: [String], settings: SorterSettings?,
        isArrangement: Bool = false
    ) async -> Outcome {
        await write(over: known, backup: .with(settings), isArrangement: isArrangement) { current in
            DockContents(apps: apps, others: others ?? current.foreignOthers(folders: root), timing: timing)
        }
    }

    /// Takes dividers, groups and folders out of the Dock. Its apps stay, in their order.
    /// What was there is kept for `arrangeAgain`, so no backup is made.
    /// With `returningDots`, the Dock also marks open apps itself again: for a Dock whose dots are off because this
    /// app makes marks of its own, which end with it. That alone is enough to write it.
    /// Nil where there is nothing to do, or it could not be kept. The Dock is left as it is then.
    public func makePlain(over known: [String], returningDots: Bool = false) async -> Outcome? {
        guard let current = try? store.read() else { return nil }
        let signature = current.signature(folders: root)
        // A Dock that this app never arranged is left as it is, with any gaps its user put there.
        // One that still is as the last "apply" left it is ours to make plain, gaps included.
        let isOurs = current.hasHelpers(folders: root) || storage.loadArranged() == signature
        let apps = isOurs ? current.tiles(folders: root).map(\.raw) : current.apps
        let plain = isOurs ? DockLayout.signature(apps) : signature
        var timing = returningDots && current.timing?.showsIndicators == false ? current.timing : nil
        timing?.showsIndicators = true
        let record = PlainDock(apps: current.apps, others: current.others, plain: plain, returnedDots: timing != nil)
        guard plain != signature || timing != nil, (try? storage.savePlain(record)) != nil else { return nil }
        // Quitting should not wait for the Dock.
        let outcome = await write(over: known, checks: false) { _ in
            DockContents(apps: apps, others: current.foreignOthers(folders: root), timing: timing)
        }
        if outcome != .success { forgetPlain() }
        return outcome
    }

    /// The Dock from before `makePlain`, until `forgetPlain`.
    public var beforePlain: PlainDock? { storage.loadPlain() }
    /// Whether there is a record of it, even one that cannot be read.
    public var hasPlainRecord: Bool { storage.hasPlain }

    /// Puts back what `makePlain` took out. The record of it stays until `forgetPlain`.
    /// What its user has put on the right side since, or taken from it, stays as it is.
    public func arrangeAgain(_ before: PlainDock, over known: [String]) async -> Outcome {
        await write(over: known, isArrangement: true) { current in
            var contents = arranged(before, over: current)
            if before.returnedDots {
                contents.timing = current.timing
                contents.timing?.showsIndicators = false
            }
            return contents
        }
    }

    /// A Dock that is plain for now, as it is with what `makePlain` took out of it.
    /// Nil for one that is no longer as that left it.
    public func arranged(_ current: DockContents) -> DockContents? {
        guard let before = beforePlain, !current.hasHelpers(folders: root), current.signature(folders: root) == before.plain
        else { return nil }
        return arranged(before, over: current)
    }

    private func arranged(_ before: PlainDock, over current: DockContents) -> DockContents {
        let kept = DockContents(apps: before.apps, others: before.others)
        return DockContents(
            apps: before.apps, others: kept.ownOthers(folders: root) + current.foreignOthers(folders: root),
            showsRecents: current.showsRecents
        )
    }

    /// Has the Dock mark open apps with its own dots or not, and leaves everything else.
    public func setIndicators(_ shows: Bool, over known: [String]) async -> Outcome {
        await write(over: known) { current in
            var contents = current
            contents.timing?.showsIndicators = shows
            return contents
        }
    }

    /// Once the Dock is arranged again.
    public func forgetPlain() { storage.removePlain() }

    private enum Backup {
        case none, with(SorterSettings?)
    }

    /// With `isArrangement`, the Dock counts as arranged by this app from then on.
    private func write(
        over known: [String], backup: Backup = .none, isArrangement: Bool = false, checks: Bool = true,
        _ contents: (_ current: DockContents) -> DockContents
    ) async -> Outcome {
        do {
            let current = try store.read()
            // The Dock may have changed since it was loaded. Writing now would undo that change.
            guard current.signature(folders: root) == known else { throw DockError.changedMeanwhile }
            if case .with(let settings) = backup { try storage.backUp(current, settings: settings) }
            let contents = contents(current)
            try store.write(contents)
            try store.restartDock()
            guard checks else { return .success }
            await wait(.seconds(1.5))
            let signature = contents.signature(folders: root)
            guard try store.read().signature(folders: root) == signature else { throw DockError.notKept }
            if isArrangement { storage.saveArranged(signature) }
            return .success
        } catch {
            return .failure(error as? DockError ?? .other(error.localizedDescription))
        }
    }
}
