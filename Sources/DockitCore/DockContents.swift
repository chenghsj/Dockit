import CryptoKit
import Foundation

/// What the user keeps in the Dock: apps on the left, folders and files on the right. Also how it hides.
public struct DockContents {
    public var apps: [[String: Any]]
    public var others: [[String: Any]]
    /// Nil leaves it as it is.
    public var timing: DockTiming?
    /// Whether the Dock shows the apps it suggests and those that were open lately, after the apps that are
    /// kept in it. It then has a line of its own in front of them. Only read, never written.
    public var showsRecents: Bool

    public init(apps: [[String: Any]], others: [[String: Any]] = [], timing: DockTiming? = nil, showsRecents: Bool = false) {
        self.apps = apps
        self.others = others
        self.timing = timing
        self.showsRecents = showsRecents
    }
}

/// A category shown as one folder. The Dock only accepts folders on its right side.
///
/// A folder is never changed once made: its path depends on what is in it. That way a backup
/// that refers to a folder always brings back the same apps.
public struct DockFolder {
    /// A folder inside the folder.
    public struct Group {
        public let name: String
        public let tiles: [DockTile]
        public let background: String?

        public init(name: String, tiles: [DockTile], background: String? = nil) {
            self.background = background
            self.name = name
            self.tiles = tiles
        }
    }

    public let name: String
    public let color: CategoryColor
    /// The apps directly inside, not those in groups.
    public let tiles: [DockTile]
    public let groups: [Group]
    public var allTiles: [DockTile] { tiles + groups.flatMap(\.tiles) }
    /// The folder the Dock shows.
    public let url: URL
    public let id: String

    /// The entries of the apps inside, for moving them back into the Dock later.
    public var recordURL: URL { url.deletingLastPathComponent().appending(path: "apps.plist") }

    public init(category: DockCategory, tiles: [DockTile], groups: [Group] = [], in root: URL) {
        name = category.name
        color = category.color
        self.tiles = tiles
        self.groups = groups
        func describe(_ tiles: [DockTile]) -> [String] { tiles.flatMap { [$0.key, $0.label, $0.url?.path ?? ""] } }
        let parts = ["3", category.name, category.color.rawValue] + describe(tiles)
            + groups.flatMap { ["group", $0.name] + ($0.background.map { [$0] } ?? []) + describe($0.tiles) }
        id = Self.hash(parts)
        url = root.appending(path: id).appending(path: Self.fileName(category.name), directoryHint: .isDirectory)
    }

    /// What stands for a folder in the signature of a Dock.
    static func signature(id: String) -> String { "folder:\(id)" }

