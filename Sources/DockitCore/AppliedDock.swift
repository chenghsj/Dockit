import Foundation

/// The Dock as it is, with the arrangement that was last applied to it. What is chosen since waits.
///
/// Everything about "now" is asked here: what this app draws on the Dock, how many places wait to be changed,
/// what giving up those changes goes back to, and what the Dock is to be written with, whatever it is written for.
/// The apps and their order come from the Dock itself, and what the Dock does not say, as which category an app is in
/// and what is drawn, from the settings it was arranged with.
///
/// Those settings are kept on disk from here, and so is what has to outlast quitting of an arrangement that waits.
public struct AppliedDock {
    /// With the settings that were last applied. Before the first time, with those that were chosen at first.
    public private(set) var arrangement: Arrangement
    public private(set) var timing = DockTiming()
    /// What the Dock is made of, to tell whether it has been changed.
    public private(set) var signature: [String] = []
    /// Whether the Dock shows suggested and recent apps. See `Arrangement.trailingGapHalves`.
    public private(set) var showsRecents = false
    /// Whether this arrangement is one to go back to. Not before the first "apply", nor with a Dock that was put
    /// back as it was before any arrangement from here.
    public private(set) var isKnown: Bool
    /// What this app draws on the Dock now. Kept, as it is asked for as often as the screen is drawn.
    public private(set) var drawing: DockDrawing
    /// Whether the Dock has gaps or dividers left of a category whose last app was taken out in the Dock itself, or
    /// moved to another one: that takes the app alone, and leaves what was in front of it next to what was after it.
    public private(set) var hasLeftoverGaps = false
    /// What the Dock was made of when it last was as arranged here.
    private var arranged: [String]
    /// Whose gaps the Dock has, for as long as it has just those that it was arranged with. An emptied category is
    /// among them until its gap is gone. Nil for a Dock whose gaps say nothing.
    private var gaps: Arrangement.Gaps?
    /// Whether the gap after the last app can come and go by itself: that takes a Dock which can be changed unseen and
    /// without harm. See `followsExtras`.
    public var mayTidyEnd: Bool { didSet { if mayTidyEnd != oldValue { compare() } } }
    private let storage: Storage

    /// `chosen` are the settings as last saved, which are only taken for the applied ones when there are no others:
    /// they may have been changed since "apply".
    public init(storage: Storage, chosen: SorterSettings, mayTidyEnd: Bool = false) {
        self.storage = storage
        self.mayTidyEnd = mayTidyEnd
        let applied = storage.loadApplied()
        let look = storage.loadDrawn()
        isKnown = applied != nil
        arranged = storage.loadArranged() ?? []
        var settings = applied ?? look ?? chosen
        if let look {
            settings.look = look.look
        } else {
            // Versions without that file drew what was chosen at once, but only the gaps that were applied are there.
            settings.look = chosen.look.keepingSeparators(of: settings.look)
        }
        arrangement = Arrangement(settings: settings)
        drawing = arrangement.drawing(on: DockSite(storage: storage, side: nil, showsRecents: false))
        // Kept from the start, or a choice that still waits when the app quits would count as applied.
        if look == nil { storage.saveDrawn(settings) }
    }

    public var settings: SorterSettings { arrangement.settings }

    /// What an arrangement goes by that is made for this Dock, when that hides and is where `timing` says. Without
    /// `lacksEndGap`, the gap after the last app stays as it is in the Dock.
    private func site(for timing: DockTiming, lacksEndGap: Bool? = nil) -> DockSite {
        // A Dock that stays on the screen cannot be changed unseen, so it always has the gap.
        DockSite(
            storage: storage, side: timing.side, showsRecents: showsRecents,
            lacksEndGap: timing.hides && lacksEndGap ?? self.lacksEndGap
        )
    }

    /// The Dock as it is, with what was applied to it.
    private var site: DockSite { site(for: timing) }

    /// Whether the Dock is made of just what was applied.
    public var isAsApplied: Bool { arrangement.plan(on: site).signature == signature }

    // MARK: What to write

