import DockitCore
import SwiftUI

// What is under the pointer, and where a dragged item would go from there.
extension BoardDrag {
    /// What a press at `point` would pick up, and where that is in the workspace.
    /// `search` is what the list of other apps is narrowed down to.
    func item(at point: CGPoint, search: String) -> (WorkspaceDrag.Item, CGRect)? {
        // The bar with commands is over the board, and nothing under it is meant.
        guard !geometry.selectionBar.contains(point) else { return nil }
        if geometry.libraryList.contains(point) {
            let offset = geometry.libraryOffset
            return model.library(matching: search).lazy.compactMap { tile in
                self.geometry.libraryCells[tile.id].map { (.app(tile), $0.offsetBy(dx: offset.width, dy: offset.height)) }
            }.first { $0.1.contains(point) }
        }
        guard geometry.boardPane.contains(point) else { return nil }
        let place = point - geometry.boardOffset
        if let tile = model.tiles.first(where: { geometry.cells[$0.id]?.contains(place) ?? false }) {
            return (.app(tile), onBoard(geometry.cells[tile.id]) ?? .zero)
        }
        if let group = model.boardCategories.lazy.flatMap({ self.model.groups(in: $0.id) })
            .first(where: { AppGroupBox<EmptyView>.isHeader(place, of: self.geometry.groups[$0.id]) }) {
            return (.group(group), onBoard(geometry.groups[group.id]) ?? .zero)
        }
        if let category = model.boardCategories.first(where: { CategoryCard.isHeader(place, of: geometry.cards[$0.id]) }) {
            return (.category(category), onBoard(geometry.cards[category.id]) ?? .zero)
        }
        return nil
    }

    /// Nil when the app is already there, or the pointer is between places.
    func landing(for id: String, at pointer: CGPoint) -> DockModel.Landing? {
        if geometry.libraryPane.contains(pointer) { return model.placement[id] == nil ? nil : .outside }
        if let chip = emptyCategory(at: pointer) {
            return model.placement[id] == chip.id ? nil : .place(in: chip.id)
        }
        guard geometry.boardPane.contains(pointer) else { return nil }
        let point = pointer - geometry.boardOffset
        guard let card = model.boardCategories.first(where: { geometry.cards[$0.id]?.contains(point) ?? false })
        else { return nil }
        let group = model.groups(in: card.id).first { geometry.groups[$0.id]?.contains(point) ?? false }
        guard let group else { return looseLanding(for: id, at: point, in: card.id) }
        let ids = model.tiles(in: group).map(\.id)
        let current = ids.firstIndex(of: id)
        let end = current == nil ? ids.count : ids.count - 1
        var target: Int?
        if let over = ids.firstIndex(where: { geometry.cells[$0]?.contains(point) ?? false }) {
            let isRightHalf = point.x > geometry.cells[ids[over]]?.midX ?? 0
            if current != nil {
                // Nothing merges inside a group, so there it takes the place of the app under the pointer.
                target = over
            } else {
                // Go to the nearer side.
                target = over + (isRightHalf ? 1 : 0)
            }
        } else if current == nil {
            target = end
        } else if let last = ids.last.flatMap({ geometry.cells[$0] }),
                  point.y > last.maxY || (point.y > last.minY && point.x > last.maxX) {
            target = end
        }
        guard let target, target != current else { return nil }
        let others = ids.filter { $0 != id }
        return .place(in: card.id, group: group.id, before: others.indices.contains(target) ? others[target] : nil)
    }

    /// A place outside the groups of a category: beside the app under the pointer, or after the last app
    /// or group that the pointer has passed, reading the category like a page.
    private func looseLanding(for id: String, at point: CGPoint, in category: String) -> DockModel.Landing? {
        let items = model.items(in: category)
        let ids = items.map(\.id)
        let others = items.filter { $0.id != id }
        /// What follows the app now, to tell whether a place is a new one.
        let currentNext = ids.firstIndex(of: id).map { $0 + 1 < ids.count ? ids[$0 + 1] : nil }
        func landing(before next: String?) -> DockModel.Landing? {
            if let currentNext, currentNext == next { return nil }
            return .place(in: category, before: next)
        }
        // On the name of the category: the end, for an app that comes from elsewhere.
        guard !CategoryCard.isBesideApps(point, of: geometry.cards[category]) else {
            return currentNext == nil ? landing(before: nil) : nil
        }
        if let over = items.first(where: { geometry.cells[$0.id]?.contains(point) ?? false }) {
            guard over.id != id else { return nil }
            let isRightHalf = point.x > geometry.cells[over.id]?.midX ?? 0
            let following = others.firstIndex { $0.id == over.id }.flatMap { $0 + 1 < others.count ? others[$0 + 1].id : nil }
            return landing(before: isRightHalf ? following : over.id)
        }
        let hasPassed = passed(others, at: point, pastMiddle: false)
        return landing(before: others.first { !hasPassed($0) }?.id)
    }

    private func frame(of item: DockModel.Item) -> CGRect? {
        switch item {
        case .tile(let tile): geometry.cells[tile.id]
        case .group(let group): geometry.groups[group.id]
        }
    }

