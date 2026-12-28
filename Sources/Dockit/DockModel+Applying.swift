import AppKit
import DockitCore

// What goes into the Dock, and putting it there.
extension DockModel {
    private var sections: [DockSection] {
        expandedCategories.enumerated().map { index, category in
            let style = separator(before: category.id)
            let gap: DockSection.Gap = switch style {
            case .none: .none
            case .small, .line, .regular: .blank(halves: gapHalves(style))
            case .divider:
                .divider(DockDivider(index: index, style: settings.dividerStyle, before: category, in: storage.dividerDirectory))
            }
            return DockSection(gap: gap, items: items(in: category.id).compactMap { item in
                switch item {
                case .tile(let tile): return .tile(tile)
                case .group(let group):
                    let tiles = tiles(in: group)
                    guard !tiles.isEmpty else { return nil }
                    return .group(DockGroup(name: group.name, color: category.color, background: group.background, tiles: tiles,
                                            in: storage.folderDirectory))
                }
            })
        }
    }

    /// How many halves of an item the gap for a kind of separator takes in the Dock.
    /// In a Dock in blocks all gaps are as wide, so that the blocks are as far apart.
    func gapHalves(_ style: SpacerStyle) -> Int {
        let between = settings.splitsDock ? settings.blockDistance.halves : nil
        return switch style {
        case .none: 0
        case .small, .line: between ?? 1
        case .regular: between ?? 2
        case .divider: 2
        }
    }

    /// A line to draw in the Dock, in front of the item with this URL.
    /// Without one, it goes after the last app, in front of the running apps that have no place of their own.
    struct Line {
        let url: URL?
        let category: DockCategory
        let style: DividerStyle
    }

    var lines: [Line] {
        guard dragOrigin == nil else { return drawnLines }
        drawnLines = zip(expandedCategories, sections).dropFirst().compactMap { category, section in
            guard separator(before: category.id) == .line,
                  let url = section.items.first?.url else { return nil }
            return Line(url: url, category: category, style: settings.dividerStyle)
        }
        if settings.separatesRunning, !drawnLines.isEmpty || !expandedCategories.isEmpty {
            drawnLines.append(Line(url: nil, category: .other, style: settings.dividerStyle))
        }
        return drawnLines
    }

    /// The categories that are in one block together when the Dock is in blocks. A new block begins wherever
    /// the Dock has a gap in front of a category: a divider that is an app, and no divider at all, are no gap.
    var blocks: [[DockCategory]] {
        expandedCategories.reduce(into: [[]]) { blocks, category in
            let isApart = switch separator(before: category.id) {
            case .small, .regular, .line: true
            case .none, .divider: false
            }
            if isApart, !blocks[blocks.count - 1].isEmpty { blocks.append([]) }
            blocks[blocks.count - 1].append(category)
        }
    }

    private var arrangedApps: [[String: Any]] {
        DockLayout.compose(sections, trailingGap: settings.separatesRunning ? gapHalves(.line) : 0)
    }

    private var folders: [DockFolder] { collapsedCategories.map(folder) }

    private func folder(for category: DockCategory) -> DockFolder {
        DockFolder(
            category: category, tiles: looseTiles(in: category.id),
            groups: groups(in: category.id).map { DockFolder.Group(name: $0.name, tiles: tiles(in: $0), background: $0.background) }
                .filter { !$0.tiles.isEmpty },
            in: storage.folderDirectory
        )
    }

    /// What the Dock would be made of, to compare with what it is made of now.
    private var arrangedSignature: [String] { DockLayout.signature(arrangedApps) + folders.map { "folder:\($0.id)" } }

    var hasChanges: Bool { arrangedSignature != dockSignature || timing != dockTiming }
    var canApply: Bool { hasChanges && !isApplying && !tiles.isEmpty && dragOrigin == nil }

    /// How many places in the Dock would look different: an app, group, gap or folder that is added,
    /// taken out or moved counts once.
    var changeCount: Int {
        Self.differences(dockSignature, arrangedSignature) + (timing != dockTiming ? 1 : 0)
    }

    /// The items that are not part of the longest run both lists have in common, in the longer list.
    static func differences(_ old: [String], _ new: [String]) -> Int {
        guard old != new else { return 0 }
        var row = [Int](repeating: 0, count: new.count + 1)
        for item in old {
            var diagonal = 0
            for (index, other) in new.enumerated() {
                let above = row[index + 1]
                row[index + 1] = item == other ? diagonal + 1 : max(above, row[index])
                diagonal = above
            }
        }
        return max(old.count, new.count) - (row.last ?? 0)
    }

    /// Whether there is an arrangement to go back to. Before the first "apply" there is none.
    var canDiscard: Bool { hasChanges && appliedSettings != nil && !isApplying && dragOrigin == nil }