    // All three leave the gap after the last app out where it may come and go by itself and no app is open that it
    // would set apart: see `followsExtras`. It would have to go again otherwise, and is a hole until then. That goes
    // by the Dock as it will be, and not as it is: what is written can also make it hide, or stay on the screen.

    /// For a Dock that is arranged as `chosen` and then hides and is where `timing` says. `openApps` are those that
    /// show in the Dock, by identifier. Nil where nothing tells: the gap then stays as it is.
    public func plan(for chosen: Arrangement, timing: DockTiming, openApps: [String?]?) -> DockPlan {
        let plan = chosen.plan(on: site(for: timing))
        guard let openApps else { return plan }
        let lacksEndGap = mayLackEndGap(chosen, timing) && !Self.hasExtras(openApps, beside: plan.apps)
        return chosen.plan(on: site(for: timing, lacksEndGap: lacksEndGap))
    }

    /// For the Dock as it was applied, without the gaps that an emptied category left. `hasExtras` is whether apps are
    /// open that have no place of their own. Nil where that is not settled.
    public func tidyPlan(hasExtras: Bool?) -> DockPlan {
        arrangement.plan(on: site(for: timing, lacksEndGap: hasExtras.map { mayLackEndGap(arrangement, timing) && !$0 }))
    }

    /// For putting back a Dock with these `apps` that was arranged with `settings`, and then hides or not as `timing`
    /// says. A backup without settings has gaps that are its user's, or nothing tells whose they are.
    public func apps(
        _ apps: [[String: Any]], arrangedWith settings: SorterSettings?, timing: DockTiming?, openApps: [String?]?
    ) -> [[String: Any]] {
        guard let settings, let openApps, !Self.hasExtras(openApps, beside: apps) else { return apps }
        let arrangement = Arrangement(settings: settings)
        let count = DockItem.gaps(halves: arrangement.trailingGapHalves(showsRecents: false)).count
        // An early backup has no timing, and leaves that of the Dock as it is.
        guard mayLackEndGap(arrangement, timing ?? self.timing), Self.trailing(DockLayout.signature(apps)) == count else { return apps }
        return apps.dropLast(count)
    }

    /// Whether apps are open that would have no place of their own in a Dock with these.
    private static func hasExtras(_ openApps: [String?], beside apps: [[String: Any]]) -> Bool {
        DockContents(apps: apps, others: []).extras(among: openApps) > 0
    }

    // MARK: The gap after the last app

    /// Whether the gap after the last app comes and goes with the apps that it sets apart: those that are open
    /// without a place of their own. With none, it would be next to the place of the Dock's own line in front of the
    /// folders, and the two look like one hole. That takes a Dock that hides, as it has to start again each time.
    /// With suggested and recent apps the Dock has a line of its own there, and the gap stays.
    public var followsExtras: Bool { isKnown && mayLackEndGap(arrangement, timing) }

    private func mayLackEndGap(_ arrangement: Arrangement, _ timing: DockTiming) -> Bool {
        mayTidyEnd && timing.hides && !showsRecents && arrangement.trailingGapHalves(showsRecents: false) > 0
    }

    /// Whether the Dock does without that gap for now. That is no change that waits, unlike a gap that its user took
    /// out: the Dock was written without it. An emptied category may have left its own gap at the end.
    private var lacksEndGap: Bool {
        followsExtras && !arranged.isEmpty && Self.trailing(arranged) == 0
            && (Self.trailing(signature) == 0 || Self.spacers(signature) == Self.spacers(arranged))
    }

    /// Whether that gap is there without an app to set apart, or the other way around. Only in a Dock that is as
    /// arranged here otherwise, or will be without its leftover gaps.
    public func isEndWrong(hasExtras: Bool) -> Bool {
        followsExtras && lacksEndGap == hasExtras
            && (hasLeftoverGaps || !signature.isEmpty && isAsApplied)
    }

    /// Whether this app marks open apps now. Not next to the Dock's own dots, should those have been
    /// turned on again elsewhere.
    public var drawsMarks: Bool { settings.indicator.isOwn && timing.showsIndicators != true }