    /// Tells whether the pointer is after an item, reading the category like a page.
    /// With `pastMiddle`, the right half of an item counts as after it.
    ///
    /// The line counts and not the item's own frame, since a group is taller than the apps beside it:
    /// it is dragged by its name, which is above them.
    private func passed(_ items: [DockModel.Item], at point: CGPoint, pastMiddle: Bool) -> (DockModel.Item) -> Bool {
        /// The apps of a line are at the same height, also those inside its groups.
        func line(of item: DockModel.Item) -> CGFloat? {
            guard let frame = self.frame(of: item) else { return nil }
            if case .group = item { return (frame.minY + CategoryCard.groupLead).rounded() }
            return frame.minY.rounded()
        }
        var bottoms: [CGFloat: CGFloat] = [:]
        for item in items {
            guard let line = line(of: item), let frame = frame(of: item) else { continue }
            bottoms[line] = max(bottoms[line] ?? 0, frame.maxY)
        }
        let pointerLine = bottoms.keys.sorted().first { point.y <= bottoms[$0] ?? 0 }
        return { item in
            guard let frame = self.frame(of: item), let line = line(of: item), let pointerLine else { return true }
            return line < pointerLine || (line == pointerLine && point.x > (pastMiddle ? frame.midX : frame.maxX))
        }
    }

    /// The category without apps whose target is under `pointer`. Those are above the list and do not scroll.
    private func emptyCategory(at pointer: CGPoint) -> DockCategory? {
        model.emptyBoardCategories.first { geometry.chips[$0.id]?.contains(pointer) ?? false }
    }

    /// Dropping an app right on the icon of another one outside any group puts both in a new group.
    func mergeTarget(for id: String, at point: CGPoint) -> String? {
        guard geometry.boardPane.contains(point) else { return nil }
        let place = point - geometry.boardOffset
        return model.boardCategories.lazy.flatMap { self.model.looseTiles(in: $0.id) }.first {
            $0.id != id && self.geometry.cells[$0.id].map(AppLabel.iconFrame)?.contains(place) ?? false
        }?.id
    }

    /// For a group. Nil when it is already there, or the pointer is between places.
    func groupLanding(for id: String, at pointer: CGPoint) -> DockModel.Landing? {
        if let chip = emptyCategory(at: pointer) {
            let current = model.settings.groups.first { $0.id == id }?.category
            return current == chip.id ? nil : .place(in: chip.id)
        }
        guard geometry.boardPane.contains(pointer) else { return nil }
        let point = pointer - geometry.boardOffset
        guard let category = model.boardCategories.first(where: { geometry.cards[$0.id]?.contains(point) ?? false })?.id
        else { return nil }
        let items = model.items(in: category)
        // On the name of the category: the end, for a group that comes from elsewhere.
        if CategoryCard.isBesideApps(point, of: geometry.cards[category]) {
            return items.contains { $0.id == id } ? nil : .place(in: category)
        }
        // In front of the first app or group that the pointer has not passed the middle of.
        let others = items.filter { $0.id != id }
        let hasPassed = passed(others, at: point, pastMiddle: true)
        let next = others.first { !hasPassed($0) }?.id
        let ids = items.map(\.id)
        let current = ids.firstIndex(of: id).map { $0 + 1 < ids.count ? ids[$0 + 1] : nil }
        return current == nil || current != .some(next) ? .place(in: category, before: next) : nil
    }

    /// The categories on the board with the dragged one where the pointer is. Nil when it is already there.
    func categoryOrder(moving id: String, of drag: WorkspaceDrag) -> [String]? {
        var order = model.boardCategories.map(\.id)
        guard geometry.boardPane.contains(drag.pointer), let from = order.firstIndex(of: id),
              let to = WorkspaceDrag.slot(at: drag.pointer - geometry.boardOffset, in: drag.slots),
              from != to else { return nil }
        order.remove(at: from)
        order.insert(id, at: to)
        return order
    }

    /// From the board's own content to the workspace.
    func onBoard(_ frame: CGRect?) -> CGRect? {
        let offset = geometry.boardOffset
        return frame?.offsetBy(dx: offset.width, dy: offset.height)
    }

    /// Where a dropped item is now that the board has made room for it.
    func landingFrame(of item: WorkspaceDrag.Item) -> CGRect? {
        switch item {
        case .category(let category):
            return onBoard(geometry.cards[category.id])
        case .group(let group):
            let category = model.settings.groups.first { $0.id == group.id }?.category
            let isOnCard = model.boardCategories.contains { $0.id == category }
            return isOnCard ? onBoard(geometry.groups[group.id])
                : category.flatMap { geometry.chips[$0] }
        case .app(let tile):
            if let category = model.placement[tile.id] {
                let isOnCard = model.boardCategories.contains { $0.id == category }
                return isOnCard ? onBoard(geometry.cells[tile.id])
                    : geometry.chips[category]
            }
            // Its place in the list may be scrolled out of view.
            let list = geometry.libraryOffset
            return geometry.libraryCells[tile.id]?.offsetBy(dx: list.width, dy: list.height)
                .intersects(geometry.libraryList) == true
                ? geometry.libraryCells[tile.id]?.offsetBy(dx: list.width, dy: list.height) : nil
        }
    }
}
