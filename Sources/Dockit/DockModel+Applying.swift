import AppKit
import DockitCore

// What goes into the Dock, and putting it there.
extension DockModel {
    private var sections: [DockSection] {
        expandedCategories.enumerated().map { index, category in
            let separator = separator(before: category.id, isFirst: index == 0)
            let gap: DockSection.Gap = switch separator.kind {
            case .none: .none
            case .gap, .line: .blank(halves: separator.halves)
            case .divider:
                .divider(DockDivider(
                    index: index, style: settings.dividerStyle, before: category, isAcross: (timing.side ?? .bottom) != .bottom,
                    in: storage.dividerDirectory
                ))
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

    /// The gap in front of the running apps, in halves of an item: a thin line's in a Dock in one piece,
    /// and as wide as the gaps between the other blocks in a Dock in blocks.
    var runningGapHalves: Int {
        let between = settings.currentSpacer
        return settings.splitsDock && between.kind == .gap ? between.halves : Separator.line.halves
    }

    /// The gap that is put after the last app for that. A Dock that shows suggested and recent apps has a line
    /// of its own there, in a place about half an item wide. In one piece that line is the separator, and no
    /// gap is added. In blocks the line's place is cut as well, see `DockGeometry.cut(atRecents:)`, so the gap
    /// is that much narrower.
    var trailingGapHalves: Int {
        guard settings.separatesRunning else { return 0 }
        guard dockShowsRecents else { return runningGapHalves }
        return settings.splitsDock ? max(runningGapHalves - 1, 0) : 0
    }

    /// Whether the Dock is in blocks, which it only is with the permission to record the screen.
    var isInBlocks: Bool { settings.splitsDock && DockCover.isAllowed }

    /// What there is to choose from for between two categories. A Dock in blocks has what cuts it first.
    var separatorKinds: [Separator.Kind] {
        settings.splitsDock ? [.gap, .line, .divider, .none] : [.line, .divider, .gap, .none]
    }

    /// A line to draw in the Dock, in front of the item with this URL.
    /// Without one, it goes after the last app, in front of the running apps that have no place of their own.
    struct Line {
        let url: URL?
        let category: DockCategory
        let style: DividerStyle
        /// Where it is in its gap, from 0 at the items in front of it to 1 at those after it.
        var position = 0.5
    }

    var lines: [Line] {
        guard dragOrigin == nil else { return drawnLines }
        // For the Dock as it is: with the separators and the style it was last arranged with.
        let shown = drawn
        drawnLines = zip(expandedCategories, sections).enumerated().compactMap { index, pair in
            let (category, section) = pair
            let separator = Self.separator(before: category.id, isFirst: index == 0, in: shown)
            guard separator.kind == .line, let url = section.items.first?.url else { return nil }
            return Line(url: url, category: category, style: shown.dividerStyle, position: separator.position)
        }
        if shown.separatesRunning, !drawnLines.isEmpty || !expandedCategories.isEmpty {
            drawnLines.append(Line(url: nil, category: .other, style: shown.dividerStyle))
        }
        return drawnLines
    }

    /// The categories that are in one block together when the Dock is in blocks. A new block begins wherever
    /// the Dock has a gap in front of a category. A gap with a thin line in it is left whole, and a divider
    /// that is an app, and no divider at all, are no gap.
    var blocks: [[DockCategory]] {
        expandedCategories.reduce(into: [[]]) { blocks, category in
            let isFirst = blocks[0].isEmpty
            if !isFirst, separator(before: category.id, isFirst: false).kind == .gap { blocks.append([]) }
            blocks[blocks.count - 1].append(category)
        }
    }

    private var arrangedApps: [[String: Any]] {
        DockLayout.compose(sections, leads: true, trailingGap: trailingGapHalves)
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

    /// What the Dock itself would have to be changed for.
    var changesDock: Bool { arrangedSignature != dockSignature || timing != dockTiming }
    /// What is drawn on top of the Dock and waits for "apply" all the same.
    private var changesDrawn: Bool { settings.look != drawn.look }
    var hasChanges: Bool { changesDock || changesDrawn }
    var canApply: Bool { hasChanges && !isApplying && !tiles.isEmpty && dragOrigin == nil }

    /// How many places in the Dock would look different: an app, group, gap or folder that is added,
    /// taken out or moved counts once.
    var changeCount: Int {
        let (chosen, shown) = (settings.look, drawn.look)
        var marks = chosen.indicator != shown.indicator
        // With the Dock's own dots turned on or off for it, that is the one change.
        if chosen.indicator.isOwn != shown.indicator.isOwn, timing.showsIndicators != dockTiming.showsIndicators { marks = false }
        let separators = [chosen.spacer != shown.spacer || chosen.separators != shown.separators,
                          chosen.blockSpacer != shown.blockSpacer || chosen.blockSeparators != shown.blockSeparators,
                          chosen.separatesRunning != shown.separatesRunning]
        let drawn = [
            chosen.splitsDock != shown.splitsDock,
            chosen.blockPadding != shown.blockPadding || chosen.blockCorner != shown.blockCorner,
            chosen.dockColor != shown.dockColor || chosen.dockOpacity != shown.dockOpacity,
            marks, chosen.dividerStyle != shown.dividerStyle,
            // Separators that put other gaps in the Dock are counted with those.
            separators.contains(true) && dockSignature == arrangedSignature,
        ]
        return Self.differences(dockSignature, arrangedSignature) + (timing != dockTiming ? 1 : 0) + drawn.filter { $0 }.count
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
        settings = applied.keepingPreferences(of: settings)
        // As the Dock looks now.
        settings.look = drawn.look
        timing = dockTiming
        tiles = contents.tiles(folders: storage.folderDirectory)
        gatherGroups()
        classify()
        rebuildPool()
        selection = []
        save()
        status = nil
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

    // MARK: Writing

    func apply(backsUp: Bool = true) async {
        guard canApply else { return }
        // Only what is drawn on top of the Dock, which stays as it is.
        guard changesDock else {
            noteDrawnApplied()
            revertible = nil
            save()
            status = .success(localized("已套用到 Dock。"))
            return
        }
        let folders = folders
        do {
            // The first one too: after the Finder there is nothing unless chosen, and a wide line can be.
            for case .divider(let divider) in sections.map(\.gap) { try HelperApps.create(divider) }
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
            status = .failure(String(localized: "無法建立分隔線或資料夾，Dock 沒有變更：\(error.localizedDescription)", bundle: .shown))
            return
        }
        await write(arrangedApps, folders: folders, timing: timing == dockTiming ? nil : timing, backsUp: backsUp,
                    message: localized("已套用到 Dock。"))
        if case .success = status {
            try? PropertyListEncoder().encode(dockSignature).write(to: appliedRecord, options: .atomic)
            if backsUp { revertible = backups.first }
            noteDrawnApplied()
            noteChanges()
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
    /// Only where the settings say so, or `always`, as when the app is taken off the Mac.
    func makeDockPlain(always: Bool = false) async {
        guard settings.leavesDockPlain || always, !isApplying else { return }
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
                settings = kept.keepingPreferences(of: settings)
                gatherGroups()
                classify()
                // In blocks or in one piece, as that Dock was.
                noteDrawnApplied()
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
            status = .failure(String(localized: "無法讀取備份：\(error.localizedDescription)", bundle: .shown))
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
            ? .success(String(localized: "已清除 \(unused.urls.count) 個舊檔，釋出 \(size)。", bundle: .shown))
            : .failure(String(localized: "有 \(failed) 個舊檔無法清除。", bundle: .shown))
    }
}
