import AppKit
import DockSorterCore

// What goes into the Dock, and putting it there.
extension DockModel {
    private var sections: [DockSection] {
        expandedCategories.enumerated().map { index, category in
            let gap: DockSection.Gap = switch separator(before: category.id) {
            case .none: .none
            case .small, .line: .small
            case .regular: .regular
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

    /// A line to draw in the Dock, in front of the item with this URL.
    struct Line {
        let url: URL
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
        return drawnLines
    }

    private var arrangedApps: [[String: Any]] { DockLayout.compose(sections) }

    private var folders: [DockFolder] { collapsedCategories.map(folder) }

    private func folder(for category: DockCategory) -> DockFolder {
        DockFolder(
            category: category, tiles: looseTiles(in: category.id),
            groups: groups(in: category.id).map { DockFolder.Group(name: $0.name, tiles: tiles(in: $0), background: $0.background) }
                .filter { !$0.tiles.isEmpty },
            in: storage.folderDirectory
        )
    }

    var hasChanges: Bool {
        DockLayout.signature(arrangedApps) + folders.map { "folder:\($0.id)" } != dockSignature || timing != dockTiming
    }
    var canApply: Bool { hasChanges && !isApplying && !tiles.isEmpty && dragOrigin == nil }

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

    func apply() async {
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
        await write(arrangedApps, folders: folders, timing: timing == dockTiming ? nil : timing, message: localized("已套用到 Dock。"))
    }

    func restore(_ backup: DockBackup) async {
        guard !isApplying else { return }
        do {
            let contents = try storage.load(backup)
            // Like pending moves, a pending change to the timing gives way to the backup.
            timing = dockTiming
            await write(contents.apps, others: contents.others, timing: contents.timing, message: localized("已還原 Dock。"))
        } catch {
            status = .failure(String(localized: "無法讀取備份：\(error.localizedDescription)"))
        }
    }

    /// Without `others`, keeps what is on the right side now, next to our `folders`.
    private func write(
        _ apps: [[String: Any]], folders: [DockFolder] = [], others: [[String: Any]]? = nil,
        timing: DockTiming? = nil, message: String
    ) async {
        let root = storage.folderDirectory
        isApplying = true
        status = nil
        var failure: Error?
        do {
            let current = try preferences.read()
            // The Dock may have changed since it was loaded. Writing now would undo that change.
            guard current.signature(folders: root) == dockSignature else { throw DockError.changedMeanwhile }
            try storage.backUp(current)
            let contents = DockContents(
                apps: apps, others: others ?? folders.map(\.raw) + current.foreignOthers(folders: root),
                timing: timing
            )
            try preferences.write(contents)
            try preferences.restartDock()
            try? await Task.sleep(for: .seconds(1.5))
            guard try preferences.read().signature(folders: root) == contents.signature(folders: root) else {
                throw DockError.notKept
            }
        } catch {
            failure = error
        }
        isApplying = false
        loadBackups()
        reload()
        status = failure.map { .failure($0.localizedDescription) } ?? .success(message)
    }

    // MARK: Old files

    /// Dividers, groups and folders from earlier arrangements, which no backup needs.
    /// None while the Dock cannot be read.
    var unusedFiles: UnusedFiles {
        guard let dock = try? preferences.read() else { return .none }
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
