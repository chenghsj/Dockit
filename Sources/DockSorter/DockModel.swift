import AppKit
import DockSorterCore
import Observation

@MainActor @Observable
final class DockModel {
    enum Status: Equatable {
        case success(String), failure(String)
    }

    /// Order within a category follows the order of this list.
    var tiles: [DockTile] = []
    var placement: [String: String] = [:]
    var settings: SorterSettings
    private(set) var backups: [DockBackup] = []
    /// The Dock before this app first changed it.
    private(set) var originalBackup: DockBackup?
    /// Every app that can be in the Dock, sorted by name, including those already there.
    private var pool: [DockTile] = []
    private var installed: [DockTile] = []
    var isApplying = false
    var status: Status?

    private(set) var canUndo = false
    private(set) var canRedo = false
    /// The window's undo manager, so the Edit menu and text fields keep working as usual.
    @ObservationIgnored var undoManager: UndoManager? { didSet { refreshUndoState() } }

    /// The Dock as last read, to detect pending changes here and outside changes there.
    var dockSignature: [String] = []
    var dockTiming = DockTiming()
    /// How the Dock should hide, once applied.
    var timing = DockTiming()
    /// Folders and files on the right side of the Dock. Shown, but never changed.
    private(set) var others: [DockTile] = []
    let preferences: DockPreferences
    let storage: Storage
    private let appFolders: [URL]
    @ObservationIgnored var icons: [String: NSImage] = [:]

    convenience init() {
        // Test runs point these at a scratch domain and folder so the real Dock is never touched.
        let environment = ProcessInfo.processInfo.environment
        let directory = environment["DOCK_SORTER_DATA_DIR"].map { URL(fileURLWithPath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "DockSorter")
        self.init(
            preferences: DockPreferences(domain: environment["DOCK_SORTER_DOMAIN"] ?? DockPreferences.systemDomain),
            storage: Storage(directory: directory)
        )
    }

    init(preferences: DockPreferences, storage: Storage, appFolders: [URL] = InstalledApps.folders) {
        self.appFolders = appFolders
        self.preferences = preferences
        self.storage = storage
        settings = storage.loadSettings()
        storage.adoptOriginal()
        loadBackups()
        reload(force: true)
    }

    func loadBackups() {
        backups = storage.backups()
        originalBackup = storage.original
    }

    /// Where the apps for groups are kept.
    var groupFolder: URL { storage.folderDirectory }

    // A drag changes the arrangement as it goes, so every view previews the result.
    // Nothing is saved, and no undo step is recorded, until it ends.
    var dragOrigin: Snapshot?
    /// The apps in each category when the drag began.
    var dragStart: [[String]] = []
    /// The lines from before a drag, which does not change the Dock yet.
    @ObservationIgnored var drawnLines: [Line] = []
    /// Categories that had apps when the drag began. They stay on the board even if emptied.
    var heldCategories: Set<String>?
    /// The same for groups.
    var heldGroups: Set<String> = []

    /// The group whose name is being typed.
    var renaming: String?
    var newName = ""

    // MARK: Reading

    var categories: [DockCategory] { settings.categories }
    var filledCategories: [DockCategory] { categories.filter { !tiles(in: $0.id).isEmpty } }

    /// An app outside any group, or a group, as one place in a category.
    enum Item: Identifiable {
        case tile(DockTile), group(AppGroup)

        var id: String {
            switch self {
            case .tile(let tile): tile.id
            case .group(let group): group.id
            }
        }
    }

    /// In the order they have in the Dock. A group is where its first app is.
    /// Groups without apps, which only exist during a drag, come last.
    func items(in categoryID: String) -> [Item] {
        var seen: Set<String> = []
        var result: [Item] = []
        for tile in tiles where placement[tile.id] == categoryID {
            if let group = group(of: tile) {
                if seen.insert(group.id).inserted { result.append(.group(group)) }
            } else {
                result.append(.tile(tile))
            }
        }
        return result + groups(in: categoryID).filter { !seen.contains($0.id) }.map(Item.group)
    }

    /// Apps outside any group that follow each other, or one group. A category shows as a row of these.
    enum Run: Identifiable {
        case tiles([DockTile]), group(AppGroup)

        var id: String {
            switch self {
            case .tiles(let tiles): "apps:" + (tiles.first?.id ?? "")
            case .group(let group): group.id
            }
        }
    }

    func runs(in categoryID: String) -> [Run] {
        var result: [Run] = []
        for item in items(in: categoryID) {
            switch item {
            case .group(let group): result.append(.group(group))
            case .tile(let tile):
                if case .tiles(let tiles) = result.last {
                    result[result.count - 1] = .tiles(tiles + [tile])
                } else {
                    result.append(.tiles([tile]))
                }
            }
        }
        return result
    }

    /// In the order they have in the Dock.
    func tiles(in categoryID: String) -> [DockTile] {
        items(in: categoryID).flatMap { item in
            switch item {
            case .tile(let tile): [tile]
            case .group(let group): tiles(in: group)
            }
        }
    }

    func looseTiles(in categoryID: String) -> [DockTile] {
        tiles.filter { placement[$0.id] == categoryID && group(of: $0) == nil }
    }

    func tiles(in group: AppGroup) -> [DockTile] {
        tiles.filter { settings.grouped[$0.key] == group.id && placement[$0.id] == group.category }
    }

    /// Groups with apps, in the order they have in the Dock. During a drag, also those that had apps when it began.
    func groups(in categoryID: String) -> [AppGroup] {
        let found = settings.groups.filter {
            $0.category == categoryID && (heldGroups.contains($0.id) || !tiles(in: $0).isEmpty)
        }
        func place(_ group: AppGroup) -> Int {
            tiles.firstIndex { settings.grouped[$0.key] == group.id && placement[$0.id] == categoryID } ?? .max
        }
        return found.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    /// Whether an app or group is in the category.
    func isIn(_ categoryID: String, _ id: String) -> Bool {
        placement[id] == categoryID || settings.groups.contains { $0.id == id && $0.category == categoryID }
    }

    func group(of tile: DockTile) -> AppGroup? {
        guard let id = settings.grouped[tile.key] else { return nil }
        return settings.groups.first { $0.id == id && $0.category == placement[tile.id] }
    }

    /// Apps that are not in the Dock.
    func library(matching search: String) -> [DockTile] {
        let used = Set(tiles.map(\.id))
        return pool.filter { tile in
            // The file name lets people find localized apps by their English name.
            !used.contains(tile.id) && (search.isEmpty || tile.label.localizedStandardContains(search)
                || tile.url?.deletingPathExtension().lastPathComponent.localizedStandardContains(search) ?? false)
        }
    }

    func loadInstalledApps() async {
        let folders = appFolders
        let apps = await Task.detached { InstalledApps.scan(folders) }.value
        installed = apps.map(DockTile.init(app:))
        rebuildPool()
    }

    private func rebuildPool() {
        // Keep apps from other folders that were just taken out of the Dock. Dock entries win, as they hold more data.
        let known = pool.filter { FileManager.default.fileExists(atPath: $0.url?.path ?? "") }
        let byID = Dictionary((known + installed + tiles).map { ($0.id, $0) }) { $1 }
        pool = byID.values.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    func tile(_ id: String) -> DockTile? {
        tiles.first { $0.id == id } ?? pool.first { $0.id == id }
    }

    /// Categories whose apps show up directly in the Dock.
    var expandedCategories: [DockCategory] { filledCategories.filter { !settings.collapsed.contains($0.id) } }
    var collapsedCategories: [DockCategory] { filledCategories.filter { settings.collapsed.contains($0.id) } }

    /// What goes in front of a category, unless it comes first.
    func separator(before categoryID: String) -> SpacerStyle { settings.separators[categoryID] ?? settings.spacer }

    /// Without `force`, keeps pending changes unless the Dock itself has changed.
    func reload(force: Bool = false) {
        guard !isApplying, dragOrigin == nil else { return }
        do {
            let contents = try preferences.read()
            let root = storage.folderDirectory
            others = DockTile.tiles(from: contents.foreignOthers(folders: root))
            if let current = contents.timing {
                // System Settings can change this too. A pending change here stays.
                if force || timing == dockTiming { timing = current }
                dockTiming = current
            }
            let signature = contents.signature(folders: root)
            guard force || signature != dockSignature else { return }
            dockSignature = signature
            let oldIDs = Set(tiles.map(\.id))
            tiles = contents.tiles(folders: root)
            gatherGroups()
            icons = [:]
            // Earlier steps refer to apps that are no longer the same, so they cannot be undone.
            if Set(tiles.map(\.id)) != oldIDs {
                undoManager?.removeAllActions(withTarget: self)
                refreshUndoState()
            }
            classify()
            rebuildPool()
        } catch {
            status = .failure(error.localizedDescription)
        }
    }

    func classify() {
        placement = Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, settings.categoryID(for: $0)) })
    }

