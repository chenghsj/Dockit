import DockPopup
import DockitCore
import Foundation

/// Works out where everything is in the Dock. macOS does not tell, not even with permission to control
/// single apps, but the Dock is regular: a centered row with one size for all.
struct DockGeometry: Equatable {
    struct Item: Equatable {
        let url: URL
        let frame: CGRect
    }

    /// Items reach down to the edge of the screen, like the area that takes clicks.
    /// The visible bar, in the coordinates of `NSScreen`.
    let bar: CGRect
    let items: [Item]
    /// Between places on the screen, which all of these are, and places at this Dock. Those are what everything
    /// about it is worked out in: along the Dock, and in from the screen's edge.
    let axes: DockAxes
    /// The middle of a gap after the last app, when running apps without a place of their own follow it.
    /// A wide gap is several side by side, and counts as one.
    let runningGap: CGFloat?
    /// The Dock's gaps between items, as far in from the screen's edge as the items. Gaps side by side are one.
    var spaces: [CGRect]
    /// Where the pictures of items that are growing under the pointer are, to within about a point: these
    /// reach beyond the bar, where nothing may be drawn over them. See `DockGeometry.init(measure:)`.
    var grown: [CGRect] = []
    /// The Dock's own line in front of the apps it suggests and those that were open lately, when it has
    /// that part: the middle of the line's place. And the gaps with that place among them.
    var recentsLine: CGRect?
    var spacesWithRecents: [CGRect] = []
    /// Lines of the Dock's own that are in a gap where it is cut, and so under the cover whatever room
    /// the blocks on both sides take. See `cut(atRecents:)`.
    var ownLines: [CGRect] = []

    /// `extras` counts running apps without a place of their own, which come after the others.
    /// Nil when the row is too long, because the Dock then shrinks by an amount only it knows.
    init?(contents: DockContents, extras: Int, tileSize: CGFloat, screen: CGRect) {
        let pitch = tileSize + 4
        let separator = pitch * 0.45
        let padding = 8.0
        let entries = contents.entries
        func width(_ entry: DockEntry) -> CGFloat {
            switch entry {
            case .smallSpacer: pitch / 2
            case .spacer, .item: pitch
            }
        }
        // Finder comes first, and the Trash last.
        let row = pitch * CGFloat(extras + contents.others.count + 2) + separator + entries.map(width).reduce(0, +)
        guard row + 4 * padding < screen.width else { return nil }
        let height = tileSize + 20
        bar = CGRect(x: screen.midX - row / 2 - padding, y: screen.minY + Self.barMargin, width: row + 2 * padding, height: height)
        var x = screen.midX - row / 2 + pitch
        var items: [Item] = []
        var spaces: [CGRect] = []
        for entry in entries {
            let width = width(entry)
            let frame = CGRect(x: x, y: screen.minY, width: width, height: height + Self.barMargin)
            switch entry {
            case .item(let url?): items.append(Item(url: url, frame: frame))
            case .item(nil): break
            case .spacer, .smallSpacer: spaces.append(frame)
            }
            x += width
        }
        self.items = items
        self.spaces = Self.joined(spaces)
        axes = DockAxes(side: .bottom, screen: screen)
        let last = entries.reversed().prefix { $0.isGap }.map(width).reduce(0, +)
        runningGap = last > 0 && extras > 0 ? x - last / 2 : nil
    }

    /// Frames that touch, as one.
    static func joined(_ frames: [CGRect]) -> [CGRect] {
        frames.reduce(into: []) { joined, frame in
            if let last = joined.last, last.insetBy(dx: -0.5, dy: -0.5).intersects(frame) {
                joined[joined.count - 1] = last.union(frame)
            } else {
                joined.append(frame)
            }
        }
    }
}
