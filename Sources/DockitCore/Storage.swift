import Foundation

public struct DockBackup: Identifiable {
    public let url: URL
    public let date: Date
    public var id: URL { url }
}

/// The Dock as it was before this app took its dividers, groups and folders out of it.
public struct PlainDock {
    public let apps: [[String: Any]]
    public let others: [[String: Any]]
    /// The signature of the plain Dock that was written in its place.
    public let plain: [String]
    /// Whether the Dock's own dots were turned on with it, in place of the marks of this app.
    public var returnedDots = false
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

    private var drawnURL: URL { directory.appending(path: "applied-look.json") }

    /// The settings the Dock was last arranged with, for what this app draws on top of it: that is nowhere
    /// in the Dock itself, and changes only with "apply". Nil before it was ever kept.
    func loadDrawn() -> SorterSettings? {
        (try? Data(contentsOf: drawnURL)).flatMap { try? JSONDecoder().decode(SorterSettings.self, from: $0) }
    }

    func saveDrawn(_ settings: SorterSettings) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(settings).write(to: drawnURL, options: .atomic)
    }

    func loadApplied() -> SorterSettings? {
        (try? Data(contentsOf: appliedURL)).flatMap { try? JSONDecoder().decode(SorterSettings.self, from: $0) }
    }

    /// Nil when the Dock is no longer one that was arranged here.
    func saveApplied(_ settings: SorterSettings?) {
        guard let settings else {
            try? FileManager.default.removeItem(at: appliedURL)
            return
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(settings).write(to: appliedURL, options: .atomic)
    }

    /// Of an arrangement that waits to be applied, what the settings do not hold: those are saved as they change.
    struct Pending {
        /// The apps in their order, and the signature of the Dock they were arranged for.
        let apps: [[String: Any]]
        let dock: [String]
        /// How the Dock is to hide and where, and how it was then. Nil from earlier versions.
        var timing: (chosen: DockTiming, dock: DockTiming)?
    }

    /// Nil removes it.
    func savePending(_ pending: Pending?) {
        guard let pending else {
            try? FileManager.default.removeItem(at: pendingURL)
            return
        }
        var values: [String: Any] = ["apps": pending.apps, "dock": pending.dock]
        if let timing = pending.timing {
            values["timing"] = try? PropertyListEncoder().encode(timing.chosen)
            values["dockTiming"] = try? PropertyListEncoder().encode(timing.dock)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            .write(to: pendingURL, options: .atomic)
    }

    func loadPending() -> Pending? {
        guard let data = try? Data(contentsOf: pendingURL),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = values["apps"] as? [[String: Any]], let dock = values["dock"] as? [String] else { return nil }
        func timing(_ key: String) -> DockTiming? {
            (values[key] as? Data).flatMap { try? PropertyListDecoder().decode(DockTiming.self, from: $0) }
        }
        let pair = timing("timing").flatMap { chosen in timing("dockTiming").map { (chosen: chosen, dock: $0) } }
        return Pending(apps: apps, dock: dock, timing: pair)
    }

    // Those above are for `AppliedDock`, and the two below for `DockWriter`. No one else uses them, but that
    // `AppliedDock` also goes by the second.

    private var plainURL: URL { directory.appending(path: "plain-dock.plist") }
    /// The signature of the Dock as the last "apply" left it.
    private var arrangedURL: URL { directory.appending(path: "applied.plist") }

    var hasPlain: Bool { FileManager.default.fileExists(atPath: plainURL.path) }

    func savePlain(_ dock: PlainDock) throws {
        let values: [String: Any] = ["apps": dock.apps, "others": dock.others, "plain": dock.plain, "returnedDots": dock.returnedDots]
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            .write(to: plainURL, options: .atomic)
    }

    func loadPlain() -> PlainDock? {
        guard let data = try? Data(contentsOf: plainURL),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = values["apps"] as? [[String: Any]], let others = values["others"] as? [[String: Any]]
        else { return nil }
        // Earlier versions left the dots off.
        return PlainDock(
            apps: apps, others: others, plain: values["plain"] as? [String] ?? [],
            returnedDots: values["returnedDots"] as? Bool ?? false
        )
    }

    func removePlain() { try? FileManager.default.removeItem(at: plainURL) }

    func saveArranged(_ signature: [String]) {
        try? PropertyListEncoder().encode(signature).write(to: arrangedURL, options: .atomic)
    }

    func loadArranged() -> [String]? {
        try? PropertyListDecoder().decode([String].self, from: Data(contentsOf: arrangedURL))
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