    // MARK: Undo

    struct Snapshot {
        let tiles: [DockTile]
        let placement: [String: String]
        let settings: SorterSettings
        let timing: DockTiming
    }

    /// Call before a change. Undoing brings back the arrangement, but does not touch the Dock.
    func recordUndo(_ name: String, from origin: Snapshot? = nil) {
        let snapshot = origin ?? self.snapshot
        undoManager?.registerUndo(withTarget: self) { model in
            // Runs on the main thread, where the undo manager lives. Recording here is what makes redo work.
            MainActor.assumeIsolated {
                model.recordUndo(name)
                model.restore(snapshot)
            }
        }
        undoManager?.setActionName(name)
        refreshUndoState()
    }

    var snapshot: Snapshot {
        Snapshot(tiles: tiles, placement: placement, settings: settings, timing: timing)
    }

    func restore(_ snapshot: Snapshot) {
        dragOrigin = nil
        heldCategories = nil
        heldGroups = []
        renaming = nil
        tiles = snapshot.tiles
        placement = snapshot.placement
        settings = snapshot.settings
        timing = snapshot.timing
        status = nil
        save()
    }

    func refreshUndoState() {
        canUndo = undoManager?.canUndo ?? false
        canRedo = undoManager?.canRedo ?? false
    }

    func save() {
        // Apps that are not in the Dock right now keep their group, since they may come back.
        let groups = Dictionary(uniqueKeysWithValues: settings.groups.map { ($0.id, $0.category) })
        let places = Dictionary(tiles.map { ($0.key, placement[$0.id] ?? "") }) { first, _ in first }
        settings.grouped = settings.grouped.filter { key, id in
            groups[id].map { places[key] == nil || places[key] == $0 } ?? false
        }
        let used = Set(settings.grouped.values)
        settings.groups.removeAll { !used.contains($0.id) }
        do { try storage.save(settings) } catch { status = .failure(String(localized: "無法儲存設定：\(error.localizedDescription)")) }
    }
}
