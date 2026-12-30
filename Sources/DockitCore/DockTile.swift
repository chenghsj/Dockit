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

/// What is between two categories in the Dock, and how wide it is.
public struct Separator: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// `gap` is an empty place. `line` is one with a line that this app draws on top of the Dock.
        /// `divider` is a line that is an app of its own, which the Dock has whether this app runs or not.
        case none, gap, line, divider
    }

    public let kind: Kind
    /// How wide the place is in the Dock, in halves of an item: its gaps only come in those.
    public let halves: Int
    /// Where the line is in its gap, from 0 at the items in front of it to 1 at those after it.
    public let position: Double

    /// A gap or a thin line can be this wide. A line that is an app is as wide as an item.
    public static let widths = 1...6

    /// With what the kind has no choice in left as it has to be.
    public init(_ kind: Kind, halves: Int = 1, position: Double = 0.5) {
        self.kind = kind
        self.halves = switch kind {
        case .none: 0
        case .divider: 2
        case .gap, .line: min(max(halves, Self.widths.lowerBound), Self.widths.upperBound)
        }
        self.position = kind == .line ? min(max(position, 0), 1) : 0.5
    }

    public static let none = Separator(.none)
    /// The gaps that earlier versions had, from the narrowest.
    public static let small = Separator(.gap, halves: 1)
    public static let regular = Separator(.gap, halves: 2)
    public static let large = Separator(.gap, halves: 3)
    public static let line = Separator(.line)
    public static let divider = Separator(.divider)

    /// Whether the Dock has a gap there, which is where a Dock in blocks is cut.
    /// A divider that is an app, and no divider at all, are no gap.
    public var isGap: Bool { kind == .gap || kind == .line }

    /// What earlier versions call it, which have six of these and no more. They read the settings too,
    /// where the released app and a copy for trying things out are both on a Mac, and give up on all of the
    /// settings at a word they do not know. So they are given the closest they have.
    var earlierName: String {
        switch kind {
        case .none: "none"
        case .line: "line"
        case .divider: "divider"
        case .gap: halves <= 1 ? "small" : halves == 2 ? "regular" : "large"
        }
    }

    init?(earlierName: String) {
        switch earlierName {
        case "none": self = .none
        case "small": self = .small
        case "regular": self = .regular
        case "large": self = .large
        case "line": self = .line
        case "divider": self = .divider
        default: return nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind, halves, position
    }

    public init(from decoder: Decoder) throws {
        // One word in settings from earlier versions.
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            guard let separator = Separator(earlierName: name) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown separator"))
            }
            self = separator
            return
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            try values.decode(Kind.self, forKey: .kind), halves: try values.decodeIfPresent(Int.self, forKey: .halves) ?? 1,
            position: try values.decodeIfPresent(Double.self, forKey: .position) ?? 0.5
        )
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encode(halves, forKey: .halves)
        try values.encode(position, forKey: .position)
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
    /// Whether the line lies on its side, as it has to in a Dock at the left or right of the screen:
    /// a divider goes across the Dock.
    public let isAcross: Bool

    public init(index: Int, style: DividerStyle, before category: DockCategory, isAcross: Bool = false, in folder: URL) {
        self.style = style
        self.category = category
        self.isAcross = isAcross
        // An icon of its own, so apps of its own: see `DividerStyle.look`.
        let look = style.look(for: category) + (isAcross ? "-across" : "")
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
    /// `needs` is told of each divider and group that is put in, as those have to be on disk as well.
    public static func compose(
        _ sections: [DockSection], leads: Bool = false, trailingGap: Int = 0, needs: (DockPlan.Helper) -> Void = { _ in }
    ) -> [[String: Any]] {
        var result: [[String: Any]] = []
        var hasApps = false
        for section in sections where !section.items.isEmpty {
            if hasApps || leads {
                switch section.gap {
                case .none: break
                case .blank(let halves): result += blanks(halves: halves)
                case .divider(let divider):
                    result.append(divider.tile)
                    needs(.divider(divider))
                }
            }
            result += section.items.map(\.raw)
            section.groups.forEach { needs(.group($0)) }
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
