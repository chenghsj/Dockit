import AppKit
import DockitCore

// Which apps the next command is for, and the commands that take several of them at once.
// Each command is one step to undo, however many apps it moves.
extension DockModel {
    enum SelectionChange {
        /// Only this app.
        case replace
        /// In or out, leaving the others as they are.
        case toggle
        /// Everything from where the selection started up to this app.
        case extend
    }

    /// The apps on the board, as they read: one category after the other.
    var boardOrder: [String] { boardCategories.flatMap { tiles(in: $0.id).map(\.id) } }

    /// The selected apps that are in the Dock, in the order of the board.
    var selectedTiles: [DockTile] {
        guard !selection.isEmpty else { return [] }
        return boardCategories.flatMap { tiles(in: $0.id) }.filter { selection.contains($0.id) }
    }

    func select(_ id: String, _ change: SelectionChange = .replace) {
        endRenaming()
        let order = boardOrder
        switch change {
        case .extend:
            if let anchor = selectionAnchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
                selection = Set(order[min(from, to)...max(from, to)])
                return
            }
            fallthrough
        case .replace:
            selection = [id]
        case .toggle:
            selection.formSymmetricDifference([id])
        }
        selectionAnchor = selection.contains(id) ? id : selectedTiles.last?.id
    }

    func clearSelection() {
        guard !selection.isEmpty || selectionAnchor != nil else { return }
        selection = []
        selectionAnchor = nil
    }

    /// Every app in the categories that have a selected one, or every app when nothing is selected.
    func selectAll() {
        let chosen = Set(selectedTiles.compactMap { placement[$0.id] })
        let categories = boardCategories.filter { chosen.isEmpty || chosen.contains($0.id) }
        selection = Set(categories.flatMap { tiles(in: $0.id).map(\.id) })
        selectionAnchor = selectedTiles.first?.id
    }

    /// Selects the app before or after the selected one. Returns it, to bring it into view.
    @discardableResult
    func stepSelection(by offset: Int) -> String? {
        let order = boardOrder
        guard !order.isEmpty else { return nil }
        let chosen = selectedTiles.map(\.id)
        let current = (offset < 0 ? chosen.first : chosen.last).flatMap { order.firstIndex(of: $0) }
        let next = current.map { min(max($0 + offset, 0), order.count - 1) } ?? (offset < 0 ? order.count - 1 : 0)
        select(order[next])
        return order[next]
    }

    /// Selects the app at the same place in the category above or below.
    @discardableResult
    func stepSelection(byCategories offset: Int) -> String? {
        let rows = boardCategories.map { tiles(in: $0.id).map(\.id) }
        let chosen = selectedTiles.map(\.id)
        guard let id = offset < 0 ? chosen.first : chosen.last,
              let row = rows.firstIndex(where: { $0.contains(id) }), let column = rows[row].firstIndex(of: id),
              rows.indices.contains(row + offset), let last = rows[row + offset].indices.last
        else { return chosen.isEmpty ? stepSelection(by: offset) : nil }
        let next = rows[row + offset][min(column, last)]
        select(next)
        return next
    }

    /// What a command from an app's own menu is for: the whole selection, if the app is part of it.
    func targets(of id: String) -> [String] {
        selection.contains(id) ? selectedTiles.map(\.id) : [id]
    }

    // MARK: Commands for several apps

    /// To the end of the category, in the order given, outside any group unless one is named.
    func move(tileIDs: [String], to categoryID: String, group groupID: String? = nil) {
        let moved = tileIDs.compactMap(tile)
        guard moved.count > 1 else {
            if let only = moved.first { move(tileID: only.id, to: categoryID, group: groupID) }
            return
        }
        let count = moved.count
        change(String(localized: "移動 \(count) 個 app", bundle: .shown)) {
            for tile in moved { $0.move(tile, to: categoryID, group: groupID) }
        }
    }

    func remove(tileIDs: [String]) {
        let removed = tileIDs.filter { id in tiles.contains { $0.id == id } }
        guard removed.count > 1 else {
            if let only = removed.first { remove(tileID: only) }
            selection.subtract(removed)
            return
        }
        let count = removed.count
        change(String(localized: "移除 \(count) 個 app", bundle: .shown)) {
            for id in removed { $0.remove(id) }
        }
        selection.subtract(removed)
    }

    /// Puts the apps in a new group, where the first of them is, and asks for its name.
    func group(tileIDs: [String]) {
        let members = tileIDs.compactMap { id in tiles.first { $0.id == id } }
        guard let first = members.first, let category = placement[first.id] else { return }
        endRenaming()
        var group: AppGroup?
        change(localized("建立子群組")) {
            group = $0.addGroup(members, to: category)
            for tile in members { $0.pin(tile) }
        }
        if let group { startRenaming(group) }
    }

    /// Takes apps out of their groups. They stay in the category, after its other apps.
    func ungroup(tileIDs: [String]) {
        let grouped = tileIDs.compactMap { id in tiles.first { $0.id == id } }.filter { group(of: $0) != nil }
        guard !grouped.isEmpty else { return }
        change(localized("移出子群組")) {
            for tile in grouped {
                if let category = $0.placement[tile.id] { $0.move(tile, to: category) }
            }
        }
    }

    func isGrouped(_ ids: [String]) -> Bool {
        ids.contains { id in tiles.first { $0.id == id }.flatMap(group) != nil }
    }

    /// Moves apps one place towards the front or the back of their category or group.
    /// Selected neighbours move together, and what is already at the edge stays.
    func shift(tileIDs: [String], by offset: Int) {
        let chosen = Set(tileIDs)
        let ordered = boardCategories.flatMap { tiles(in: $0.id) }.filter { chosen.contains($0.id) }
        sorting?.moved.formUnion(chosen)
        let count = ordered.count
        let name = count == 1 ? String(localized: "移動「\(ordered[0].label)」", bundle: .shown)
            : String(localized: "移動 \(count) 個 app", bundle: .shown)
        change(name) { arrangement in
            for tile in offset < 0 ? ordered : ordered.reversed() {
                guard let category = arrangement.placement[tile.id] else { continue }
                let group = arrangement.group(of: tile)
                let siblings = group.map { arrangement.tiles(in: $0).map(\.id) } ?? arrangement.items(in: category).map(\.id)
                guard let index = siblings.firstIndex(of: tile.id), siblings.indices.contains(index + offset),
                      !chosen.contains(siblings[index + offset]) else { continue }
                let following = offset < 0 ? index - 1 : index + 2
                let next = siblings.indices.contains(following) ? siblings[following] : nil
                arrangement.move(tile, to: category, group: group?.id, before: group == nil ? arrangement.firstTile(of: next) : next)
            }
        }
    }

    /// A new category with these apps in it.
    func addCategory(_ category: DockCategory, with tileIDs: [String]) {
        let moved = tileIDs.compactMap(tile)
        change(localized("新增類別")) {
            $0.save(category)
            for tile in moved { $0.move(tile, to: category.id) }
        }
    }
}
