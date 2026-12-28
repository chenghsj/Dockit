import AppKit
import DockitCore
import SwiftUI

// Where a dragged app or group would go, from where the pointer is.
extension Workspace {
    /// Nil when the app is already there, or the pointer is between places.
    func landing(for id: String, at pointer: CGPoint) -> WorkspaceDrag.Landing? {
        if geometry.libraryPane.contains(pointer) { return model.placement[id] == nil ? nil : .init() }
        if let chip = emptyCategory(at: pointer) {
            return model.placement[id] == chip.id ? nil : .init(category: chip.id)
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
        return .init(category: card.id, group: group.id, index: target)
    }

    /// A place outside the groups of a category: beside the app under the pointer, or after the last app
    /// or group that the pointer has passed, reading the category like a page.
    private func looseLanding(for id: String, at point: CGPoint, in category: String) -> WorkspaceDrag.Landing? {
        let items = model.items(in: category)
        let ids = items.map(\.id)
        let others = items.filter { $0.id != id }
        /// What follows the app now, to tell whether a place is a new one.
        let currentNext = ids.firstIndex(of: id).map { $0 + 1 < ids.count ? ids[$0 + 1] : nil }
        func landing(before next: String?) -> WorkspaceDrag.Landing? {
            if let currentNext, currentNext == next { return nil }
            return .init(category: category, next: next)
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
            guard let frame = frame(of: item) else { return nil }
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
            guard let frame = frame(of: item), let line = line(of: item), let pointerLine else { return true }
            return line < pointerLine || (line == pointerLine && point.x > (pastMiddle ? frame.midX : frame.maxX))
        }
    }

    /// The category without apps whose target is under `pointer`. Those are above the list and do not scroll.
    func emptyCategory(at pointer: CGPoint) -> DockCategory? {
        model.emptyBoardCategories.first { geometry.chips[$0.id]?.contains(pointer) ?? false }
    }

    /// Dropping an app right on the icon of another one outside any group puts both in a new group.
    func mergeTarget(for id: String, at point: CGPoint) -> String? {
        guard geometry.boardPane.contains(point) else { return nil }
        let place = point - geometry.boardOffset
        return model.boardCategories.lazy.flatMap { model.looseTiles(in: $0.id) }.first {
            $0.id != id && geometry.cells[$0.id].map(AppLabel.iconFrame)?.contains(place) ?? false
        }?.id
    }

    /// `point` is on the board.
    func aim(_ id: String, ofGroupAt point: CGPoint) {
        let category: String
        if let card = model.boardCategories.first(where: { geometry.cards[$0.id]?.contains(point) ?? false }) {
            category = card.id
        } else {
            return
        }
        let items = model.items(in: category)
        // On the name of the category: the end, for a group that comes from elsewhere.
        if CategoryCard.isBesideApps(point, of: geometry.cards[category]) {
            if !items.contains(where: { $0.id == id }) { model.previewMove(id, to: category, before: nil) }
            return
        }
        // In front of the first app or group that the pointer has not passed the middle of.
        let others = items.filter { $0.id != id }
        let hasPassed = passed(others, at: point, pastMiddle: true)
        let next = others.first { !hasPassed($0) }?.id
        let ids = items.map(\.id)
        let current = ids.firstIndex(of: id).map { $0 + 1 < ids.count ? ids[$0 + 1] : nil }
        if current == nil || current != .some(next) { model.previewMove(id, to: category, before: next) }
    }

    func landingFrame(of item: WorkspaceDrag.Item) -> CGRect? {
        let board = geometry.boardOffset
        switch item {
        case .category(let category):
            return geometry.cards[category.id]?.offsetBy(dx: board.width, dy: board.height)
        case .group(let group):
            let category = model.settings.groups.first { $0.id == group.id }?.category
            let isOnCard = model.boardCategories.contains { $0.id == category }
            return isOnCard ? geometry.groups[group.id]?.offsetBy(dx: board.width, dy: board.height)
                : category.flatMap { geometry.chips[$0] }
        case .app(let tile):
            if let category = model.placement[tile.id] {
                let isOnCard = model.boardCategories.contains { $0.id == category }
                return isOnCard ? geometry.cells[tile.id]?.offsetBy(dx: board.width, dy: board.height)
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
