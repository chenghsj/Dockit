import Foundation

/// The apps of a Dock in their categories and groups, in their order, with how that Dock looks.
///
/// There are two of these: what is chosen in the window, and what was last applied, see `AppliedDock`. Whatever
/// is asked of one, as what goes into the Dock or where the lines are, comes from that one alone.
///
/// Its commands leave it consistent: where an app is, the choice that keeps it there, and the group it is in
/// always go together. Groups that lose their last app stay until `settle`, as a drag may still bring one back.
public struct Arrangement: Equatable {
    public private(set) var tiles: [DockTile] = []
    /// The category each app is in, by the app's ID.
    public private(set) var placement: [String: String] = [:]
    /// Everything in it that is no app's place may be set as it is.
    public var settings: SorterSettings
    /// Groups that count although they are empty: those that had apps when a drag began.
    public var heldGroups: Set<String> = []

    public init(settings: SorterSettings = SorterSettings()) {
        self.settings = settings
    }

    /// These apps, each in the category that was chosen for it or that it seems to belong to.
    public init(tiles: [DockTile], settings: SorterSettings) {
        self.tiles = tiles
        self.settings = settings
        classify()
        gatherGroups()
    }

    /// The Dock's own entry of an app may change without the app being another one.
    public static func == (one: Arrangement, other: Arrangement) -> Bool {
        one.placement == other.placement && one.settings == other.settings && one.tiles.map(\.id) == other.tiles.map(\.id)
    }

    // MARK: Reading

    public var categories: [DockCategory] { settings.categories }
    public var filledCategories: [DockCategory] {
        let filled = Set(placement.values)
        return categories.filter { filled.contains($0.id) }
    }
    /// Categories whose apps show up directly in the Dock.
    public var expandedCategories: [DockCategory] { filledCategories.filter { !settings.collapsed.contains($0.id) } }
    /// Those that are a folder on its right side.
    public var collapsedCategories: [DockCategory] { filledCategories.filter { settings.collapsed.contains($0.id) } }

    /// An app outside any group, or a group, as one place in a category.
    public enum Item: Identifiable {
        case tile(DockTile), group(AppGroup)

        public var id: String {
            switch self {
            case .tile(let tile): tile.id
            case .group(let group): group.id
            }
        }
    }

    /// In the order they have in the Dock. A group is where its first app is.
    /// Groups without apps, which only exist during a drag, come last.
    public func items(in categoryID: String) -> [Item] {
        var seen: Set<String> = []
        var result: [Item] = []
        for tile in tiles where placement[tile.id] == categoryID {
            if let group = group(of: tile) {
                if seen.insert(group.id).inserted { result.append(.group(group)) }
            } else {
                result.append(.tile(tile))
            }
        }
        return result + groups(in: categoryID).filter { !seen.contains($0.id) }.map(Item.group)
    }

    /// In the order they have in the Dock.
    public func tiles(in categoryID: String) -> [DockTile] {
        items(in: categoryID).flatMap { item in
            switch item {
            case .tile(let tile): [tile]
            case .group(let group): tiles(in: group)
            }
        }
    }

    public func looseTiles(in categoryID: String) -> [DockTile] {
        tiles.filter { placement[$0.id] == categoryID && group(of: $0) == nil }
    }

    public func tiles(in group: AppGroup) -> [DockTile] {
        tiles.filter { settings.grouped[$0.key] == group.id && placement[$0.id] == group.category }
    }

