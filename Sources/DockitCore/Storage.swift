import Foundation

public struct SorterSettings: Codable, Equatable {
    public var categories: [DockCategory] = DockCategory.defaults
    /// Choices made by hand, from tile key to category ID. They win over automatic rules.
    public var assignments: [String: String] = [:]
    /// What goes between the categories of a Dock in one piece.
    public var spacer: SpacerStyle = .line
    public var dividerStyle = DividerStyle()
    /// Categories shown as a folder.
    public var collapsed: Set<String> = []
    public var groups: [AppGroup] = []
    /// From tile key to group ID. Apps outside any group are not listed.
    public var grouped: [String: String] = [:]
    /// What goes in front of a category, by its ID, where that differs from `spacer`.
    /// Under `afterFinder` it is what goes in front of the first one, which is nothing unless chosen.
    public var separators: [String: SpacerStyle] = [:]
    /// The place between the Finder and the first app. Not a category's own, so that it stays there
    /// when the categories change places.
    public static let afterFinder = "@finder"
    /// The same two for a Dock in blocks, which has its own: a gap is where it is cut, so how wide the gaps
    /// are is how far the blocks are apart. It has no thin lines, which would be under the cover.
    public var blockSpacer: SpacerStyle = .small
    public var blockSeparators: [String: SpacerStyle] = [:]
    /// Whether a line goes after the last app, in front of the running apps that have no place of their own.
    public var separatesRunning = false
    /// Whether quitting takes dividers, groups and folders out of the Dock again.
    public var leavesDockPlain = true
    /// A colour behind the Dock, as six hexadecimal digits, and how much of it shows. Nil leaves the Dock as it is.
    public var dockColor: String?
    public var dockOpacity = 0.5
    /// Whether the Dock is made to look like separate blocks, one for each run of items between two gaps.
    public var splitsDock = false
    /// How far a block reaches beyond its items where the Dock is cut, as a share of a small gap.
    /// It is the same whatever the distance between the blocks.
    public var blockPadding = 0.185
    public static let blockPaddings = 0.0...0.375
    /// How round the corners of the blocks are, as a share of the Dock's thickness: from square
    /// to ends that are half circles. To begin with they are as round as the Dock's own.
    public var blockCorner = SorterSettings.dockCorner
    public static let blockCorners = 0.0...0.5
    /// The Dock's own corners are about this round: 18 points on a bar that is 70 thick.
    public static let dockCorner = 0.26

    public init() {}

