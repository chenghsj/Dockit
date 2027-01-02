import Foundation

/// What an arrangement comes to in the Dock: the tiles to write, the helper apps that they point to, and the
/// signature the Dock has with them. All from one walk over the arrangement, so that they always agree.
public struct DockPlan {
    /// Something this app has to make on disk before the Dock can show it.
    public enum Helper {
        case divider(DockDivider), group(DockGroup), folder(DockFolder)
    }

    /// For the app part of the Dock.
    public let apps: [[String: Any]]
    /// For its right side, in front of what its user keeps there.
    public let folders: [[String: Any]]
    /// The dividers first, then the groups, then the folders.
    public let helpers: [Helper]
    /// The same as `DockContents.signature(folders:)` of the Dock once this is written and the helpers are there.
    public let signature: [String]

    /// `trailingGap` is in halves of an item, as for `DockLayout.compose`.
    public init(sections: [DockSection], folders: [DockFolder] = [], trailingGap: Int = 0) {
        var dividers: [Helper] = []
        var groups: [Helper] = []
        apps = DockLayout.compose(sections, leads: true, trailingGap: trailingGap) { helper in
            if case .divider = helper { dividers.append(helper) } else { groups.append(helper) }
        }
        self.folders = folders.map(\.item.raw)
        helpers = dividers + groups + folders.map(Helper.folder)
        signature = DockLayout.signature(apps) + folders.map { DockFolder.signature(id: $0.id) }
    }
}

/// What an arrangement in the Dock depends on besides itself.
public struct DockSite {
    /// Where the lines that are apps are kept, and where the groups and folders.
    let dividers, folders: URL
    /// Whether the Dock is at the left or right of the screen.
    let isAcross: Bool
    /// Whether it shows suggested and recent apps, and so has a line of its own in front of them.
    let showsRecents: Bool
    /// Whether the gap after the last app is left out, as no app is open that it would set apart.
    let lacksEndGap: Bool

    init(storage: Storage, side: DockSide?, showsRecents: Bool, lacksEndGap: Bool = false) {
        dividers = storage.dividerDirectory
        folders = storage.folderDirectory
        isAcross = (side ?? .bottom) != .bottom
        self.showsRecents = showsRecents
        self.lacksEndGap = lacksEndGap
    }
}

// What an arrangement comes to in the Dock.
extension Arrangement {
    public func plan(on site: DockSite) -> DockPlan {
        DockPlan(
            sections: sections(on: site), folders: collapsedCategories.map { folder(for: $0, in: site.folders) },
            trailingGap: trailingGapHalves(on: site)
        )
    }

    /// How many gaps or dividers the Dock has in front of each category, and at last how many after all of them.
    struct Gaps {
        /// By their IDs.
        let categories: [String]
        let counts: [Int]
    }

    func gaps(on site: DockSite) -> Gaps {
        let counts = sections(on: site).map { section in
            switch section.gap {
            case .none: 0
            case .blank(let halves): DockItem.gaps(halves: halves).count
            case .divider: 1
            }
        }
        return Gaps(
            categories: expandedCategories.map(\.id),
            counts: counts + [DockItem.gaps(halves: trailingGapHalves(on: site)).count]
        )
    }

    private func sections(on site: DockSite) -> [DockSection] {
        expandedCategories.enumerated().map { index, category in
            let separator = separator(before: category.id, isFirst: index == 0)
            let gap: DockSection.Gap = switch separator.kind {
            case .none: .none
            case .gap, .line: .blank(halves: separator.halves)
            case .divider:
                .divider(DockDivider(
                    index: index, style: settings.dividerStyle, before: category, isAcross: site.isAcross, in: site.dividers
                ))
            }
            return DockSection(gap: gap, items: items(in: category.id).compactMap { item in
                switch item {
                case .tile(let tile): return .tile(tile)
                case .group(let group):
                    let tiles = tiles(in: group)
                    guard !tiles.isEmpty else { return nil }
                    return .group(DockGroup(
                        name: group.name, color: category.color, background: group.background, tiles: tiles, in: site.folders
                    ))
                }
            })
        }
    }

