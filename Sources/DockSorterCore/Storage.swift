import Foundation

public struct SorterSettings: Codable, Equatable {
    public var categories: [DockCategory] = DockCategory.defaults
    /// Choices made by hand, from tile key to category ID. They win over automatic rules.
    public var assignments: [String: String] = [:]
    public var spacer: SpacerStyle = .line
    public var dividerStyle = DividerStyle()
    /// Categories shown as a folder.
    public var collapsed: Set<String> = []
    public var groups: [AppGroup] = []
    /// From tile key to group ID. Apps outside any group are not listed.
    public var grouped: [String: String] = [:]
    /// What goes in front of a category, by its ID, where that differs from `spacer`.
    public var separators: [String: SpacerStyle] = [:]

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

    public func backUp(_ contents: DockContents, date: Date = Date()) throws {
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        var values: [String: Any] = ["apps": contents.apps, "others": contents.others]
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
    public func load(_ backup: DockBackup) throws -> (apps: [[String: Any]], others: [[String: Any]]?, timing: DockTiming?) {
        func timing(_ data: Data?) -> DockTiming? {
            data.flatMap { try? PropertyListDecoder().decode(DockTiming.self, from: $0) }
        }
        let originalTiming = backup.url == originalURL ? timing(try? Data(contentsOf: originalTimingURL)) : nil
        let data = try Data(contentsOf: backup.url)
        switch try PropertyListSerialization.propertyList(from: data, format: nil) {
        case let apps as [[String: Any]]: return (apps, nil, originalTiming)
        case let contents as [String: Any]:
            guard let apps = contents["apps"] as? [[String: Any]],
                  let others = contents["others"] as? [[String: Any]] else { throw DockError.unreadable }
            return (apps, others, originalTiming ?? timing(contents["timing"] as? Data))
        default: throw DockError.unreadable
        }
    }
}