    // Files from earlier versions lack newer settings.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        categories = try values.decodeIfPresent([DockCategory].self, forKey: .categories) ?? categories
        assignments = try values.decodeIfPresent([String: String].self, forKey: .assignments) ?? assignments
        spacer = try values.decodeIfPresent(SpacerStyle.self, forKey: .spacer) ?? spacer
        dividerStyle = try values.decodeIfPresent(DividerStyle.self, forKey: .dividerStyle) ?? dividerStyle
        collapsed = try values.decodeIfPresent(Set<String>.self, forKey: .collapsed) ?? collapsed
        groups = try values.decodeIfPresent([AppGroup].self, forKey: .groups) ?? groups
        grouped = try values.decodeIfPresent([String: String].self, forKey: .grouped) ?? grouped
        separators = try values.decodeIfPresent([String: SpacerStyle].self, forKey: .separators) ?? separators
        separatesRunning = try values.decodeIfPresent(Bool.self, forKey: .separatesRunning) ?? separatesRunning
        leavesDockPlain = try values.decodeIfPresent(Bool.self, forKey: .leavesDockPlain) ?? leavesDockPlain
        dockColor = try values.decodeIfPresent(String.self, forKey: .dockColor)
        dockOpacity = try values.decodeIfPresent(Double.self, forKey: .dockOpacity) ?? dockOpacity
        splitsDock = try values.decodeIfPresent(Bool.self, forKey: .splitsDock) ?? splitsDock
        blockSpacer = try values.decodeIfPresent(SpacerStyle.self, forKey: .blockSpacer) ?? blockSpacer
        blockSeparators = try values.decodeIfPresent([String: SpacerStyle].self, forKey: .blockSeparators) ?? blockSeparators
        if !values.contains(.blockSpacer) {
            // A Dock in blocks used to have the separators of a Dock in one piece, with every gap as wide
            // as one more setting said. It looks the same with these.
            let earlier = try decoder.container(keyedBy: EarlierKeys.self)
            let gap: SpacerStyle = switch try earlier.decodeIfPresent(String.self, forKey: .blockDistance) {
            case "medium": .regular
            case "large": .large
            default: .small
            }
            blockSpacer = spacer.isGap ? gap : spacer
            blockSeparators = separators.mapValues { $0.isGap ? gap : $0 }
        }
        blockPadding = try values.decodeIfPresent(Double.self, forKey: .blockPadding) ?? blockPadding
        blockCorner = try values.decodeIfPresent(Double.self, forKey: .blockCorner) ?? blockCorner
    }

    private enum EarlierKeys: String, CodingKey {
        case blockDistance
    }

    /// The separators for the Dock as it is, in one piece or in blocks.
    public var currentSpacer: SpacerStyle {
        get { splitsDock ? blockSpacer : spacer }
        set { if splitsDock { blockSpacer = newValue } else { spacer = newValue } }
    }

    public var currentSeparators: [String: SpacerStyle] {
        get { splitsDock ? blockSeparators : separators }
        set { if splitsDock { blockSeparators = newValue } else { separators = newValue } }
    }

    /// These settings, with what does not wait for "apply" taken from `current`:
    /// going back to an earlier arrangement leaves such choices alone.
    /// Whether the Dock is in blocks is not among them, as its gaps depend on that.
    public func keepingPreferences(of current: SorterSettings) -> SorterSettings {
        var settings = self
        settings.leavesDockPlain = current.leavesDockPlain
        settings.dockColor = current.dockColor
        settings.dockOpacity = current.dockOpacity
        settings.blockPadding = current.blockPadding
        settings.blockCorner = current.blockCorner
        return settings
    }

    public func categoryID(for tile: DockTile) -> String {
        let candidates = [assignments[tile.key], Categorizer.category(for: AppFacts(tile: tile))]
        return candidates.compactMap { $0 }.first { id in categories.contains { $0.id == id } }
            ?? DockCategory.other.id
    }
}

public struct DockBackup: Identifiable {
    public let url: URL
    public let date: Date
    public var id: URL { url }
}

/// Settings and Dock backups, kept in one folder.
public struct Storage {
    private static let backupLimit = 20
    public let directory: URL
    private var settingsURL: URL { directory.appending(path: "settings.json") }
    private var originalURL: URL { directory.appending(path: "original.plist") }
    /// Kept apart from the original, which earlier versions saved without it.
    private var originalTimingURL: URL { directory.appending(path: "original-timing.plist") }
    private var backupDirectory: URL { directory.appending(path: "Backups") }
    /// The settings that the Dock was last arranged with.
    private var appliedURL: URL { directory.appending(path: "applied-settings.json") }
    /// An arrangement that has not been applied yet.
    private var pendingURL: URL { directory.appending(path: "pending.plist") }

    /// Dividers stay here even when unused, because backups may refer to them.
    public var dividerDirectory: URL { directory.appending(path: "Dividers", directoryHint: .isDirectory) }

    /// Folders for collapsed categories. They stay for the same reason.
    public var folderDirectory: URL { directory.appending(path: "Folders", directoryHint: .isDirectory) }

    public init(directory: URL) {
        self.directory = directory
    }