    // MARK: What waits

    /// How a chosen arrangement differs from the Dock as it is.
    public struct Changes {
        /// How many of the places in the Dock are other ones.
        let places: Int
        let timing: Bool
        /// What is only drawn on top of the Dock.
        let drawn: Int

        public var isEmpty: Bool { !changesDock && drawn == 0 }
        /// Whether the Dock itself has to be changed.
        public var changesDock: Bool { places > 0 || timing }
        /// How many things would look different: an app, group, gap or folder that is added, taken out
        /// or moved counts once.
        public var count: Int { places + (timing ? 1 : 0) + drawn }
    }

    public func changes(to chosen: Arrangement, timing chosenTiming: DockTiming) -> Changes {
        let site = site(for: chosenTiming)
        let planned = chosen.plan(on: site).signature
        let places = Self.differences(signature, planned)
        var parts = chosen.settings.look.changes(from: settings.look)
        let isDrawnElse = !parts.isEmpty
        // With the Dock's own dots turned on or off for it, that is the one change.
        if chosen.settings.indicator.isOwn != settings.indicator.isOwn, chosenTiming.showsIndicators != timing.showsIndicators {
            parts.remove(.marks)
        }
        // Separators that put other gaps in the Dock are counted with those.
        if places > 0 { parts.remove(.separators) }
        // The same look in other colours, as when a category gets another one.
        let isRecoloured = places == 0 && !isDrawnElse && chosen.drawing(on: site) != drawing
        return Changes(places: places, timing: chosenTiming != timing, drawn: parts.count + (isRecoloured ? 1 : 0))
    }

    /// The items that are not part of the longest run both lists have in common, in the longer list.
    public static func differences(_ old: [String], _ new: [String]) -> Int {
        guard old != new else { return 0 }
        var row = [Int](repeating: 0, count: new.count + 1)
        for item in old {
            var diagonal = 0
            for (index, other) in new.enumerated() {
                let above = row[index + 1]
                row[index + 1] = item == other ? diagonal + 1 : max(above, row[index])
                diagonal = above
            }
        }
        return max(old.count, new.count) - (row.last ?? 0)
    }

    /// Keeps what has to outlast quitting. An arrangement that comes to the Dock as it is counts as applied, but not
    /// next to a Dock that `isPlain` for now and is still to be arranged again: that has less in it than was applied.
    public mutating func note(_ chosen: Arrangement, timing chosenTiming: DockTiming, isPlain: Bool = false) {
        guard !isPlain, changes(to: chosen, timing: chosenTiming).isEmpty else {
            storage.savePending(Storage.Pending(apps: chosen.tiles.map(\.raw), dock: signature, timing: (chosenTiming, timing)))
            return
        }
        storage.savePending(nil)
        if !isKnown || arrangement != chosen { take(chosen) }
    }

    /// What waited when the app quit: the apps in their order, unless the Dock has been changed since, and the timing.
    public func waiting() -> (tiles: [DockTile]?, timing: DockTiming?) {
        guard let pending = storage.loadPending() else { return (nil, nil) }
        return (pending.dock == signature ? DockTile.tiles(from: pending.apps) : nil,
                pending.timing.map { $0.chosen.rebased(from: $0.dock, onto: timing) })
    }

    // MARK: What the Dock is

