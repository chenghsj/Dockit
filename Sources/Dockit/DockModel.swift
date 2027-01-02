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

    /// What is chosen here. It waits for "apply", as `timing` does.
    var arrangement: Arrangement
    private(set) var backups: [DockBackup] = []
    /// The Dock before this app first changed it.
    private(set) var originalBackup: DockBackup?
    /// Every app that can be in the Dock, sorted by name, including those already there.
    private var pool: [DockTile] = []
    private var installed: [DockTile] = []
    var isApplying = false
    var status: Status?
    /// How far the Mac's model is with being asked where the apps belong. Nil when it is not.
    var sorting: Sorting?
    /// What the last sorting moved, for as long as that is marked.
    var sorted: Sorted?
    @ObservationIgnored var sortingTask: Task<Void, Never>?
    /// What is asked about the categories that the rules do not know. Tests answer in its place.
    @ObservationIgnored var sortingModel = SortingModel.apple
    /// The backup from the last "apply", while going back to it is still on offer.
    var revertible: DockBackup?

    private(set) var canUndo = false
    private(set) var canRedo = false
    /// The window's undo manager, so the Edit menu and text fields keep working as usual.
    @ObservationIgnored var undoManager: UndoManager? { didSet { refreshUndoState() } }

    /// How the Dock should hide and where, once applied.
    var timing = DockTiming()
    /// What the Dock has of all that.
    var applied: AppliedDock
    /// Folders and files on the right side of the Dock. Shown, but never changed.
    private(set) var others: [DockTile] = []
    let preferences: DockPreferences
    let storage: Storage
    let writer: DockWriter
    /// Whether the Dock has been made plain for the time between quitting and starting, and is still to be
    /// arranged again. It counts as arranged until then, or what waits would be measured against a plain one.
    var isPlainForNow: Bool
    /// What the Dock was really made of when it was last read, plain or not. It is only written to while it still is.
    private(set) var foundDock: [String] = []
    /// The apps that are open and show in the Dock, by identifier, for whether the gap in front of those without a place
    /// of their own is to be in a Dock that is written. Nil where nothing tells: the gap then stays as it is.
    @ObservationIgnored var openApps: () -> [String?]? = { nil }
    /// Lets some time pass, for the Dock to start.
    let wait: DockWriter.Wait
    private let appFolders: [URL]
    @ObservationIgnored var icons: [String: NSImage] = [:]

    /// `watcher` tells which apps are open, and whether the gap in front of those may come and go by itself.
    convenience init(watcher: DockWatcher) {
        // Test runs point these at a scratch domain and folder so the real Dock is never touched.
        let environment = ProcessInfo.processInfo.environment
        let scratch = environment["DOCKIT_DATA_DIR"].map { URL(fileURLWithPath: $0) }
        if scratch == nil { DataFolder.standard.adopt() }
        // Where the move did not work, the former folder stays in use.
        let directory = scratch ?? DataFolder.inUse.current
        self.init(
            preferences: DockPreferences(domain: environment["DOCKIT_DOMAIN"] ?? DockPreferences.systemDomain),
            storage: Storage(directory: directory), mayTidyEnd: watcher.mayTidyEnd
        )
        openApps = { [weak watcher] in watcher?.openApps }
    }

    init(
        preferences: DockPreferences, storage: Storage, mayTidyEnd: Bool = false, appFolders: [URL] = InstalledApps.folders,
        wait: @escaping DockWriter.Wait = { try? await Task.sleep(for: $0) }
    ) {
        self.appFolders = appFolders
        self.preferences = preferences
        self.storage = storage
        self.wait = wait
        writer = DockWriter(store: preferences, storage: storage, wait: wait)
        isPlainForNow = writer.hasPlainRecord
        let settings = storage.loadSettings()
        arrangement = Arrangement(settings: settings)
        applied = AppliedDock(storage: storage, chosen: settings, mayTidyEnd: mayTidyEnd)
        storage.adoptOriginal()
        loadBackups()
        load()
    }

    /// Everything as the Dock has it, and what waited when the app quit: an order that was not applied, unless
    /// the Dock has changed since, and how the Dock is to hide.
    private func load() {
        do {
            show(try readDock())
            let waiting = applied.waiting()
            timing = applied.timing
            if let chosen = waiting.timing { timing = chosen }
            matchIndicators()
            arrangement = Arrangement(tiles: waiting.tiles ?? applied.arrangement.tiles, settings: settings)
            rebuildPool()
            noteChanges()
        } catch {
            status = .failure(error.localizedDescription)
        }
    }

    func loadBackups() {
        backups = storage.backups()
        originalBackup = storage.original
    }

    /// Where the apps for groups are kept.
    var groupFolder: URL { storage.folderDirectory }

    /// Whether a slider is held, and what it changed so far, which is no step yet: see `holdSlider`.
    @ObservationIgnored private var holdsSlider = false
    @ObservationIgnored private var unfinished: (name: String, origin: Snapshot)?
    /// The last change, when it was a colour that is being picked: one changes with every move of the pointer.
    @ObservationIgnored private var picked: (name: String, time: TimeInterval)?

    // A drag changes the arrangement as it goes, so every view previews the result.
    // Nothing is saved, and no undo step is recorded, until it ends.
    var dragOrigin: Snapshot?
    /// The apps in each category when the drag began.
    var dragStart: [[String]] = []
    /// Categories that had apps when the drag began. They stay on the board even if emptied.
    var heldCategories: Set<String>?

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

    var tiles: [DockTile] { arrangement.tiles }
    var placement: [String: String] { arrangement.placement }
    var settings: SorterSettings { arrangement.settings }
    var categories: [DockCategory] { arrangement.categories }
    var filledCategories: [DockCategory] { arrangement.filledCategories }
    var expandedCategories: [DockCategory] { arrangement.expandedCategories }
    var collapsedCategories: [DockCategory] { arrangement.collapsedCategories }

    typealias Item = Arrangement.Item

    func items(in categoryID: String) -> [Item] { arrangement.items(in: categoryID) }
    func tiles(in categoryID: String) -> [DockTile] { arrangement.tiles(in: categoryID) }
    func tiles(in group: AppGroup) -> [DockTile] { arrangement.tiles(in: group) }
    func looseTiles(in categoryID: String) -> [DockTile] { arrangement.looseTiles(in: categoryID) }
    func groups(in categoryID: String) -> [AppGroup] { arrangement.groups(in: categoryID) }
    func group(of tile: DockTile) -> AppGroup? { arrangement.group(of: tile) }
    func separator(before categoryID: String) -> Separator { arrangement.separator(before: categoryID) }
    func separator(before categoryID: String, isFirst: Bool) -> Separator {
        arrangement.separator(before: categoryID, isFirst: isFirst)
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

    /// Whether an app or group is in the category.
    func isIn(_ categoryID: String, _ id: String) -> Bool {
        placement[id] == categoryID || settings.groups.contains { $0.id == id && $0.category == categoryID }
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
        // The Dock's own entry for an app that was taken out here comes back as it was, wherever else the app is.
        arrangement.tile(id) ?? applied.arrangement.tile(id) ?? pool.first { $0.id == id }
    }

    // MARK: The Dock

    /// Why the Dock is read.
    enum Reason {
        /// It may have been changed elsewhere.
        case check
        /// It was just written from here, or was to be. With the settings it was arranged with, when it was that.
        case written(SorterSettings?)
    }

    func readDock() throws -> DockContents {
        let current = try preferences.read()
        foundDock = current.signature(folders: storage.folderDirectory)
        guard isPlainForNow else { return current }
        var contents = writer.arranged(current) ?? current
        contents.timing = current.timing
        // On only until the marks of this app are back.
        if writer.beforePlain?.returnedDots == true { contents.timing?.showsIndicators = false }
        return contents
    }

    /// Takes what the Dock is made of. The answer is what its user moved in it.
    @discardableResult
    func show(_ contents: DockContents, _ reason: Reason = .written(nil)) -> [Arrangement.Move] {
        others = DockTile.tiles(from: contents.foreignOthers(folders: storage.folderDirectory))
        guard case .written(let settings) = reason else { return applied.see(contents, isOwn: false) }
        return applied.see(contents, isOwn: true, written: settings)
    }

    /// Reads the Dock again. What is chosen here and waits stays, and what was done in the Dock itself is added to it.
    /// After writing from here the order of the apps is the Dock's.
    func reload(_ reason: Reason = .check) {
        guard !isApplying, dragOrigin == nil else { return }
        do {
            let contents = try readDock()
            let before = applied
            let moves = show(contents, reason)
            // System Settings can change this too. A choice that waits stays.
            timing = timing.rebased(from: before.timing, onto: applied.timing)
            if applied.timing != before.timing { matchIndicators() }
            guard applied.signature != before.signature else { return noteChanges() }
            var isOwn = false
            if case .written = reason { isOwn = true }
            let known = Arrangement(tiles: before.arrangement.tiles, settings: settings).tiles.map(\.id)
            let hasOrder = !isOwn && !known.isEmpty && tiles.map(\.id) != known
            let oldIDs = Set(tiles.map(\.id))
            arrangement.adopt(moves)
            arrangement = Arrangement(
                tiles: hasOrder ? arrangement.tiles(following: applied.arrangement, from: before.arrangement) : applied.arrangement.tiles,
                settings: settings
            )
            icons = [:]
            // Earlier steps refer to apps that are no longer the same, so they cannot be undone.
            if Set(tiles.map(\.id)) != oldIDs {
                undoManager?.removeAllActions(withTarget: self)
                (unfinished, picked) = (nil, nil)
                refreshUndoState()
            }
            rebuildPool()
            if moves.isEmpty { noteChanges() } else { save() }
        } catch {
            status = .failure(error.localizedDescription)
        }
    }

    /// Marks of this app's own go with the Dock's dots turned off. That is one choice, of which the Dock has a half
    /// and the settings the other: read by themselves, the two may not go together.
    private func matchIndicators() {
        if settings.indicator.isOwn { timing.showsIndicators = false }
    }

    // MARK: Undo

    /// All that is chosen here, which is what undoing a step brings back.
    struct Snapshot: Equatable {
        var arrangement: Arrangement
        var timing: DockTiming
    }

    /// Changes the arrangement: every command does it with this. It is one step to undo, and is saved. A change that
    /// comes to nothing is none.
    func change(_ name: String, _ edit: (inout Arrangement) -> Void) {
        changeAll(name) { edit(&$0.arrangement) }
    }

    /// The same for how the Dock looks.
    func changeLook(_ name: String, pickedAt time: TimeInterval? = nil, _ edit: (inout DockLook) -> Void) {
        changeAll(name, pickedAt: time) { edit(&$0.arrangement.settings.look) }
    }

    /// The same for everything that is chosen. While a slider is held, all it changes is one step.
    ///
    /// `time` is for a colour that is being picked: nothing tells when that ends. Such a change is one step with
    /// the one before it, if that has the same name and is no more than a second older. The step is there from the
    /// first change on, so that it can be undone at once. A colour that is picked back to where it was leaves it.
    func changeAll(_ name: String, pickedAt time: TimeInterval? = nil, _ edit: (inout Snapshot) -> Void) {
        let before = snapshot
        var changed = before
        edit(&changed)
        if changed.arrangement != before.arrangement { changed.arrangement.settle() }
        guard changed != before else { return }
        if let time {
            if picked.map({ $0.name != name || time - $0.time > 1 }) ?? true { recordUndo(name) }
        } else if !holdsSlider {
            recordUndo(name)
        } else if unfinished?.name != name {
            finishStep()
            unfinished = (name, before)
        }
        picked = time.map { (name, $0) }
        status = nil
        if changed.timing != before.timing { timing = changed.timing }
        guard changed.arrangement != before.arrangement else { return noteChanges() }
        arrangement = changed.arrangement
        save()
    }

    /// For a slider's `onEditingChanged`. All that changes while it is held is one step to undo, with the name of the
    /// first change, and none when everything is as it was once the slider is let go.
    /// The step is only recorded then: recording one empties what can be redone, and cannot be taken back.
    func holdSlider(_ isHeld: Bool) {
        finishStep()
        holdsSlider = isHeld
    }

    /// Records what a slider changed so far.
    private func finishStep() {
        guard let step = unfinished else { return }
        unfinished = nil
        if step.origin != snapshot { register(step.name, from: step.origin) }
    }

    /// Call before a change. Undoing brings back the arrangement, but does not touch the Dock.
    func recordUndo(_ name: String, from origin: Snapshot? = nil) {
        finishStep()
        register(name, from: origin ?? snapshot)
    }

    private func register(_ name: String, from snapshot: Snapshot) {
        undoManager?.registerUndo(withTarget: self) { model in
            // Runs on the main thread, where the undo manager lives. Recording here is what makes redo work.
            MainActor.assumeIsolated {
                model.register(name, from: model.snapshot)
                model.restore(snapshot)
            }
        }
        undoManager?.setActionName(name)
        refreshUndoState()
        picked = nil
        revertible = nil
    }

    var snapshot: Snapshot {
        Snapshot(arrangement: arrangement, timing: timing)
    }

    func restore(_ snapshot: Snapshot) {
        dragOrigin = nil
        heldCategories = nil
        renaming = nil
        renamingCategory = nil
        // What a slider that is still held did so far goes along, and comes back with redo. It is too late to make
        // it a step of its own: what is recorded while the manager undoes is for redo.
        (unfinished, picked) = (nil, nil)
        // Not a part of the arrangement, and nothing that a step changed.
        let leavesDockPlain = settings.leavesDockPlain
        arrangement = snapshot.arrangement
        arrangement.settings.leavesDockPlain = leavesDockPlain
        arrangement.heldGroups = []
        timing = snapshot.timing
        status = nil
        save()
    }

    func refreshUndoState() {
        canUndo = undoManager?.canUndo ?? false
        canRedo = undoManager?.canRedo ?? false
    }

    /// Ends a change.
    func save() {
        arrangement.settle()
        do { try storage.save(settings) } catch { status = .failure(String(localized: "無法儲存設定：\(error.localizedDescription)", bundle: .shown)) }
        noteChanges()
    }

    /// Keeps what has to outlast quitting.
    func noteChanges() {
        guard dragOrigin == nil, !isApplying else { return }
        applied.note(arrangement, timing: timing, isPlain: writer.hasPlainRecord)
    }
}