    /// Groups with apps, in the order they have in the Dock, and those that are held.
    public func groups(in categoryID: String) -> [AppGroup] {
        let found = settings.groups.filter {
            $0.category == categoryID && (heldGroups.contains($0.id) || !tiles(in: $0).isEmpty)
        }
        func place(_ group: AppGroup) -> Int {
            tiles.firstIndex { settings.grouped[$0.key] == group.id && placement[$0.id] == categoryID } ?? .max
        }
        return found.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    public func group(of tile: DockTile) -> AppGroup? {
        guard let id = settings.grouped[tile.key] else { return nil }
        return settings.groups.first { $0.id == id && $0.category == placement[tile.id] }
    }

    public func tile(_ id: String) -> DockTile? { tiles.first { $0.id == id } }

    /// The app that an item starts with, to put something in front of it.
    public func firstTile(of itemID: String?, besides excluded: Set<String> = []) -> String? {
        guard let itemID else { return nil }
        if let group = settings.groups.first(where: { $0.id == itemID }) {
            return tiles(in: group).first { !excluded.contains($0.id) }?.id
        }
        return itemID
    }

    /// What goes in front of a category. In front of the first one, after the Finder, that is nothing
    /// unless chosen: it does not follow what goes between categories.
    public func separator(before categoryID: String) -> Separator {
        separator(before: categoryID, isFirst: categoryID == expandedCategories.first?.id)
    }

    /// For where it is known already whether the category comes first.
    public func separator(before categoryID: String, isFirst: Bool) -> Separator {
        isFirst ? settings.currentSeparators[DockLook.afterFinder] ?? .none
            : settings.currentSeparators[categoryID] ?? settings.currentSpacer
    }

    // MARK: Commands

    /// Puts an app in a category, before the app `target` when given, otherwise to the end. Without `groupID` it
    /// ends up outside any group. The app stays in a category it is moved to, whatever the rules say.
    public mutating func move(_ tile: DockTile, to categoryID: String, group groupID: String? = nil, before target: String? = nil) {
        if placement[tile.id] != categoryID { settings.assignments[tile.key] = categoryID }
        place(tile, in: categoryID, group: groupID, before: target)
    }

    /// The same without keeping the app there, for a drag that has not ended: see `pin`.
    public mutating func place(_ tile: DockTile, in categoryID: String, group groupID: String?, before target: String?) {
        tiles.removeAll { $0.id == tile.id }
        let index = target.flatMap { id in tiles.firstIndex { $0.id == id } } ?? tiles.endIndex
        tiles.insert(tile, at: index)
        placement[tile.id] = categoryID
        settings.grouped[tile.key] = groupID
        gatherGroups()
    }

    /// Takes an app out of the Dock.
    public mutating func remove(_ tileID: String) {
        if let tile = tile(tileID) { settings.grouped[tile.key] = nil }
        tiles.removeAll { $0.id == tileID }
        placement[tileID] = nil
    }

    /// Keeps the app where it is, whatever the rules say.
    public mutating func pin(_ tile: DockTile) {
        settings.assignments[tile.key] = placement[tile.id]
    }

    /// Puts apps right before and after the app `leadID`, in its category and group.
    public mutating func gather(_ before: [DockTile], _ after: [DockTile], around leadID: String) {
        guard let lead = tile(leadID), let category = placement[leadID] else { return }
        let groupID = group(of: lead)?.id
        let followers = before + after
        tiles.removeAll { tile in followers.contains { $0.id == tile.id } }
        guard let place = tiles.firstIndex(where: { $0.id == leadID }) else { return }
        tiles.insert(contentsOf: after, at: place + 1)
        tiles.insert(contentsOf: before, at: place)
        for follower in followers {
            placement[follower.id] = category
            settings.grouped[follower.key] = groupID
        }
        gatherGroups()
    }

    /// Every app back where the rules put it.
    public mutating func forgetAssignments() {
        settings.assignments = [:]
        classify()
        gatherGroups()
    }

    /// Whether the app is where its user put it, and not just where the rules have it.
    public func isPlacedByHand(_ tile: DockTile) -> Bool {
        settings.assignments[tile.key] != nil || placement[tile.id] != settings.categoryID(for: tile)
    }

    /// Puts apps where `places` has them, from the ID of an app to the ID of a category. What was placed by hand
    /// stays, and so does every group, as only its user makes one. The rules have nothing to add: all else is
    /// already where they put it.
    public mutating func sort(into places: [String: String]) {
        let known = Set(categories.map(\.id))
        for tile in tiles where group(of: tile) == nil && !isPlacedByHand(tile) {
            guard let category = places[tile.id], known.contains(category), category != placement[tile.id] else { continue }
            settings.assignments[tile.key] = category
            placement[tile.id] = category
        }
        gatherGroups()
    }

    /// A new group of these apps, with a name of its own, where its first app was.
    @discardableResult
    public mutating func addGroup(_ members: [DockTile], to categoryID: String) -> AppGroup {
        let names = Set(settings.groups.filter { $0.category == categoryID }.map(\.name))
        var name = localized("子群組")
        var number = 2
        while names.contains(name) {
            name = String(localized: "子群組 \(number)", bundle: .shown)
            number += 1
        }
        let group = AppGroup(name: name, category: categoryID)
        settings.groups.append(group)
        for (index, tile) in members.enumerated() {
            if index == 0, placement[tile.id] == categoryID {
                settings.grouped[tile.key] = group.id
            } else {
                place(tile, in: categoryID, group: group.id, before: nil)
            }
        }
        gatherGroups()
        return group
    }

    /// Moves the group with its apps, to the end of the category.
    public mutating func move(_ group: AppGroup, to categoryID: String) {
        let members = tiles(in: group)
        place(group, in: categoryID, before: nil)
        members.forEach { pin($0) }
    }

    /// In front of the app or group `itemID`, or at the end of the category.
    public mutating func place(_ group: AppGroup, in categoryID: String, before itemID: String?) {
        let members = tiles(in: group)
        let target = itemID == group.id ? nil : firstTile(of: itemID)
        tiles.removeAll { tile in members.contains { $0.id == tile.id } }
        // The end of the category, and not of the whole Dock, so that the apps stay in order.
        let end = tiles.lastIndex { placement[$0.id] == categoryID }.map { $0 + 1 } ?? tiles.endIndex
        tiles.insert(contentsOf: members, at: target.flatMap { id in tiles.firstIndex { $0.id == id } } ?? end)
        for tile in members { placement[tile.id] = categoryID }
        settings.groups.removeAll { $0.id == group.id }
        var group = group
        group.category = categoryID
        settings.groups.append(group)
        gatherGroups()
    }

    /// Changes the group's name or background. What it has in it is changed with the other commands.
    public mutating func edit(_ groupID: String, _ change: (inout AppGroup) -> Void) {
        guard let index = settings.groups.firstIndex(where: { $0.id == groupID }) else { return }
        change(&settings.groups[index])
    }

    /// The apps stay in the category.
    public mutating func dissolve(_ group: AppGroup) {
        settings.groups.removeAll { $0.id == group.id }
    }

    /// Puts the category in the place of the one with its ID, or adds it in front of the one for everything else.
    public mutating func save(_ category: DockCategory) {
        if let index = categories.firstIndex(where: { $0.id == category.id }) {
            settings.categories[index] = category
        } else {
            let end = categories.firstIndex { $0.id == DockCategory.other.id } ?? categories.endIndex
            settings.categories.insert(category, at: end)
        }
    }

    /// Its apps go where the rules put them. The category for everything else stays.
    public mutating func deleteCategory(_ id: String) {
        guard id != DockCategory.other.id else { return }
        settings.categories.removeAll { $0.id == id }
        settings.assignments = settings.assignments.filter { $0.value != id }
        settings.groups.removeAll { $0.category == id }
        settings.separators[id] = nil
        settings.blockSeparators[id] = nil
        settings.collapsed.remove(id)
        for tile in tiles where placement[tile.id] == id { placement[tile.id] = settings.categoryID(for: tile) }
        gatherGroups()
    }

    /// Those this app comes with that were deleted.
    public var deletedDefaults: [DockCategory] {
        DockCategory.defaults.filter { category in !categories.contains { $0.id == category.id } }
    }

    /// Brings back a category this app comes with, as it was at first, and with it the apps the rules have there.
    /// Those that were placed by hand stay, and so does every group. The rules would take an app out of its group
    /// the next time they are asked, so it is kept there from now on.
    public mutating func restoreDefault(_ id: String) {
        guard let category = deletedDefaults.first(where: { $0.id == id }) else { return }
        let free = Set(tiles.filter { group(of: $0) == nil && !isPlacedByHand($0) }.map(\.id))
        save(category)
        for tile in tiles where settings.categoryID(for: tile) == id && placement[tile.id] != id {
            if free.contains(tile.id) { placement[tile.id] = id } else { pin(tile) }
        }
        gatherGroups()
    }

    /// Puts the categories `ids` in this order. Others keep their places.
    public mutating func setCategoryOrder(_ ids: [String]) {
        let byID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var next = ids.makeIterator()
        let filled = Set(ids)
        settings.categories = categories.map { category in
            filled.contains(category.id) ? next.next().flatMap { byID[$0] } ?? category : category
        }
    }

    /// Drops groups that have no apps left, which is for the end of a change. Apps that are not in the Dock
    /// right now keep their group, since they may come back.
    public mutating func settle() {
        let groups = Dictionary(uniqueKeysWithValues: settings.groups.map { ($0.id, $0.category) })
        let places = Dictionary(tiles.map { ($0.key, placement[$0.id] ?? "") }) { first, _ in first }
        settings.grouped = settings.grouped.filter { key, id in
            groups[id].map { places[key] == nil || places[key] == $0 } ?? false
        }
        let used = Set(settings.grouped.values)
        settings.groups.removeAll { !used.contains($0.id) }
    }

    private mutating func classify() {
        placement = Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, settings.categoryID(for: $0)) })
    }

    /// Keeps the apps of each group together, where its first one is. A group is then at one place,
    /// which stays the same when its first app leaves.
    private mutating func gatherGroups() {
        var seen: Set<String> = []
        var result: [DockTile] = []
        for tile in tiles {
            guard let group = group(of: tile) else {
                result.append(tile)
                continue
            }
            if seen.insert(group.id).inserted { result += tiles(in: group) }
        }
        if result.map(\.id) != tiles.map(\.id) { tiles = result }
    }

    // MARK: Moved in the Dock itself

    /// An app that its user moved to another category in the Dock itself.
    public struct Move {
        let key: String
        /// Nil for an app that was dropped into the Dock.
        let from: String?
        let to: String
        /// The group that moved, when the app went with all of it.
        let group: String?
    }

    /// An app that was dragged past a gap in the Dock itself, or dropped into the Dock, belongs to the category
    /// it was put in. Otherwise the gaps would no longer be where the categories begin. `sections` are the apps
    /// between the gaps of that Dock, which was arranged like this before.
    func moves(to sections: [[String]]) -> [Move] {
        let categories = expandedCategories
        // Without something between two categories there is no telling where one ends.
        guard sections.count == categories.count,
              categories.dropFirst().allSatisfy({ separator(before: $0.id, isFirst: false) != .none }) else { return [] }
        return moves(to: sections, in: categories.map(\.id))
    }

    /// The same where it is known which category each of the sections is, by its ID.
    func moves(to sections: [[String]], in categories: [String]) -> [Move] {
        let known = Dictionary(tiles.map { ($0.key, $0) }) { first, _ in first }
        var moves: [Move] = []
        for (category, keys) in zip(categories, sections) {
            let here = Set(keys)
            for key in keys {
                let from = known[key].flatMap { placement[$0.id] }
                guard from != category else { continue }
                // A group is moved as one. An app of it that is somewhere else by itself has left it.
                let group = known[key].flatMap(group).flatMap { group in
                    tiles(in: group).allSatisfy { here.contains($0.key) } ? group.id : nil
                }
                let isStillThere = categories.firstIndex { $0 == from }.map { sections[$0].contains(key) } ?? false
                moves.append(Move(key: key, from: from, to: category, group: isStillThere ? nil : group))
            }
        }
        return moves
    }

    /// Makes moves from the Dock itself here as well, but for apps that were given another place here since:
    /// what waits to be applied goes before them. Their apps come with the Dock's, in its order.
    public mutating func adopt(_ moves: [Move]) {
        let places = Dictionary(tiles.map { ($0.key, placement[$0.id]) }) { first, _ in first }
        for move in moves where places[move.key] ?? nil == move.from && categories.contains(where: { $0.id == move.to }) {
            settings.assignments[move.key] = move.to
            if let group = move.group, settings.grouped[move.key] == group {
                edit(group) { $0.category = move.to }
            } else {
                // It leaves its group, which stays where it was.
                settings.grouped[move.key] = nil
            }
        }
    }

    /// The apps in the order that is chosen here, with what was done in the Dock itself since it was `before`: those
    /// taken out there are gone, and those added or moved there are next to the same app of their category as in the
    /// Dock. An app that was taken out here, or given another category, stays that way. For after `adopt`.
    public func tiles(following dock: Arrangement, from before: Arrangement) -> [DockTile] {
        let chosen = Arrangement(tiles: tiles, settings: settings)
        let entries = Dictionary(dock.tiles.map { ($0.id, $0) }) { first, _ in first }
        let old = Set(before.tiles.map(\.id))
        var result = chosen.tiles.compactMap { entries[$0.id] ?? (old.contains($0.id) ? nil : $0) }
        let put = Set(dock.tiles.map(\.id).difference(from: before.tiles.map(\.id)).insertions.map { change in
            switch change { case .insert(_, let id, _), .remove(_, let id, _): id }
        })
        for (index, tile) in dock.tiles.enumerated() where put.contains(tile.id) {
            let category = dock.placement[tile.id]
            // Moved in the Dock, it has to be here still and in that category. New in the Dock, it may be here already.
            guard old.contains(tile.id) ? chosen.placement[tile.id] == category : chosen.placement[tile.id] == nil else { continue }
            result.removeAll { $0.id == tile.id }
            func place(of other: DockTile) -> Int? {
                guard dock.placement[other.id] == category, (chosen.placement[other.id] ?? category) == category else { return nil }
                return result.firstIndex { $0.id == other.id }
            }
            let end = dock.tiles[..<index].reversed().lazy.compactMap(place).first.map { $0 + 1 }
                ?? dock.tiles[(index + 1)...].lazy.compactMap(place).first
            result.insert(tile, at: end ?? result.endIndex)
        }
        return result
    }
}