    static func hash(_ parts: [String]) -> String {
        SHA256.hash(data: Data(parts.joined(separator: "\n").utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
    }

    public static func fileName(_ name: String) -> String {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return safe.hasPrefix(".") ? "_" + safe.dropFirst() : safe
    }

    var item: DockItem { .folder(at: url, name: name) }

    /// The ID and app entries of a folder or group made by this app. Nil for any other Dock item.
    static func parse(_ item: DockItem, in root: URL) -> (id: String, apps: [[String: Any]])? {
        guard [.app, .folder, .stack].contains(item.kind), let url = item.address else { return nil }
        let home = url.deletingLastPathComponent()
        guard home.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              let record = try? Data(contentsOf: home.appending(path: "apps.plist")),
              let apps = try? PropertyListSerialization.propertyList(from: record, format: nil) as? [[String: Any]]
        else { return nil }
        return (home.lastPathComponent, apps)
    }
}

/// A group shown as one app in the Dock, which opens a popup with the apps inside.
/// Like a folder, it is never changed once made.
public struct DockGroup {
    static let identifierPrefix = "local.docksorter.group."
    public let name: String
    public let color: CategoryColor
    public let tiles: [DockTile]
    /// The app the Dock shows.
    public let url: URL
    public let bundleIdentifier: String

    /// The entries of the apps inside, as for a folder.
    public var recordURL: URL { url.deletingLastPathComponent().appending(path: "apps.plist") }

    /// `version` goes up when the app that shows the popup changes, so that new ones are made.
    public let background: String?

    public init(
        name: String, color: CategoryColor, background: String? = nil, tiles: [DockTile], version: Int = 3, in root: URL
    ) {
        self.name = name
        self.color = color
        self.tiles = tiles
        self.background = background
        let id = DockFolder.hash(["group \(version)", name, color.rawValue] + (background.map { [$0] } ?? [])
            + tiles.flatMap { [$0.key, $0.label, $0.url?.path ?? ""] })
        bundleIdentifier = Self.identifierPrefix + id
        url = root.appending(path: id).appending(path: "\(DockFolder.fileName(name)).app", directoryHint: .isDirectory)
    }

    var item: DockItem { .app(at: url, name: name, identifier: bundleIdentifier) }
}

/// Something that takes room in the app part of the Dock.
public enum DockEntry: Equatable {
    case item(URL?), smallSpacer, spacer

    public var isGap: Bool { self == .smallSpacer || self == .spacer }
}

extension DockContents {
    /// Everything in the app part, in order.
    public var entries: [DockEntry] {
        apps.map { app in
            let item = DockItem(app)
            return switch item.kind {
            case .gap(halves: 1): .smallSpacer
            case .gap(halves: 2): .spacer
            default: .item(item.address)
            }
        }
    }

    public var bundleIdentifiers: [String] {
        apps.compactMap { DockItem($0).identifier }
    }

    /// All apps, including those inside groups and folders made by this app.
    public func tiles(folders root: URL) -> [DockTile] {
        // An app can be in the Dock by itself and in a group as well, when the Dock or the user put it back.
        // It counts once, or it would show twice in its group.
        var seen: Set<String> = []
        return DockTile.tiles(from: apps.flatMap { DockFolder.parse(DockItem($0), in: root)?.apps ?? [$0] }
            + others.flatMap { DockFolder.parse(DockItem($0), in: root)?.apps ?? [] })
            .filter { seen.insert($0.key).inserted }
    }

    /// Whether the Dock has a divider, group or folder made by this app. Gaps are not told apart from the user's own.
    public func hasHelpers(folders root: URL) -> Bool {
        apps.contains { DockItem($0).helper != nil }
            || (apps + others).contains { DockFolder.parse(DockItem($0), in: root) != nil }
    }

    /// The apps between the gaps and dividers, by their keys. A group counts with all its apps.
    /// Gaps at the very end, as in front of running apps, close nothing, and one at the very start,
    /// after the Finder, opens nothing.
    public func sections(folders root: URL) -> [[String]] {
        var sections: [[String]] = [[]]
        let items = apps.map(DockItem.init)
        for (index, item) in items.enumerated() {
            if item.isSpacer {
                // A wide gap is made of several side by side, which set apart no more than one does.
                let isBlank = { (item: DockItem) in item.isGap && item.helper != .divider }
                if index > 0, isBlank(item), isBlank(items[index - 1]) { continue }
                sections.append([])
            } else {
                sections[sections.count - 1] += DockTile.tiles(from: DockFolder.parse(item, in: root)?.apps ?? [item.raw]).map(\.key)
            }
        }
        while sections.count > 1, sections.last?.isEmpty == true { sections.removeLast() }
        if sections.count > 1, sections[0].isEmpty { sections.removeFirst() }
        return sections
    }

    /// The same for a Dock that still has all its gaps, where `gaps` says how many are in front of each section, and at
    /// last how many after all of them. So a section without apps is there as well, and is empty. Nil where that does not
    /// tell which section an app is in: with nothing between two of them, or the app within a wide gap or beyond the ends.
    func sections(folders root: URL, gaps: [Int]) -> [[String]]? {
        guard gaps.count > 1, gaps.dropFirst().dropLast().allSatisfy({ $0 > 0 }) else { return nil }
        var starts: [Int: Int] = [:]
        var passed = 0
        for (index, count) in gaps.dropLast().enumerated() {
            passed += count
            starts[passed] = index
        }
        var sections = [[String]](repeating: [], count: gaps.count - 1)
        passed = 0
        for item in apps.map(DockItem.init) {
            if item.isSpacer {
                passed += 1
            } else if let index = starts[passed] {
                sections[index] += DockTile.tiles(from: DockFolder.parse(item, in: root)?.apps ?? [item.raw]).map(\.key)
            } else {
                return nil
            }
        }
        return passed == gaps.reduce(0, +) ? sections : nil
    }

    /// The folders on the right side that this app made.
    func ownOthers(folders root: URL) -> [[String: Any]] {
        others.filter { DockFolder.parse(DockItem($0), in: root) != nil }
    }

    /// Items on the right side that this app did not make, such as Downloads.
    public func foreignOthers(folders root: URL) -> [[String: Any]] {
        others.filter { DockFolder.parse(DockItem($0), in: root) == nil }
    }

    /// Identifies the arrangement. Ignores details the Dock rewrites, and items that are not ours.
    public func signature(folders root: URL) -> [String] {
        DockLayout.signature(apps) + others.compactMap { DockFolder.parse(DockItem($0), in: root).map { DockFolder.signature(id: $0.id) } }
    }
}
