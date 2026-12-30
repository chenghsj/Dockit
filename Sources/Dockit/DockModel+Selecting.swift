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
        recordUndo(String(localized: "移動 \(count) 個 app", bundle: .shown))
        for tile in moved {
            if placement[tile.id] != categoryID { settings.assignments[tile.key] = categoryID }
            place(tile, in: categoryID, group: groupID, before: nil)
        }
        save()
        status = nil
    }

    func remove(tileIDs: [String]) {
        let removed = tileIDs.filter { id in tiles.contains { $0.id == id } }
        guard removed.count > 1 else {
            if let only = removed.first { remove(tileID: only) }
            selection.subtract(removed)
            return
        }
        let count = removed.count
        recordUndo(String(localized: "移除 \(count) 個 app", bundle: .shown))
        for id in removed { previewRemoval(tileID: id) }
        selection.subtract(removed)
        save()
        status = nil
    }

    /// Puts the apps in a new group, where the first of them is, and asks for its name.
    func group(tileIDs: [String]) {
        let members = tileIDs.compactMap { id in tiles.first { $0.id == id } }
        guard let first = members.first, let category = placement[first.id] else { return }
        recordUndo(localized("建立子群組"))
        let group = addGroup(members, to: category)
        for tile in members { settings.assignments[tile.key] = category }
        startRenaming(group)
        save()
        status = nil
    }

    /// Takes apps out of their groups. They stay in the category, after its other apps.
    func ungroup(tileIDs: [String]) {
        let grouped = tileIDs.compactMap { id in tiles.first { $0.id == id } }.filter { group(of: $0) != nil }
        guard !grouped.isEmpty else { return }
        recordUndo(localized("移出子群組"))
        for tile in grouped {
            guard let category = placement[tile.id] else { continue }
            place(tile, in: category, group: nil, before: nil)
        }
        save()
        status = nil
    }

    func isGrouped(_ ids: [String]) -> Bool {
        ids.contains { id in tiles.first { $0.id == id }.flatMap(group) != nil }
    }

    /// Moves apps one place towards the front or the back of their category or group.
    /// Selected neighbours move together, and what is already at the edge stays.
    func shift(tileIDs: [String], by offset: Int) {
        let chosen = Set(tileIDs)
        let ordered = boardCategories.flatMap { tiles(in: $0.id) }.filter { chosen.contains($0.id) }
        var isRecorded = false
        for tile in offset < 0 ? ordered : ordered.reversed() {
            guard let category = placement[tile.id] else { continue }
            let group = group(of: tile)
            let siblings = group.map { tiles(in: $0).map(\.id) } ?? items(in: category).map(\.id)
            guard let index = siblings.firstIndex(of: tile.id), siblings.indices.contains(index + offset),
                  !chosen.contains(siblings[index + offset]) else { continue }
            if !isRecorded {
                let count = ordered.count
                recordUndo(count == 1 ? String(localized: "移動「\(tile.label)」", bundle: .shown) : String(localized: "移動 \(count) 個 app", bundle: .shown))
                isRecorded = true
            }
            let following = offset < 0 ? index - 1 : index + 2
            let next = siblings.indices.contains(following) ? siblings[following] : nil
            place(tile, in: category, group: group?.id, before: group == nil ? firstTile(of: next) : next)
        }
        guard isRecorded else { return }
        save()
        status = nil
    }

    /// A new category with these apps in it.
    func addCategory(_ category: DockCategory, with tileIDs: [String]) {
        let moved = tileIDs.compactMap(tile)
        recordUndo(localized("新增類別"))
        let end = categories.firstIndex { $0.id == DockCategory.other.id } ?? categories.endIndex
        settings.categories.insert(category, at: end)
        for tile in moved {
            settings.assignments[tile.key] = category.id
            place(tile, in: category.id, group: nil, before: nil)
        }
        save()
        status = nil
    }
}
