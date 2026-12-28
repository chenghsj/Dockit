import AppKit
import DockitCore

// A drag previews its result as it goes, and becomes one step to undo when it ends.
extension DockModel {
    // MARK: Dragging

    /// The categories with apps: first those whose apps are in the Dock one by one, in its order,
    /// then those that are a folder on its right side.
    var boardCategories: [DockCategory] {
        let shown = heldCategories.map { held in categories.filter { held.contains($0.id) } } ?? filledCategories
        return shown.filter { !settings.collapsed.contains($0.id) } + shown.filter { settings.collapsed.contains($0.id) }
    }
    var emptyBoardCategories: [DockCategory] {
        let board = Set(boardCategories.map(\.id))
        return categories.filter { !board.contains($0.id) }
    }

    private var order: [[String]] { categories.map { tiles(in: $0.id).map(\.id) } }

    func beginDrag() {
        endRenaming()
        dragOrigin = snapshot
        dragStart = order
        heldGroups = Set(categories.flatMap { groups(in: $0.id) }.map(\.id))
        heldCategories = Set(filledCategories.map(\.id))
        status = nil
    }

    /// `index` counts the other apps in the group, or in the category outside its groups.
    func previewMove(tileID: String, to categoryID: String, group groupID: String? = nil, at index: Int) {
        guard dragOrigin != nil, let tile = tile(tileID) else { return }
        let group = settings.groups.first { $0.id == groupID }
        let others = (group.map(tiles) ?? looseTiles(in: categoryID)).filter { $0.id != tileID }
        place(tile, in: categoryID, group: groupID, before: others.indices.contains(index) ? others[index].id : nil)
    }

    /// Puts two apps in a new group, where the second one is.
    func previewMerge(tileID: String, with otherID: String) {
        guard dragOrigin != nil, let other = tile(otherID), let tile = tile(tileID), tileID != otherID,
              let category = placement[otherID] else { return }
        startRenaming(addGroup([other, tile], to: category))
    }

    /// Outside any group, in front of the app or group `itemID`, or at the end of the category.
    func previewMove(tileID: String, to categoryID: String, before itemID: String?) {
        guard dragOrigin != nil, let tile = tile(tileID), itemID != tileID else { return }
        place(tile, in: categoryID, group: nil, before: firstTile(of: itemID, besides: [tileID]))
    }

    /// In front of the app or group `itemID`, or at the end of the category.
    func previewMove(_ groupID: String, to categoryID: String, before itemID: String?) {
        guard dragOrigin != nil, let group = settings.groups.first(where: { $0.id == groupID }) else { return }
        place(group, in: categoryID, before: itemID)
    }

    /// `index` counts the category's other items.
    func previewMove(_ groupID: String, to categoryID: String, at index: Int) {
        let others = items(in: categoryID).filter { $0.id != groupID }
        previewMove(groupID, to: categoryID, before: others.indices.contains(index) ? others[index].id : nil)
    }

    func previewRemoval(tileID: String) {
        if let tile = tiles.first(where: { $0.id == tileID }) { settings.grouped[tile.key] = nil }
        tiles.removeAll { $0.id == tileID }
        placement[tileID] = nil
    }

    func previewCategoryOrder(_ ids: [String]) {
        guard dragOrigin != nil else { return }
        setCategoryOrder(ids)
    }

    /// Brings the other selected apps to where the dragged one went, around it in the order they had.
    /// A dragged app that stays where it was leaves them alone too.
    func previewFollowers(_ ids: [String], of leadID: String) {
        guard let origin = dragOrigin, order != dragStart || settings != origin.settings else { return }
        let followers = ids.filter { $0 != leadID }.compactMap(tile)
        guard let lead = tile(leadID), let category = placement[leadID] else {
            // Out of the Dock, all of them.
            for follower in followers { previewRemoval(tileID: follower.id) }
            return
        }
        let groupID = group(of: lead)?.id
        let start = dragStart.flatMap { $0 }
        let leadIndex = start.firstIndex(of: leadID) ?? 0
        let before = followers.filter { (start.firstIndex(of: $0.id) ?? .max) < leadIndex }
        let after = followers.filter { (start.firstIndex(of: $0.id) ?? .max) >= leadIndex }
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

    /// Keeps the previewed arrangement as one undoable step.
    func endDrag() {
        guard let origin = dragOrigin else { return }
        dragOrigin = nil
        guard order != dragStart || settings != origin.settings else { return }
        let name = if settings.groups.count > origin.settings.groups.count {
            localized("建立子群組")
        } else if settings.groups != origin.settings.groups {
            localized("移動子群組")
        } else if settings.categories != origin.settings.categories {
            localized("移動類別")
        } else {
            localized("移動 app")
        }
        // Also pin the apps of new groups, so that automatic rules never take them out.
        let moved = tiles.filter { tile in
            placement[tile.id] != origin.placement[tile.id]
                || settings.grouped[tile.key].map { $0 != origin.settings.grouped[tile.key] } ?? false
        }
        recordUndo(name, from: origin)
        for tile in moved { settings.assignments[tile.key] = placement[tile.id] }
        save()
    }

    func cancelDrag() {
        guard let origin = dragOrigin else { return }
        restore(origin)
    }

    /// Lets emptied categories leave the board once the dragged item has settled.
    func releaseBoard() {
        guard dragOrigin == nil else { return }
        heldCategories = nil
        heldGroups = []
    }
}
