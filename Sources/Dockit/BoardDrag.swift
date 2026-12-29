import DockitCore
import Foundation
import Observation

/// A drag on the board, from the press to the release: what is picked up, where it would land, and what the
/// model is told along the way. The view says where the pointer is and when, and draws `drag`.
@MainActor @Observable
final class BoardDrag {
    /// What is being dragged, or still slides into its place. Nil when nothing is.
    private(set) var drag: WorkspaceDrag?

    @ObservationIgnored let model: DockModel
    @ObservationIgnored let geometry: WorkspaceGeometry
    /// Makes a change that the board shows as a movement. How it moves is up to the view.
    @ObservationIgnored private let animated: (() -> Void) -> Void
    /// Where the press was whose drag was cancelled. The button may still be down.
    @ObservationIgnored private var cancelledStart: CGPoint?
    /// Where the app was that the dropped one merged with. The two are elsewhere once they share a group.
    @ObservationIgnored private var mergeFrame: CGRect?

    init(model: DockModel, geometry: WorkspaceGeometry, animated: @escaping (() -> Void) -> Void = { $0() }) {
        self.model = model
        self.geometry = geometry
        self.animated = animated
    }

    /// Whether something follows the pointer, and not only slides into its place.
    var isHeld: Bool { drag?.isSettling == false }

    // MARK: From the press to the release

    /// The pointer is at `point`, with the button down since `start`. A new press first picks up what is there.
    /// `search` is what the list of other apps is narrowed down to.
    func move(from start: CGPoint, to point: CGPoint, at now: ContinuousClock.Instant, search: String = "") {
        guard start != cancelledStart else { return }
        if drag?.startLocation != start { begin(at: start, search: search) }
        guard drag != nil else { return }
        drag?.move(to: point)
        aim(at: now)
    }

    /// The pointer has stayed where it is. Some places only count after a moment there.
    func wait(until now: ContinuousClock.Instant) {
        if drag?.pending != nil || drag?.hovered != nil { aim(at: now) }
    }

    /// Previews the drop at the pointer. Anywhere else, the last preview stays.
    /// The view only asks for this itself when the board has scrolled under the pointer.
    func aim(at now: ContinuousClock.Instant) {
        guard let drag else { return }
        animated {
            switch drag.item {
            case .app(let tile):
                aim(tile, of: drag, at: now)
            case .group(let group):
                if let landing = groupLanding(for: group.id, at: drag.pointer) { model.preview(group.id, landing) }
            case .category(let category):
                if let order = categoryOrder(moving: category.id, of: drag) { model.previewCategoryOrder(order) }
            }
        }
    }

    /// Drops the item, which ends the drag as one step to undo. What is left is to slide it to `landingOrigin`
    /// and to call `finish()`. Returns where the drag started, for `isCurrent`, or nil if nothing was held.
    func release() -> CGPoint? {
        guard let drag, !drag.isSettling else { return nil }
        mergeFrame = nil
        animated {
            if let id = drag.appID, let target = drag.mergeTarget {
                mergeFrame = onBoard(geometry.cells[target])
                model.preview(id, .merge(with: target))
                self.drag?.mergeTarget = nil
                self.drag?.hovered = nil
            } else if let id = drag.appID, let landing = drag.pending?.landing {
                model.preview(id, landing)
            }
            model.endDrag(of: drag.appID, with: drag.followers)
        }
        self.drag?.isSettling = true
        return drag.startLocation
    }

    /// Whether the drag that started at `start` is still the one here, since a new one can begin while it settles.
    func isCurrent(_ start: CGPoint) -> Bool { drag?.startLocation == start }

    /// Where the dropped item goes, once the others have taken their final places. Nil when that is out of view.
    var landingOrigin: CGPoint? {
        guard let drag, let target = mergeFrame ?? landingFrame(of: drag.item) else { return nil }
        return CGPoint(x: target.midX - drag.startFrame.width / 2, y: target.minY)
    }

    func slide(to origin: CGPoint) { drag?.origin = origin }

    /// Puts everything back. The rest of the same press does nothing.
    func cancel() {
        guard let drag, !drag.isSettling else { return }
        cancelledStart = drag.startLocation
        animated { model.cancelDrag() }
        finish()
    }

    /// Puts the item down.
    func finish() {
        guard drag != nil else { return }
        // Only needed when a new drag starts early. Otherwise the drag has already ended.
        model.endDrag()
        drag = nil
        animated { model.releaseBoard() }
    }

    // MARK: Steps

    private func begin(at point: CGPoint, search: String) {
        finish()
        guard let (item, frame) = item(at: point, search: search) else { return }
        // A selected app takes the other selected ones along. Any other app becomes the selection.
        var followers: [String] = []
        if case .app(let tile) = item, model.placement[tile.id] != nil {
            if model.selection.contains(tile.id) {
                followers = model.selectedTiles.map(\.id).filter { $0 != tile.id }
            } else {
                model.select(tile.id)
            }
        } else {
            model.clearSelection()
        }
        model.beginDrag()
        drag = WorkspaceDrag(
            item: item, startedInDock: geometry.boardPane.contains(point), startLocation: point, startFrame: frame,
            slots: model.boardCategories.map { geometry.cards[$0.id] ?? .null },
            heights: geometry.cards.mapValues(\.height), pointer: point, origin: frame.origin, followers: followers
        )
    }

    private func aim(_ tile: DockTile, of drag: WorkspaceDrag, at now: ContinuousClock.Instant) {
        // On an icon, the two only merge once the pointer has stayed there. Passing over it,
        // or dropping early, is a move to the nearer side.
        let hovered = mergeTarget(for: tile.id, at: drag.pointer)
        var target: String?
        if hovered != drag.hovered?.target {
            self.drag?.hovered = hovered.map { ($0, now) }
        } else if let since = drag.hovered?.since, since.duration(to: now) >= WorkspaceDrag.mergeDelay {
            target = hovered
        }
        if target != drag.mergeTarget { self.drag?.mergeTarget = target }
        guard target == nil, let landing = landing(for: tile.id, at: drag.pointer) else {
            if drag.pending != nil { self.drag?.pending = nil }
            return
        }
        // Wait a moment before others make room. On an icon they stay until the drop: the app
        // under the pointer must not get out of the way while it may still be merged with.
        if drag.pending?.landing != landing {
            self.drag?.pending = (landing, now)
        } else if hovered == nil, let since = drag.pending?.since, since.duration(to: now) >= WorkspaceDrag.landingDelay {
            self.drag?.pending = nil
            model.preview(tile.id, landing)
        }
    }
}
