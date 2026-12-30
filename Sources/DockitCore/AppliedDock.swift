import Foundation

/// The Dock as it is, with the arrangement that was last applied to it. What is chosen since waits.
///
/// Everything about "now" is asked here: what this app draws on the Dock, how many places wait to be changed,
/// and what giving up those changes goes back to. The apps and their order come from the Dock itself, and what
/// the Dock does not say, as which category an app is in and what is drawn, from the settings it was arranged with.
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
    private let storage: Storage

    /// `chosen` are the settings as last saved, which are only taken for the applied ones when there are no others:
    /// they may have been changed since "apply".
    public init(storage: Storage, chosen: SorterSettings) {
        self.storage = storage
        let applied = storage.loadApplied()
        let look = storage.loadDrawn()
        isKnown = applied != nil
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

    /// What an arrangement goes by that is made for this Dock, at `side` of the screen.
    public func site(side: DockSide?) -> DockSite {
        DockSite(storage: storage, side: side, showsRecents: showsRecents)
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
        let site = site(side: chosenTiming.side)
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
        let wasArranged = isOther && !isOwn && arrangement.plan(on: site(side: timing.side)).signature == self.signature
        timing = contents.timing ?? timing
        showsRecents = contents.showsRecents
        var settings = settings
        var moves: [Arrangement.Move] = []
        if wasArranged {
            moves = arrangement.moves(to: contents.sections(folders: root))
            arrangement.adopt(moves)
            settings = arrangement.settings
        }
        self.signature = signature
        guard isOther || written != nil else { return [] }
        var seen = Arrangement(tiles: contents.tiles(folders: root), settings: written ?? settings)
        seen.settle()
        if written != nil { isKnown = true }
        if written != nil || !moves.isEmpty { keep(seen.settings) }
        arrangement = seen
        drawing = arrangement.drawing(on: site(side: timing.side))
        return moves
    }

    /// The Dock is as `chosen` has it by now, for all there is to see of it.
    public mutating func take(_ chosen: Arrangement) {
        arrangement = chosen
        arrangement.heldGroups = []
        isKnown = true
        keep(chosen.settings)
        drawing = arrangement.drawing(on: site(side: timing.side))
    }

    /// For a Dock that was put back as it was before any arrangement from here: there is nothing to go back to.
    public mutating func forget() {
        isKnown = false
        storage.saveApplied(nil)
    }

    /// The look has a file of its own, as it is also kept while there is nothing to go back to.
    private func keep(_ settings: SorterSettings) {
        if isKnown { storage.saveApplied(settings) }
        storage.saveDrawn(settings)
    }
}
