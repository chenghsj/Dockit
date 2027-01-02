import DockPopup
import DockitCore
import Foundation

/// Works out where everything is in the Dock. macOS does not tell, not even with permission to control
/// single apps, but the Dock is regular: a centered row with one size for all.
struct DockGeometry: Equatable {
    struct Item: Equatable {
        let url: URL
        /// Where that is, in the one way of writing it that places are compared by. Worked out once for each time
        /// the Dock is read: what is drawn goes by it for every item, as often as the screen is drawn.
        let path: String
        var frame: CGRect

        init(url: URL, frame: CGRect) {
            (self.url, self.frame) = (url, frame)
            path = url.standardizedFileURL.path
        }
    }

    /// Items reach down to the edge of the screen, like the area that takes clicks.
    /// The visible bar, in the coordinates of `NSScreen`.
    var bar: CGRect
    var items: [Item]
    /// Between places on the screen, which all of these are, and places at this Dock. Those are what everything
    /// about it is worked out in: along the Dock, and in from the screen's edge.
    let axes: DockAxes
    /// From where to where along the Dock the gap after the last app is, when running apps without a place of their
    /// own follow it. A wide gap is several side by side, and counts as one.
    let runningPlace: ClosedRange<CGFloat>?
    /// The middle of it.
    var runningGap: CGFloat? { runningPlace.map { ($0.lowerBound + $0.upperBound) / 2 } }
    /// Whether the places are the Dock's own word, and not worked out from its settings.
    var isMeasured = false
    /// How far the bar goes on beyond its first item and beyond its last, along the Dock: as far at both ends
    /// but for rounding, so the lesser of the two.
    var endRoom: CGFloat = 0
    /// An item whose picture takes more of its place along the Dock than an app's does, or less: by `amount`
    /// at each of its two sides, which is less than nothing for a picture that is narrower.
    struct Bulge: Equatable {
        let frame: CGRect
        let amount: CGFloat
    }

    /// The folders that fill their places, and the Trash, which is narrow. A block reaches as far beyond the
    /// picture of the item at its end as it would beyond an app's: further beyond a folder's place, and less
    /// far beyond the Trash's. See `cuts(inset:)` and `cover`.
    var bulges: [Bulge] = []
    /// The Dock's gaps between items, as far in from the screen's edge as the items. Gaps side by side are one.
    /// The place of the Dock's own line in front of the folders and the Trash is among them, and that of
    /// a line of its own next to a gap: see `ownLines`.
    var spaces: [CGRect]
    /// Where the pictures of items that are growing under the pointer are, to within about a point: these
    /// reach beyond the bar, where nothing may be drawn over them. See `DockGeometry.init(measure:)`.
    var grown: [CGRect] = []
    /// The Dock's own line in front of the apps it suggests and those that were open lately, when it has
    /// that part: the middle of the line's place. And the gaps with that place among them.
    var recentsLine: CGRect?
    var spacesWithRecents: [CGRect] = []
    /// The place of the Dock's own line in front of the folders and the Trash: see `ends(cutsRunning:lacksRunningGap:cutsFolders:)`.
    var foldersPlace: CGRect?
    /// Lines of the Dock's own that are in a gap where it is cut, and so under the cover whatever room
    /// the blocks on both sides take: the line in front of the folders and the Trash, a line next to a gap,
    /// and the one that `cut(atRecents:)` adds.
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
        // The Dock's own line in front of the folders and the Trash, after the apps without a place: a gap
        // as well, as in `init(measure:)`.
        let line = CGRect(x: x + CGFloat(extras) * pitch, y: screen.minY, width: separator, height: height + Self.barMargin)
        let reach = max(3, separator * 0.15)
        ownLines = [CGRect(x: line.midX - reach, y: line.minY, width: 2 * reach, height: line.height)]
        self.items = items
        self.spaces = Self.joined(spaces + [line])
        foldersPlace = line
        endRoom = padding
        axes = DockAxes(side: .bottom, screen: screen)
        let last = entries.reversed().prefix { $0.isGap }.map(width).reduce(0, +)
        runningPlace = last > 0 && extras > 0 ? x - last...x : nil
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
