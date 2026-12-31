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
        arrangement.heldGroups = Set(categories.flatMap { groups(in: $0.id) }.map(\.id))
        heldCategories = Set(filledCategories.map(\.id))
        status = nil
    }

    /// Where a dragged app or group goes.
    enum Landing: Equatable {
        /// In front of the app or group `before`, or at the end of the category or of the group in it.
        case place(in: String, group: String? = nil, before: String? = nil)
        /// Only for an app: in a new group with this one, where that is.
        case merge(with: String)
        /// Only for an app: out of the Dock.
        case outside
    }

    /// Shows the arrangement with the app or group `id` at its landing.
    func preview(_ id: String, _ landing: Landing) {
        switch landing {
        case .place(let categoryID, let groupID, let itemID):
            guard dragOrigin != nil else { return }
            if let group = settings.groups.first(where: { $0.id == id }) {
                arrangement.place(group, in: categoryID, before: itemID)
            } else if let tile = tile(id), itemID != id {
                let target = arrangement.firstTile(of: itemID, besides: [id])
                arrangement.place(tile, in: categoryID, group: groupID, before: target)
            }
        case .merge(let otherID):
            guard dragOrigin != nil, let other = tile(otherID), let tile = tile(id), id != otherID,
                  let category = placement[otherID] else { return }
            startRenaming(arrangement.addGroup([other, tile], to: category))
        case .outside:
            arrangement.remove(id)
        }
    }

    func previewCategoryOrder(_ ids: [String]) {
        guard dragOrigin != nil else { return }
        arrangement.setCategoryOrder(ids)
    }

    /// Brings the other selected apps to where the dragged one went, around it in the order they had.
    /// A dragged app that stays where it was leaves them alone too.
    private func previewFollowers(_ ids: [String], of leadID: String) {
        guard let origin = dragOrigin, order != dragStart || settings != origin.arrangement.settings else { return }
        let followers = ids.filter { $0 != leadID }.compactMap(tile)
        guard placement[leadID] != nil else {
            // Out of the Dock, all of them.
            for follower in followers { arrangement.remove(follower.id) }
            return
        }
        let start = dragStart.flatMap { $0 }
        let leadIndex = start.firstIndex(of: leadID) ?? 0
        let before = followers.filter { (start.firstIndex(of: $0.id) ?? .max) < leadIndex }
        let after = followers.filter { (start.firstIndex(of: $0.id) ?? .max) >= leadIndex }
        arrangement.gather(before, after, around: leadID)
    }

    /// Keeps the previewed arrangement as one undoable step. The other selected apps, `followers`, first go
    /// where the dragged app `leadID` went.
    func endDrag(of leadID: String? = nil, with followers: [String] = []) {
        if let leadID, !followers.isEmpty { previewFollowers(followers, of: leadID) }
        guard let origin = dragOrigin else { return }
        dragOrigin = nil
        guard order != dragStart || settings != origin.arrangement.settings else { return }
        let name = if settings.groups.count > origin.arrangement.settings.groups.count {
            localized("建立子群組")
        } else if settings.groups != origin.arrangement.settings.groups {
            localized("移動子群組")
        } else if settings.categories != origin.arrangement.settings.categories {
            localized("移動類別")
        } else {
            localized("移動 app")
        }
        // Also pin the apps of new groups, so that automatic rules never take them out.
        let moved = tiles.filter { tile in
            placement[tile.id] != origin.arrangement.placement[tile.id]
                || settings.grouped[tile.key].map { $0 != origin.arrangement.settings.grouped[tile.key] } ?? false
        }
        if let leadID { sorting?.moved.formUnion([leadID] + followers) }
        recordUndo(name, from: origin)
        for tile in moved { arrangement.pin(tile) }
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
        arrangement.heldGroups = []
    }
}
