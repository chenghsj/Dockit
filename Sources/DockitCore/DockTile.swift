import Foundation

/// One entry of the Dock's `persistent-apps` list. `raw` is written back untouched,
/// so bookmarks and any keys this app does not know about survive a reorder.
public struct DockTile: Identifiable {
    public let id: String
    /// Stable across launches: the bundle identifier, or the path when there is none.
    public let key: String
    public let label: String
    public let bundleIdentifier: String?
    public let url: URL?
    public let raw: [String: Any]

    static func isSpacer(_ raw: [String: Any]) -> Bool {
        (raw["tile-type"] as? String)?.hasSuffix("spacer-tile") ?? false || isDivider(raw)
    }

    static func isDivider(_ raw: [String: Any]) -> Bool {
        let data = raw["tile-data"] as? [String: Any]
        return (data?["bundle-identifier"] as? String)?.hasPrefix(DockDivider.identifierPrefix) ?? false
    }

    static func isGroup(_ raw: [String: Any]) -> Bool {
        let data = raw["tile-data"] as? [String: Any]
        return (data?["bundle-identifier"] as? String)?.hasPrefix(DockGroup.identifierPrefix) ?? false
    }

    /// Parses a `persistent-apps` list, leaving out spacers and groups.
    public static func tiles(from list: [[String: Any]]) -> [DockTile] {
        var seen: [String: Int] = [:]
        return list.filter { !isSpacer($0) && !isGroup($0) }.map { raw in
            let data = raw["tile-data"] as? [String: Any] ?? [:]
            let file = data["file-data"] as? [String: Any]
            let url = (file?["_CFURLString"] as? String).flatMap { string in
                string.hasPrefix("/") ? URL(fileURLWithPath: string) : URL(string: string)
            }
            let bundleID = data["bundle-identifier"] as? String
            let label = data["file-label"] as? String
                ?? url?.deletingPathExtension().lastPathComponent ?? "?"
            let key = bundleID ?? url?.path ?? label
            let count = seen[key, default: 0]
            seen[key] = count + 1
            return DockTile(
                id: count == 0 ? key : "\(key)#\(count)",
                key: key, label: label, bundleIdentifier: bundleID, url: url, raw: raw
            )
        }
    }
}

public enum SpacerStyle: String, Codable, CaseIterable, Sendable {
    /// `line` is a small gap with a line that this app draws on top of the Dock.
    /// The gaps are `small`, `regular` and `large`, from the narrowest.
    case none, small, regular, large, divider, line

    /// Whether the Dock has a gap there, which is where a Dock in blocks is cut.
    /// A divider that is an app, and no divider at all, are no gap.
    public var isGap: Bool {
        switch self {
        case .small, .regular, .large, .line: true
        case .none, .divider: false
        }
    }

    /// How wide the place is in the Dock, in halves of an item: its gaps only come in those.
    public var halves: Int {
        switch self {
        case .none: 0
        case .small, .line: 1
        case .regular, .divider: 2
        case .large: 3
        }
    }
}

/// The Dock has no divider of its own, so each one is a tiny app whose icon is a line.
/// Every divider needs its own app, since the Dock treats equal apps as the same item.
public struct DockDivider {
    static let identifierPrefix = "local.docksorter.divider."
    public let bundleIdentifier: String
    public let url: URL
    public let style: DividerStyle
    /// The category after the divider.
    public let category: DockCategory

    public init(index: Int, style: DividerStyle, before category: DockCategory, in folder: URL) {
        self.style = style
        self.category = category
        let look = style.look(for: category)
        bundleIdentifier = "\(Self.identifierPrefix)\(look).\(index)"
        url = folder.appending(path: "\(look)/Divider \(index).app", directoryHint: .isDirectory)
    }

    var tile: [String: Any] {
        [
            "GUID": Int(UInt32.random(in: 1...UInt32.max)),
            "tile-type": "file-tile",
            "tile-data": [
                "bundle-identifier": bundleIdentifier,
                "file-label": localized("分隔線"),
                "file-type": 41,
                "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15] as [String: Any],
            ] as [String: Any],
        ]
    }
}

/// Apps that go together in the Dock, and what separates them from the ones before.
public struct DockSection {
    public enum Gap {
        /// `blank` is an empty place as wide as so many halves of an item.
        case none, blank(halves: Int), divider(DockDivider)

        public static var small: Gap { .blank(halves: 1) }
        public static var regular: Gap { .blank(halves: 2) }
    }

    /// One place in the Dock: an app, or a group of them.
    public enum Item {
        case tile(DockTile), group(DockGroup)

        public var raw: [String: Any] {
            switch self {
            case .tile(let tile): tile.raw
            case .group(let group): group.raw
            }
        }

        public var url: URL? {
            switch self {
            case .tile(let tile): tile.url
            case .group(let group): group.url
            }
        }
    }

    public let gap: Gap
    /// In the order they have in the Dock.
    public let items: [Item]

    public var groups: [DockGroup] {
        items.compactMap { if case .group(let group) = $0 { group } else { nil } }
    }

    public init(gap: Gap, items: [Item]) {
        self.gap = gap
        self.items = items
    }

    /// The groups come after the apps.
    public init(gap: Gap, tiles: [DockTile], groups: [DockGroup] = []) {
        self.init(gap: gap, items: tiles.map(Item.tile) + groups.map(Item.group))
    }
}

public enum DockLayout {
    /// Joins the sections in order, with gaps only between those that contain apps.
    /// With `leads`, the gap of the first of them is put in as well, after the Finder.
    /// With `trailingGap`, a gap of so many halves of an item follows the last app.
    /// Running apps without a place of their own come after it.
    public static func compose(_ sections: [DockSection], leads: Bool = false, trailingGap: Int = 0) -> [[String: Any]] {
        var result: [[String: Any]] = []
        var hasApps = false
        for section in sections where !section.items.isEmpty {
            if hasApps || leads {
                switch section.gap {
                case .none: break
                case .blank(let halves): result += blanks(halves: halves)
                case .divider(let divider): result.append(divider.tile)
                }
            }
            result += section.items.map(\.raw)
            hasApps = true
        }
        if hasApps { result += blanks(halves: trailingGap) }
        return result
    }

    /// The Dock has gaps as wide as an item and half as wide. Wider ones are several side by side,
    /// with the half one last.
    private static func blanks(halves: Int) -> [[String: Any]] {
        (0..<max(halves, 0) / 2).map { _ in blank("spacer-tile") } + (halves % 2 == 1 ? [blank("small-spacer-tile")] : [])
    }

    private static func blank(_ type: String) -> [String: Any] {
        ["GUID": Int(UInt32.random(in: 1...UInt32.max)), "tile-type": type, "tile-data": [String: Any]()]
    }

    /// Identifies the visible order of a list. Ignores details the Dock rewrites by itself.
    public static func signature(_ list: [[String: Any]]) -> [String] {
        var tiles = DockTile.tiles(from: list).makeIterator()
        return list.map { raw in
            // The identifier includes the look, so a new look counts as a difference.
            if DockTile.isDivider(raw) {
                return "spacer:\((raw["tile-data"] as? [String: Any])?["bundle-identifier"] as? String ?? "")"
            }
            if DockTile.isGroup(raw) {
                return "group:\((raw["tile-data"] as? [String: Any])?["bundle-identifier"] as? String ?? "")"
            }
            if DockTile.isSpacer(raw) { return "spacer:\(raw["tile-type"] as? String ?? "")" }
            return "app:\(tiles.next()?.id ?? "")"
        }
    }
}
