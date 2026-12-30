import AppKit
import DockitCore
import Observation

@MainActor @Observable
final class DockModel {
    enum Status: Equatable {
        case success(String), failure(String)
        /// Something to know that is neither.
        case notice(String)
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
    /// The settings when the arrangement was last the same as the Dock. Giving up changes goes back to them.
    private(set) var appliedSettings: SorterSettings?
    /// The settings as they were last applied, which is how the Dock looks now. What this app draws on top
    /// of the Dock goes by these: its lines, blocks, colour and marks wait for "apply" like the apps and
    /// gaps do, though nothing of them is in the Dock itself. `settings` has what is chosen.
    private(set) var drawn = SorterSettings()
    /// Whether the Dock is in blocks now.
    var appliedSplits: Bool { drawn.splitsDock }
    /// Whether this app marks open apps in the Dock now.
    var appliedIndicators: Bool { drawn.indicator.isOwn }
    /// The backup from the last "apply", while going back to it is still on offer.
    var revertible: DockBackup?
    /// The apps as last read from the Dock, to tell whether their order here is another one.
    private var dockOrder: [String] = []

    private(set) var canUndo = false
    private(set) var canRedo = false
    /// The window's undo manager, so the Edit menu and text fields keep working as usual.
    @ObservationIgnored var undoManager: UndoManager? { didSet { refreshUndoState() } }

    /// The Dock as last read, to detect pending changes here and outside changes there.
    var dockSignature: [String] = []
    var dockTiming = DockTiming()
    /// Whether the Dock shows suggested and recent apps, and so has a line of its own in front of the apps
    /// that are open without a place of their own. See `trailingGapHalves`.
    private(set) var dockShowsRecents = false
    /// How the Dock should hide, once applied.
    var timing = DockTiming()
    /// Folders and files on the right side of the Dock. Shown, but never changed.
    private(set) var others: [DockTile] = []
    let preferences: DockPreferences
    let storage: Storage
    let writer: DockWriter
    /// Lets some time pass, for the Dock to start.
    let wait: DockWriter.Wait
    private let appFolders: [URL]
    @ObservationIgnored var icons: [String: NSImage] = [:]

    convenience init() {
        // Test runs point these at a scratch domain and folder so the real Dock is never touched.
        let environment = ProcessInfo.processInfo.environment
        let scratch = environment["DOCKIT_DATA_DIR"].map { URL(fileURLWithPath: $0) }
        if scratch == nil { DataFolder.standard.adopt() }
        // Where the move did not work, the former folder stays in use.
        let directory = scratch ?? DataFolder.inUse.current
        self.init(
            preferences: DockPreferences(domain: environment["DOCKIT_DOMAIN"] ?? DockPreferences.systemDomain),
            storage: Storage(directory: directory)
        )
    }