    public func loadSettings() -> SorterSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              var settings = try? JSONDecoder().decode(SorterSettings.self, from: data) else { return SorterSettings() }
        if !settings.categories.contains(where: { $0.id == DockCategory.other.id }) {
            settings.categories.append(.other)
        }
        return settings
    }

    public func save(_ settings: SorterSettings) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(settings).write(to: settingsURL, options: .atomic)
    }

    public func loadApplied() -> SorterSettings? {
        (try? Data(contentsOf: appliedURL)).flatMap { try? JSONDecoder().decode(SorterSettings.self, from: $0) }
    }

    /// Nil when the Dock is no longer one that was arranged here.
    public func saveApplied(_ settings: SorterSettings?) {
        guard let settings else {
            try? FileManager.default.removeItem(at: appliedURL)
            return
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(settings).write(to: appliedURL, options: .atomic)
    }

    /// The apps of an arrangement that waits to be applied, in their order, and the Dock it was made for.
    /// Nil removes it. Settings are saved as they change, but the order of the apps is nowhere else.
    public func savePending(_ apps: [[String: Any]]?, for dock: [String]) {
        guard let apps else {
            try? FileManager.default.removeItem(at: pendingURL)
            return
        }
        let values: [String: Any] = ["apps": apps, "dock": dock]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            .write(to: pendingURL, options: .atomic)
    }

    public func loadPending() -> (apps: [[String: Any]], dock: [String])? {
        guard let data = try? Data(contentsOf: pendingURL),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = values["apps"] as? [[String: Any]], let dock = values["dock"] as? [String] else { return nil }
        return (apps, dock)
    }

    /// `settings` are those the Dock was arranged with, so that restoring brings back both.
    public func backUp(_ contents: DockContents, settings: SorterSettings? = nil, date: Date = Date()) throws {
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        var values: [String: Any] = ["apps": contents.apps, "others": contents.others]
        if let settings { values["settings"] = try JSONEncoder().encode(settings) }
        if let timing = contents.timing {
            let data = try PropertyListEncoder().encode(timing)
            values["timing"] = data
            // This runs before every change, so the first time it is still untouched.
            if !FileManager.default.fileExists(atPath: originalTimingURL.path) {
                try data.write(to: originalTimingURL, options: .atomic)
            }
        }
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        adoptOriginal()
        if original == nil { try data.write(to: originalURL, options: .atomic) }
        let name = String(format: "%.3f.plist", date.timeIntervalSince1970)
        try data.write(to: backupDirectory.appending(path: name), options: .atomic)
        for old in backups().dropFirst(Self.backupLimit) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// The Dock before this app first changed it. Kept forever, unlike the other backups.
    public var original: DockBackup? {
        guard let values = try? originalURL.resourceValues(forKeys: [.contentModificationDateKey]) else { return nil }
        return DockBackup(url: originalURL, date: values.contentModificationDate ?? .distantPast)
    }

    /// Earlier versions kept no separate original, so there the oldest backup is the original.
    public func adoptOriginal() {
        guard original == nil, let oldest = backups().last else { return }
        try? FileManager.default.copyItem(at: oldest.url, to: originalURL)
    }

    /// Newest first.
    public func backups() -> [DockBackup] {
        let files = (try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            guard url.pathExtension == "plist",
                  let seconds = TimeInterval(url.deletingPathExtension().lastPathComponent) else { return nil }
            return DockBackup(url: url, date: Date(timeIntervalSince1970: seconds))
        }.sorted { $0.date > $1.date }
    }

    /// Backups from earlier versions lack what was not changed then: at first everything but apps, later the timing.
    /// Only later ones have the settings that went with the Dock.
    public func load(_ backup: DockBackup) throws
        -> (apps: [[String: Any]], others: [[String: Any]]?, timing: DockTiming?, settings: SorterSettings?) {
        func timing(_ data: Data?) -> DockTiming? {
            data.flatMap { try? PropertyListDecoder().decode(DockTiming.self, from: $0) }
        }
        let originalTiming = backup.url == originalURL ? timing(try? Data(contentsOf: originalTimingURL)) : nil
        let data = try Data(contentsOf: backup.url)
        switch try PropertyListSerialization.propertyList(from: data, format: nil) {
        case let apps as [[String: Any]]: return (apps, nil, originalTiming, nil)
        case let contents as [String: Any]:
            guard let apps = contents["apps"] as? [[String: Any]],
                  let others = contents["others"] as? [[String: Any]] else { throw DockError.unreadable }
            let settings = (contents["settings"] as? Data).flatMap { try? JSONDecoder().decode(SorterSettings.self, from: $0) }
            return (apps, others, originalTiming ?? timing(contents["timing"] as? Data), settings)
        default: throw DockError.unreadable
        }
    }
}