    /// Takes the Dock as it was just read. The answer is what its user moved in it to another category.
    /// `written` are the settings it was arranged with, when that was from here just now, and `isOwn` says that it
    /// was from here at all: where its apps are says nothing then about what its user wants.
    @discardableResult
    public mutating func see(_ contents: DockContents, isOwn: Bool, written: SorterSettings? = nil) -> [Arrangement.Move] {
        let root = storage.folderDirectory
        let signature = contents.signature(folders: root)
        let isOther = signature != self.signature
        // Only a Dock that was as arranged here says with its gaps where the categories are.
        let gaps = isOther && !isOwn ? gaps : nil
        let lackedEndGap = lacksEndGap
        timing = contents.timing ?? timing
        showsRecents = contents.showsRecents
        var settings = settings
        var moves: [Arrangement.Move] = []
        if let gaps {
            if Self.spacers(signature) == Self.spacers(arranged), let sections = contents.sections(folders: root, gaps: gaps.counts) {
                moves = arrangement.moves(to: sections, in: gaps.categories)
                // An app that was open at the end and is kept in the Dock now is beyond the last category, and only
                // next to it as the gap is not there.
                if lackedEndGap, let last = sections.last {
                    let known = Set(arrangement.tiles.map(\.key))
                    let added = Set(last.reversed().prefix { !known.contains($0) })
                    moves.removeAll { added.contains($0.key) }
                }
            } else if gaps.categories == arrangement.expandedCategories.map(\.id) {
                moves = arrangement.moves(to: contents.sections(folders: root))
            }
            arrangement.adopt(moves)
            settings = arrangement.settings
        }
        self.signature = signature
        // What was written from here is what it was arranged with, with or without the gap after the last app.
        if isOwn, let written = storage.loadArranged() { arranged = written }
        guard isOther || written != nil else { return [] }
        var seen = Arrangement(tiles: contents.tiles(folders: root), settings: written ?? settings)
        seen.settle()
        if written != nil { isKnown = true }
        if written != nil || !moves.isEmpty { keep(seen.settings) }
        arrangement = seen
        drawing = arrangement.drawing(on: site)
        compare()
        return moves
    }

    /// Sees whether the Dock is as arranged here, or would be without the gaps that an emptied category left.
    private mutating func compare() {
        let site = site
        let planned = arrangement.plan(on: site).signature
        if planned == signature {
            arranged = signature
            gaps = arrangement.gaps(on: site)
            hasLeftoverGaps = false
        } else {
            hasLeftoverGaps = isKnown && Self.hasLeftoverGaps(signature, arranged: arranged, planned: planned)
            if !hasLeftoverGaps { gaps = nil }
        }
    }

    /// Only for a Dock with just the gaps that it was `arranged` with, and its apps where they are `planned`, which
    /// is the same Dock without what is left over. In any other one a gap may be where its user wants it.
    static func hasLeftoverGaps(_ dock: [String], arranged: [String], planned: [String]) -> Bool {
        // A group that was moved to another category gets the colour of that one, and is another group then.
        func items(_ signature: [String]) -> [String] {
            signature.filter { !DockItem.isSpacer(signature: $0) }.map { $0.hasPrefix("group:") ? "group:" : $0 }
        }
        // The gap in front of the running apps goes with those, and with suggested and recent apps, and not with
        // a category.
        return spacers(dock) == spacers(arranged) && spacers(planned).count < spacers(dock).count
            && !items(planned).isEmpty && items(planned) == items(dock) && trailing(planned) == trailing(arranged)
    }

    /// How many gaps are after the last app.
    private static func trailing(_ signature: [String]) -> Int {
        signature.reversed().drop { $0.hasPrefix("folder:") }.prefix(while: DockItem.isSpacer(signature:)).count
    }

    private static func spacers(_ signature: [String]) -> [String] { signature.filter(DockItem.isSpacer(signature:)) }

    /// The Dock is as `chosen` has it by now, for all there is to see of it. `isArranged` for one that is made of just
    /// what it would be written with.
    public mutating func take(_ chosen: Arrangement, isArranged: Bool = false) {
        if isArranged {
            arranged = signature
            storage.saveArranged(signature)
        }
        arrangement = chosen
        arrangement.heldGroups = []
        isKnown = true
        keep(chosen.settings)
        drawing = arrangement.drawing(on: site)
        compare()
    }

    /// For a Dock that was put back as it was before any arrangement from here: there is nothing to go back to.
    public mutating func forget() {
        isKnown = false
        hasLeftoverGaps = false
        storage.saveApplied(nil)
    }

    /// The look has a file of its own, as it is also kept while there is nothing to go back to.
    private func keep(_ settings: SorterSettings) {
        if isKnown { storage.saveApplied(settings) }
        storage.saveDrawn(settings)
    }
}