    init(
        preferences: DockPreferences, storage: Storage, appFolders: [URL] = InstalledApps.folders,
        wait: @escaping DockWriter.Wait = { try? await Task.sleep(for: $0) }
    ) {
        self.appFolders = appFolders
        self.preferences = preferences
        self.storage = storage
        self.wait = wait
        writer = DockWriter(store: preferences, storage: storage, wait: wait)
        settings = storage.loadSettings()
        appliedSettings = storage.loadApplied()
        // Kept from the start, or a choice that still waits when the app quits would count as applied.
        let kept = storage.loadDrawn()
        drawn = kept ?? settings
        if kept == nil { storage.saveDrawn(settings) }
        storage.adoptOriginal()
        loadBackups()
        // Read first: a Dock that is as arranged has nothing waiting, and reloading says so.
        let pending = storage.loadPending()
        reload(force: true)
        // An order that was not applied before quitting, unless the Dock has changed since.
        if let pending, pending.dock == dockSignature {
            tiles = DockTile.tiles(from: pending.apps)
            gatherGroups()
            classify()
            rebuildPool()
            noteChanges()
        }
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
    /// The apps that the next command is for.
    var selection: Set<String> = []
    /// Where a range of them starts.
    var selectionAnchor: String?
    /// The category whose name is being typed.
    var renamingCategory: String?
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

    /// Apps in the Dock that a search finds, in their order there.
    func docked(matching search: String) -> [DockTile] {
        tiles.filter { tile in
            tile.label.localizedStandardContains(search)
                || tile.url?.deletingPathExtension().lastPathComponent.localizedStandardContains(search) ?? false
        }
    }

    func loadInstalledApps() async {
        let folders = appFolders
        let apps = await Task.detached { InstalledApps.scan(folders) }.value
        installed = apps.map(DockTile.init(app:))
        rebuildPool()
    }

    func rebuildPool() {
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

    /// What goes in front of a category. In front of the first one, after the Finder, that is nothing
    /// unless chosen: it does not follow what goes between categories.
    func separator(before categoryID: String) -> Separator {
        separator(before: categoryID, isFirst: categoryID == expandedCategories.first?.id)
    }

    /// For where it is known already whether the category comes first.
    func separator(before categoryID: String, isFirst: Bool) -> Separator {
        Self.separator(before: categoryID, isFirst: isFirst, in: settings)
    }

    static func separator(before categoryID: String, isFirst: Bool, in settings: SorterSettings) -> Separator {
        isFirst ? settings.currentSeparators[SorterSettings.afterFinder] ?? .none
            : settings.currentSeparators[categoryID] ?? settings.currentSpacer
    }

    /// What is drawn on top of the Dock is as chosen: after "apply", or with an earlier arrangement put back.
    func noteDrawnApplied() {
        guard drawn.look != settings.look else { return }
        drawn = settings
        storage.saveDrawn(settings)
    }

    /// Without `force`, keeps pending changes unless the Dock itself has changed.
    /// `isOwnChange` is for a Dock that was just written from here, a backup for one: where its apps are
    /// says nothing about what its user wants.
    func reload(force: Bool = false, isOwnChange: Bool = false) {
        guard !isApplying, dragOrigin == nil else { return }
        do {
            let contents = try preferences.read()
            let root = storage.folderDirectory
            others = DockTile.tiles(from: contents.foreignOthers(folders: root))
            dockShowsRecents = contents.showsRecents
            if let current = contents.timing {
                // System Settings can change this too. A pending change here stays.
                if force || timing == dockTiming { timing = current }
                dockTiming = current
            }
            let signature = contents.signature(folders: root)
            guard force || signature != dockSignature else { return }
            // Before anything changes: only a Dock that was as arranged here says where its categories are.
            let categories = force || isOwnChange || changesDock ? [] : expandedCategories
            // An order made here, or apps added or taken out, gives way to the Dock's own.
            let losesOrder = !force && !isOwnChange && !dockOrder.isEmpty && tiles.map(\.id) != dockOrder
            dockSignature = signature
            let oldIDs = Set(tiles.map(\.id))
            let moved = adoptPlaces(in: contents.sections(folders: root), of: categories)
            tiles = contents.tiles(folders: root)
            gatherGroups()
            dockOrder = tiles.map(\.id)
            icons = [:]
            // Earlier steps refer to apps that are no longer the same, so they cannot be undone.
            if Set(tiles.map(\.id)) != oldIDs {
                undoManager?.removeAllActions(withTarget: self)
                refreshUndoState()
            }
            classify()
            rebuildPool()
            if moved { save() } else { noteChanges() }
            if losesOrder {
                status = .notice(localized("Dock 有變動，已重新載入。還沒套用的順序和新增的 app 沒有保留。"))
            }
        } catch {
            status = .failure(error.localizedDescription)
        }
    }

    /// An app that was dragged past a gap in the Dock itself, or dropped into the Dock, belongs to the category
    /// it was put in. Otherwise the gaps would no longer be where the categories begin.
    private func adoptPlaces(in sections: [[String]], of categories: [DockCategory]) -> Bool {
        // Without something between two categories there is no telling where one ends.
        guard sections.count == categories.count,
              categories.dropFirst().allSatisfy({ separator(before: $0.id, isFirst: false) != .none }) else { return false }
        let known = Dictionary(tiles.map { ($0.key, placement[$0.id]) }, uniquingKeysWith: { first, _ in first })
        var moved = false
        for (category, keys) in zip(categories, sections) {
            for key in keys where known[key] != category.id {
                settings.assignments[key] = category.id
                // It leaves its group, which stays where it was.
                settings.grouped[key] = nil
                moved = true
            }
        }
        return moved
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
        revertible = nil
    }

    var snapshot: Snapshot {
        Snapshot(tiles: tiles, placement: placement, settings: settings, timing: timing)
    }

    func restore(_ snapshot: Snapshot) {
        dragOrigin = nil
        heldCategories = nil
        heldGroups = []
        renaming = nil
        renamingCategory = nil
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
        do { try storage.save(settings) } catch { status = .failure(String(localized: "無法儲存設定：\(error.localizedDescription)", bundle: .shown)) }
        noteChanges()
    }

    /// For a Dock that was put back as it was before any arrangement from here: there is nothing to go back to.
    func forgetApplied() {
        appliedSettings = nil
        storage.saveApplied(nil)
    }

    /// Keeps what "give up changes" goes back to, and what has to outlast quitting.
    /// While the arrangement is the same as the Dock, its settings are the ones to go back to.
    /// While it differs, the order of its apps is kept, which the settings do not hold.
    func noteChanges() {
        guard dragOrigin == nil, !isApplying else { return }
        if hasChanges {
            storage.savePending(tiles.map(\.raw), for: dockSignature)
        } else {
            storage.savePending(nil, for: dockSignature)
            if appliedSettings != settings {
                appliedSettings = settings
                storage.saveApplied(settings)
            }
        }
    }
}