    /// Goes back to the Dock as it is: its apps in their order, with the settings it was arranged with.
    func discardChanges() {
        guard canDiscard, let applied = appliedSettings, let contents = try? preferences.read() else { return }
        endRenaming()
        recordUndo(localized("放棄變更"))
        let splits = settings.splitsDock
        settings = applied.keepingPreferences(of: settings)
        timing = dockTiming
        tiles = contents.tiles(folders: storage.folderDirectory)
        gatherGroups()
        classify()
        keepSplitting(splits)
        rebuildPool()
        selection = []
        save()
        status = nil
    }

    /// Whether the Dock is in blocks does not wait for "apply" either, and stays as it was chosen
    /// wherever the Dock's gaps are the same both ways.
    private func keepSplitting(_ splits: Bool) {
        guard splits != settings.splitsDock, !hasChanges else { return }
        settings.splitsDock = splits
        if hasChanges { settings.splitsDock = !splits }
    }

    func icon(for tile: DockTile) -> NSImage {
        if let icon = icons[tile.id] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: tile.url?.path ?? "")
        icons[tile.id] = icon
        return icon
    }

    func folderIcon(for category: DockCategory) -> NSImage {
        let folder = folder(for: category)
        let id = folder.id
        if let icon = icons[id] { return icon }
        let icon = HelperApps.folderIcon(
            folder.tiles.map(icon) + folder.groups.map { groupIcon($0, color: category.color) }, color: category.color
        )
        icons[id] = icon
        return icon
    }

    func icon(for group: AppGroup, in category: DockCategory) -> NSImage {
        let tiles = tiles(in: group)
        let id = (["group", category.color.rawValue, group.background ?? ""] + tiles.map(\.id)).joined(separator: "\n")
        if let icon = icons[id] { return icon }
        let icon = HelperApps.folderIcon(tiles.map(icon), color: category.color, background: group.background)
        icons[id] = icon
        return icon
    }

    private func groupIcon(_ group: DockFolder.Group, color: CategoryColor) -> NSImage {
        HelperApps.folderIcon(group.tiles.map(icon), color: color, background: group.background)
    }

    func open(_ tile: DockTile) {
        guard let url = tile.url else { return }
        let name = tile.label
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in self.status = .failure(String(localized: "無法打開「\(name)」：\(message)")) }
        }
    }

    // MARK: Writing

    func apply(backsUp: Bool = true) async {
        guard canApply else { return }
        let folders = folders
        do {
            for case .divider(let divider) in sections.dropFirst().map(\.gap) { try HelperApps.create(divider) }
            for (category, section) in zip(expandedCategories, sections) {
                for group in section.groups {
                    try HelperApps.create(group, icon: HelperApps.folderIcon(
                        group.tiles.map(icon), color: category.color, background: group.background
                    ))
                }
            }
            for (category, folder) in zip(collapsedCategories, folders) {
                try HelperApps.create(folder, icon: folderIcon(for: category), appIcon: icon) {
                    groupIcon($0, color: category.color)
                }
            }
        } catch {
            status = .failure(String(localized: "無法建立分隔線或資料夾，Dock 沒有變更：\(error.localizedDescription)"))
            return
        }
        await write(arrangedApps, folders: folders, timing: timing == dockTiming ? nil : timing, backsUp: backsUp,
                    message: localized("已套用到 Dock。"))
        if case .success = status {
            try? PropertyListEncoder().encode(dockSignature).write(to: appliedRecord, options: .atomic)
            if backsUp { revertible = backups.first }
        }
    }

    /// Takes back the last "apply": the Dock and the arrangement here are as they were before it.
    func revertApply() async {
        guard let backup = revertible else { return }
        await restore(backup)
    }

    // MARK: Quitting

    /// The Dock as it was before `makeDockPlain`, and the plain one written in its place.
    private var plainRecord: URL { storage.directory.appending(path: "plain-dock.plist") }
    /// How the Dock was arranged by the last "apply". A Dock that still is like this is ours to make plain,
    /// gaps included.
    private var appliedRecord: URL { storage.directory.appending(path: "applied.plist") }

    private func isAsApplied(_ signature: [String]) -> Bool {
        (try? PropertyListDecoder().decode([String].self, from: Data(contentsOf: appliedRecord))) == signature
    }

    /// Takes dividers, groups and folders out of the Dock. Its apps stay, in their order.
    /// What was there is kept for `arrangeDockAgain`, so no backup is made.
    func makeDockPlain() async {
        guard settings.leavesDockPlain, !isApplying else { return }
        reload()
        guard let current = try? preferences.read() else { return }
        let root = storage.folderDirectory
        let signature = current.signature(folders: root)
        // A Dock that this app never arranged is left as it is, with any gaps its user put there.
        guard current.hasHelpers(folders: root) || isAsApplied(signature) else { return }
        let plain = current.tiles(folders: root).map(\.raw)
        guard DockLayout.signature(plain) != signature else { return }
        let record: [String: Any] = ["apps": current.apps, "others": current.others, "plain": DockLayout.signature(plain)]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0),
              (try? data.write(to: plainRecord, options: .atomic)) != nil else { return }
        await write(plain, others: current.foreignOthers(folders: root), backsUp: false, checks: false, message: "")
        if case .failure = status { try? FileManager.default.removeItem(at: plainRecord) }
    }

    /// Puts back what `makeDockPlain` took out: the same Dock, or the arrangement with whatever the Dock got since.
    /// What it could not put back is tried again at the next start.
    func arrangeDockAgain() async {
        guard let data = try? Data(contentsOf: plainRecord),
              let record = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = record["apps"] as? [[String: Any]], let others = record["others"] as? [[String: Any]]
        else { return }
        var isDone = false
        // The Dock may be starting, as at login.
        for attempt in 0..<2 where !isDone {
            if attempt > 0 { try? await Task.sleep(for: .seconds(3)) }
            reload()
            guard let current = try? preferences.read() else { continue }
            let root = storage.folderDirectory
            if current.hasHelpers(folders: root) {
                isDone = true
                continue
            }
            if current.signature(folders: root) == record["plain"] as? [String] {
                await write(apps, others: others, backsUp: false, message: localized("已套用到 Dock。"))
                if case .success = status, let signature = try? preferences.read().signature(folders: root) {
                    try? PropertyListEncoder().encode(signature).write(to: appliedRecord, options: .atomic)
                }
            } else {
                // Nothing to arrange is as good as done.
                guard canApply else {
                    isDone = true
                    continue
                }
                await apply(backsUp: false)
            }
            if case .success = status { isDone = true }
        }
        if isDone { try? FileManager.default.removeItem(at: plainRecord) }
    }

    func restore(_ backup: DockBackup) async {
        guard !isApplying else { return }
        do {
            let contents = try storage.load(backup)
            let before = snapshot
            // Like pending moves, a pending change to the timing gives way to the backup.
            timing = dockTiming
            await write(contents.apps, others: contents.others, timing: contents.timing, message: localized("已還原 Dock。"))
            guard case .success = status else { return }
            if let kept = contents.settings {
                // The arrangement that went with that Dock, so that nothing here waits to be applied again.
                let splits = settings.splitsDock
                settings = kept.keepingPreferences(of: settings)
                gatherGroups()
                classify()
                keepSplitting(splits)
                save()
            } else if hasChanges {
                // An earlier backup, without the arrangement that went with it. The Dock is now one that no settings
                // here describe, so giving up changes would lead nowhere.
                forgetApplied()
            }
            // Undoing brings back the arrangement from before, to apply once more if wanted.
            recordUndo(localized("還原 Dock"), from: before)
            if hasChanges { status = .success(localized("已還原 Dock。你的排列還留在這裡，尚未套用。")) }
        } catch {
            status = .failure(String(localized: "無法讀取備份：\(error.localizedDescription)"))
        }
    }

    /// Without `others`, keeps what is on the right side now, next to our `folders`.
    private func write(
        _ apps: [[String: Any]], folders: [DockFolder] = [], others: [[String: Any]]? = nil,
        timing: DockTiming? = nil, backsUp: Bool = true, checks: Bool = true, message: String
    ) async {
        let root = storage.folderDirectory
        isApplying = true
        status = nil
        revertible = nil
        var failure: Error?
        do {
            let current = try preferences.read()
            // The Dock may have changed since it was loaded. Writing now would undo that change.
            guard current.signature(folders: root) == dockSignature else { throw DockError.changedMeanwhile }
            if backsUp { try storage.backUp(current, settings: appliedSettings) }
            let contents = DockContents(
                apps: apps, others: others ?? folders.map(\.raw) + current.foreignOthers(folders: root),
                timing: timing
            )
            try preferences.write(contents)
            try preferences.restartDock()
            // Skipped when quitting, which should not wait for the Dock.
            if checks { try? await Task.sleep(for: .seconds(1.5)) }
            guard try !checks || (preferences.read().signature(folders: root) == contents.signature(folders: root)) else {
                throw DockError.notKept
            }
        } catch {
            failure = error
        }
        isApplying = false
        loadBackups()
        reload(isOwnChange: true)
        status = failure.map { .failure($0.localizedDescription) } ?? .success(message)
    }

    // MARK: Old files

    /// Dividers, groups and folders from earlier arrangements, which no backup needs.
    /// None while the Dock cannot be read.
    var unusedFiles: UnusedFiles {
        // A Dock made plain still needs its dividers and groups, to be arranged again.
        guard !FileManager.default.fileExists(atPath: plainRecord.path), let dock = try? preferences.read() else { return .none }
        return storage.unusedFiles(dock: dock)
    }

    func removeUnusedFiles() {
        guard !isApplying else { return }
        let unused = unusedFiles
        let failed = storage.remove(unused)
        let size = ByteCountFormatter.string(fromByteCount: Int64(unused.size), countStyle: .file)
        status = failed == 0
            ? .success(String(localized: "已清除 \(unused.urls.count) 個舊檔，釋出 \(size)。"))
            : .failure(String(localized: "有 \(failed) 個舊檔無法清除。"))
    }
}