    public func folder(for category: DockCategory, in directory: URL) -> DockFolder {
        DockFolder(category: category, tiles: tiles(in: category.id), in: directory)
    }

    /// The gap that is put after the last app, in halves of an item, for `DockLook.runningSeparator`. A Dock that shows suggested and recent apps has a line
    /// of its own there, in a place about half an item wide. In one piece that line is the separator, and no
    /// gap is added. In blocks the line's place is cut as well, see `DockGeometry.cut(atRecents:)`, so the gap
    /// is that much narrower.
    public func trailingGapHalves(showsRecents: Bool) -> Int {
        let running = settings.runningSeparator
        guard showsRecents else { return running.halves }
        // A thin line there is the Dock's own in a Dock in blocks as well.
        return settings.splitsDock && running.kind == .gap ? max(running.halves - 1, 0) : 0
    }

    /// The same for the Dock as it is, which may do without that gap for now.
    private func trailingGapHalves(on site: DockSite) -> Int {
        site.lacksEndGap ? 0 : trailingGapHalves(showsRecents: site.showsRecents)
    }

    /// What this app draws on top of a Dock that is arranged like this.
    public func drawing(on site: DockSite) -> DockDrawing {
        let style = settings.dividerStyle
        var lines = zip(expandedCategories, sections(on: site)).enumerated().compactMap { index, pair -> DockLine? in
            let (category, section) = pair
            let separator = separator(before: category.id, isFirst: index == 0)
            guard separator.kind == .line, let url = section.items.first?.url else { return nil }
            return DockLine(url: url, category: category, style: style, position: separator.position)
        }
        // Whether it is drawn is for `BlockLook` to tell: not where a gap sets those apps apart.
        if settings.runningSeparator.kind != .none, !tiles.isEmpty, !expandedCategories.isEmpty {
            lines.append(DockLine(url: nil, category: .other, style: style, position: settings.runningSeparator.position))
        }
        let colors = Dictionary(categories.map { ($0.id, $0.color) }) { first, _ in first }
        return DockDrawing(look: settings.look, lines: lines, colors: Dictionary(tiles.compactMap { tile in
            guard let path = tile.url?.standardizedFileURL.path, let color = placement[tile.id].flatMap({ colors[$0] })
            else { return nil }
            return (path, color)
        }) { first, _ in first })
    }
}

/// A line to draw in the Dock, in front of the item with this URL.
/// Without one, it goes after the last app, in front of the running apps that have no place of their own.
public struct DockLine: Equatable {
    public let url: URL?
    /// Where that item is, in the one way of writing it that places are compared by: see `DockGeometry.Item`.
    public let path: String?
    public let category: DockCategory
    public let style: DividerStyle
    /// Where it is in its gap, from 0 at the items in front of it to 1 at those after it.
    public var position: Double

    public init(url: URL?, category: DockCategory, style: DividerStyle, position: Double = 0.5) {
        self.url = url
        path = url?.standardizedFileURL.path
        self.category = category
        self.style = style
        self.position = position
    }

    /// Whether the two look the same: a category's name makes no difference to a line in front of it.
    public static func == (one: DockLine, other: DockLine) -> Bool {
        one.url == other.url && one.position == other.position
            && one.style.look(for: one.category) == other.style.look(for: other.category)
    }
}

/// All that this app draws on top of the Dock.
public struct DockDrawing: Equatable {
    public let look: DockLook
    public let lines: [DockLine]
    /// The colour of the category each app is in, by where the app is, for marks in those colours.
    public let colors: [String: CategoryColor]

    /// Colours that nothing is drawn in make no difference.
    public static func == (one: DockDrawing, other: DockDrawing) -> Bool {
        one.look == other.look && one.lines == other.lines && (!one.hasMarksInColors || one.colors == other.colors)
    }

    private var hasMarksInColors: Bool { look.indicator.isOwn && look.indicator.tint == .category }
}
