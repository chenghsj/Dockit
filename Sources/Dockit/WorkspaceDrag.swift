import DockitCore
import Foundation

/// An app, group or category being dragged. Positions are in the workspace unless noted.
struct WorkspaceDrag {
    /// Where a dragged app goes. Without a category, it leaves the Dock.
    struct Landing: Equatable {
        var category: String?
        var group: String?
        var index = 0
        /// For a place outside any group: the app or group that follows, or nil at the end of the category.
        var next: String?
    }

    enum Item {
        case app(DockTile), group(AppGroup), category(DockCategory)
    }

    let item: Item
    let startedInDock: Bool
    /// Identifies the gesture, since a new one can begin while this one settles.
    let startLocation: CGPoint
    let startFrame: CGRect
    /// Where cards were on the board at the start. Cards differ in height, so aiming at their
    /// moving positions would make them swap back and forth under a still pointer.
    let slots: [CGRect]
    /// Cards keep at least this height, so the board does not shift while an app is out of them.
    let heights: [String: CGFloat]
    var pointer: CGPoint
    var origin: CGPoint
    var isSettling = false
    /// How long the pointer stays on an app's icon before the two merge. Dropped sooner, the app goes beside it.
    static let mergeDelay = Duration.milliseconds(400)

    /// The app that will share a new group with the dragged one.
    var mergeTarget: String?
    /// The other selected apps, which go where the dragged one goes when it is dropped.
    var followers: [String] = []
    /// The app whose icon the pointer is on, and since when.
    var hovered: (target: String, since: ContinuousClock.Instant)?
    /// Where the app will go if the pointer stays a moment.
    var pending: (landing: Landing, since: ContinuousClock.Instant)?

    var appID: String? {
        if case .app(let tile) = item { tile.id } else { nil }
    }

    mutating func move(to point: CGPoint) {
        pointer = point
        origin = CGPoint(x: startFrame.minX + point.x - startLocation.x, y: startFrame.minY + point.y - startLocation.y)
    }

    static func slot(at point: CGPoint, in slots: [CGRect]) -> Int? {
        if let index = slots.firstIndex(where: { $0.contains(point) }) { return index }
        // Past the last card means the end.
        guard let last = slots.last else { return nil }
        let isAfterLast = point.y > last.maxY || (point.y >= last.minY && point.x > last.maxX)
        return isAfterLast ? slots.count - 1 : nil
    }
}
