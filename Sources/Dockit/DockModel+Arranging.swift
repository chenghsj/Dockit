import AppKit
import DockitCore

// Changes to the arrangement. Each is one step to undo.
extension DockModel {
    // MARK: Arranging

    /// Puts an app in a category, adding it to the Dock if needed, before `target` when given, otherwise to the end.
    /// Without `groupID` it ends up outside any group.
    func move(tileID: String, to categoryID: String, group groupID: String? = nil, before target: String? = nil) {
        guard tileID != target, let tile = tile(tileID) else { return }
        recordUndo(tiles.contains { $0.id == tileID } ? String(localized: "移動「\(tile.label)」", bundle: .shown) : String(localized: "加入「\(tile.label)」", bundle: .shown))
        if placement[tileID] != categoryID { settings.assignments[tile.key] = categoryID }
        place(tile, in: categoryID, group: groupID, before: target)
        save()
        status = nil
    }

    func place(_ tile: DockTile, in categoryID: String, group groupID: String?, before target: String?) {
        tiles.removeAll { $0.id == tile.id }
        let index = target.flatMap { id in tiles.firstIndex { $0.id == id } } ?? tiles.endIndex
        tiles.insert(tile, at: index)
        placement[tile.id] = categoryID
        settings.grouped[tile.key] = groupID
        gatherGroups()
    }

    /// Keeps the apps of each group together, where its first one is. A group is then at one place,
    /// which stays the same when its first app leaves.
    func gatherGroups() {
        var seen: Set<String> = []
        var result: [DockTile] = []
        for tile in tiles {
            guard let group = group(of: tile) else {
                result.append(tile)
                continue
            }
            if seen.insert(group.id).inserted { result += tiles(in: group) }
        }
        if result.map(\.id) != tiles.map(\.id) { tiles = result }
    }

    /// The app that an item starts with, to put something in front of it.
    func firstTile(of itemID: String?, besides excluded: Set<String> = []) -> String? {
        guard let itemID else { return nil }
        if let group = settings.groups.first(where: { $0.id == itemID }) {
            return tiles(in: group).first { !excluded.contains($0.id) }?.id
        }
        return itemID
    }

    /// Adds an app to the category it seems to belong to.
    func add(tileID: String) {
        guard let tile = tile(tileID) else { return }
        move(tileID: tileID, to: settings.categoryID(for: tile))
    }

    func remove(tileID: String) {
        guard let tile = tiles.first(where: { $0.id == tileID }) else { return }
        recordUndo(String(localized: "移除「\(tile.label)」", bundle: .shown))
        previewRemoval(tileID: tileID)
        save()
        status = nil
    }

    func resetAssignments() {
        recordUndo(localized("重新自動分類"))
        settings.assignments = [:]
        classify()
        save()
        status = nil
    }

    func toggleCollapsed(_ id: String) {
        let isCollapsed = settings.collapsed.contains(id)
        recordUndo(isCollapsed ? localized("展開類別") : localized("收合類別"))
        settings.collapsed.formSymmetricDifference([id])
        save()
    }

    /// Pass false while a slider moves, so that the whole movement is one step to undo.
    func setDividerStyle(_ style: DividerStyle, recordsUndo: Bool = true) {
        guard style != settings.dividerStyle else { return }
        if recordsUndo { recordDividerChange() }
        settings.dividerStyle = style
        save()
    }

    func recordDividerChange() {
        recordUndo(localized("調整分隔線"))
    }

    /// Pass false for `recordsUndo` while a slider moves, so that the whole movement is one step to undo.
    func setSpacer(_ spacer: Separator, recordsUndo: Bool = true) {
        guard spacer != settings.currentSpacer else { return }
        if recordsUndo { recordSeparatorChange() }
        settings.currentSpacer = spacer
        save()
    }

    /// Nil follows the setting for all categories. In front of the first one, after the Finder, nil is nothing.
    func setSeparator(_ separator: Separator?, before categoryID: String, recordsUndo: Bool = true) {
        let isFirst = categoryID == expandedCategories.first?.id
        let key = isFirst ? SorterSettings.afterFinder : categoryID
        let separator = isFirst && separator == Separator.none ? nil : separator
        guard separator != settings.currentSeparators[key] else { return }
        if recordsUndo { recordSeparatorChange() }
        settings.currentSeparators[key] = separator
        save()
    }

    func recordSeparatorChange() {
        recordUndo(localized("變更分隔方式"))
    }

    /// What there is to choose from in front of the apps that are open without a place of their own, and in
    /// front of the folders and the Trash: there the Dock has a line of its own, which a gap covers.
    var runningSeparatorKinds: [Separator.Kind] { settings.splitsDock ? [.gap, .line, .none] : [.line, .gap, .none] }
    var foldersSeparatorKinds: [Separator.Kind] { [.gap, .line] }
    var foldersSeparatorKind: Separator.Kind { settings.cutsAtFolders ? .gap : .line }

    /// Only which of them is kept: how wide a gap there is follows the gaps between the categories.
    func setRunningSeparator(_ kind: Separator.Kind) {
        guard kind != settings.runningSeparator.kind, runningSeparatorKinds.contains(kind) else { return }
        recordUndo(localized("變更分隔方式"))
        settings.separatesRunning = kind != .none
        if kind != .none { settings.currentSeparators[SorterSettings.beforeRunning] = Separator(kind) }
        save()
    }

    /// Only a Dock in blocks has the choice: in one piece the Dock's own line is all there is.
    func setFoldersSeparator(_ kind: Separator.Kind) {
        guard settings.splitsDock, kind != foldersSeparatorKind, foldersSeparatorKinds.contains(kind) else { return }
        recordUndo(localized("變更分隔方式"))
        settings.currentSeparators[SorterSettings.beforeFolders] = kind == .line ? .line : nil
        save()
    }

    func setSeparatesRunning(_ separates: Bool) {
        guard separates != settings.separatesRunning else { return }
        recordUndo(localized("變更分隔方式"))
        settings.separatesRunning = separates
        save()
    }

    func setLeavesDockPlain(_ leaves: Bool) {
        guard leaves != settings.leavesDockPlain else { return }
        settings.leavesDockPlain = leaves
        save()
    }

    /// The colour chosen to put behind the Dock, with its opacity.
    var dockTint: NSColor? {
        settings.dockColor.flatMap { NSColor(hex: $0) }?.withAlphaComponent(settings.dockOpacity)
    }

    /// The colour that is behind the Dock now.
    var drawnTint: NSColor? {
        drawn.dockColor.flatMap { NSColor(hex: $0) }?.withAlphaComponent(drawn.dockOpacity)
    }

    func setDockTint(_ color: NSColor?) {
        let color = color?.usingColorSpace(.sRGB)
        settings.dockColor = color?.hex
        if let color { settings.dockOpacity = min(max(color.alphaComponent, 0), 1) }
        save()
    }

    func setSplitsDock(_ splits: Bool) {
        guard splits != settings.splitsDock else { return }
        recordSeparatorChange()
        settings.splitsDock = splits
        save()
    }

    func setBlockPadding(_ padding: Double) {
        let padding = min(max(padding, SorterSettings.blockPaddings.lowerBound), SorterSettings.blockPaddings.upperBound)
        guard padding != settings.blockPadding else { return }
        settings.blockPadding = padding
        save()
    }

    func setBlockCorner(_ corner: Double) {
        let corner = min(max(corner, SorterSettings.blockCorners.lowerBound), SorterSettings.blockCorners.upperBound)
        guard corner != settings.blockCorner else { return }
        settings.blockCorner = corner
        save()
    }

    /// Whether the blocks are as roomy and as round as they are to begin with.
    var hasStandardBlocks: Bool {
        let standard = SorterSettings()
        return settings.blockPadding == standard.blockPadding && settings.blockCorner == standard.blockCorner
    }

    /// Makes the blocks look as they do to begin with. This can be taken back: where a slider stood
    /// is not found again by hand.
    func resetBlocks() {
        guard !hasStandardBlocks else { return }
        let standard = SorterSettings()
        recordUndo(localized("恢復區塊預設"))
        settings.blockPadding = standard.blockPadding
        settings.blockCorner = standard.blockCorner
        save()
    }

    /// Whether a place between the categories has a separator of its own. The two places after the last
    /// app are not among them: those follow nothing, and have their own choice.
    var hasOwnSeparators: Bool { settings.currentSeparators.keys.contains { !SorterSettings.ends.contains($0) } }

    func resetSeparators() {
        guard hasOwnSeparators else { return }
        recordUndo(localized("變更分隔方式"))
        settings.currentSeparators = settings.currentSeparators.filter { SorterSettings.ends.contains($0.key) }
        save()
    }

    /// Pass false while a slider moves, so that the whole movement is one step to undo.
    func setTiming(_ timing: DockTiming, recordsUndo: Bool = true) {
        guard timing != self.timing else { return }
        if recordsUndo { recordTimingChange() }
        self.timing = timing
        status = nil
    }

    /// How open apps are marked in the Dock: not at all, with the Dock's own dots, or by this app.
    enum Marks { case none, system, own }

    var marks: Marks { settings.indicator.isOwn ? .own : timing.showsIndicators ?? true ? .system : .none }

    /// Whether this app marks open apps now. Not next to the Dock's own dots, should those have been
    /// turned on again elsewhere.
    var drawsMarks: Bool { appliedIndicators && dockTiming.showsIndicators != true }

    /// The colour of the category each app is in, by where the app is, for marks in those colours.
    var categoryColors: [String: NSColor] {
        let colors = Dictionary(settings.categories.map { ($0.id, NSColor($0.color.color)) }) { first, _ in first }
        return Dictionary(tiles.compactMap { tile in
            guard let path = tile.url?.standardizedFileURL.path, let color = placement[tile.id].flatMap({ colors[$0] })
            else { return nil }
            return (path, color)
        }) { first, _ in first }
    }

    /// The Dock's own dots are off while this app marks open apps, so this waits for "apply" either way.
    func setMarks(_ marks: Marks) {
        guard marks != self.marks else { return }
        recordUndo(localized("調整指示燈"))
        timing.showsIndicators = marks == .system
        settings.indicator.isOwn = marks == .own
        status = nil
        save()
    }

    /// What the marks of this app look like, which shows at once.
    func setIndicator(_ style: IndicatorStyle, recordsUndo: Bool = true) {
        let style = settings.indicator.keepingLook(of: style)
        guard style != settings.indicator else { return }
        if recordsUndo { recordIndicatorChange() }
        settings.indicator = style
        save()
    }

    func recordIndicatorChange() {
        recordUndo(localized("調整指示燈"))
    }

    func recordTimingChange() {
        recordUndo(localized("調整 Dock 出現方式"))
    }

    // MARK: Groups

    func createGroup(with tileID: String) {
        guard let tile = tiles.first(where: { $0.id == tileID }), let category = placement[tileID] else { return }
        recordUndo(localized("建立子群組"))
        startRenaming(addGroup([tile], to: category))
        settings.assignments[tile.key] = category
        save()
        status = nil
    }

    func addGroup(_ members: [DockTile], to categoryID: String) -> AppGroup {
        let names = Set(settings.groups.filter { $0.category == categoryID }.map(\.name))
        var name = localized("子群組")
        var number = 2
        while names.contains(name) {
            name = String(localized: "子群組 \(number)", bundle: .shown)
            number += 1
        }
        let group = AppGroup(name: name, category: categoryID)
        settings.groups.append(group)
        // The group is where its first app was.
        for (index, tile) in members.enumerated() {
            if index == 0, placement[tile.id] == categoryID {
                settings.grouped[tile.key] = group.id
            } else {
                place(tile, in: categoryID, group: group.id, before: nil)
            }
        }
        gatherGroups()
        return group
    }

    func startRenaming(_ group: AppGroup) {
        endRenaming()
        newName = group.name
        renaming = group.id
    }

    func startRenaming(_ category: DockCategory) {
        endRenaming()
        newName = category.name
        renamingCategory = category.id
    }

    func endRenaming(keepsName: Bool = true) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = renamingCategory {
            renamingCategory = nil
            guard keepsName, !name.isEmpty, let index = categories.firstIndex(where: { $0.id == id }),
                  categories[index].name != name else { return }
            recordUndo(localized("重新命名類別"))
            settings.categories[index].name = name
            save()
            return
        }
        guard let id = renaming else { return }
        renaming = nil
        guard keepsName, !name.isEmpty, let index = settings.groups.firstIndex(where: { $0.id == id }),
              settings.groups[index].name != name else { return }
        recordUndo(localized("重新命名子群組"))
        settings.groups[index].name = name
        save()
    }

    /// Moves the group with its apps, to the end of the category.
    func move(_ group: AppGroup, to categoryID: String) {
        guard group.category != categoryID else { return }
        recordUndo(localized("移動子群組"))
        for tile in tiles(in: group) { settings.assignments[tile.key] = categoryID }
        place(group, in: categoryID, before: nil)
        save()
        status = nil
    }

    /// In front of the app or group `itemID`, or at the end of the category.
    func place(_ group: AppGroup, in categoryID: String, before itemID: String?) {
        let members = tiles(in: group)
        let target = itemID == group.id ? nil : firstTile(of: itemID)
        tiles.removeAll { tile in members.contains { $0.id == tile.id } }
        // The end of the category, and not of the whole Dock, so that the apps stay in order.
        let end = tiles.lastIndex { placement[$0.id] == categoryID }.map { $0 + 1 } ?? tiles.endIndex
        tiles.insert(contentsOf: members, at: target.flatMap { id in tiles.firstIndex { $0.id == id } } ?? end)
        for tile in members { placement[tile.id] = categoryID }
        settings.groups.removeAll { $0.id == group.id }
        var group = group
        group.category = categoryID
        settings.groups.append(group)
        gatherGroups()
    }

    func setBackground(_ background: String?, of group: AppGroup) {
        guard let index = settings.groups.firstIndex(where: { $0.id == group.id }),
              settings.groups[index].background != background else { return }
        recordUndo(localized("變更子群組底色"))
        settings.groups[index].background = background
        save()
        status = nil
    }

    /// The apps stay in the category.
    func dissolve(_ group: AppGroup) {
        recordUndo(localized("解散子群組"))
        settings.groups.removeAll { $0.id == group.id }
        save()
        status = nil
    }

    // MARK: Categories

    func saveCategory(_ category: DockCategory) {
        guard !categories.contains(category) else { return }
        recordUndo(categories.contains { $0.id == category.id } ? localized("編輯類別") : localized("新增類別"))
        if let index = categories.firstIndex(where: { $0.id == category.id }) {
            settings.categories[index] = category
        } else {
            let end = categories.firstIndex { $0.id == DockCategory.other.id } ?? categories.endIndex
            settings.categories.insert(category, at: end)
        }
        save()
    }

    func deleteCategory(_ id: String) {
        guard id != DockCategory.other.id else { return }
        recordUndo(localized("刪除類別"))
        settings.categories.removeAll { $0.id == id }
        settings.assignments = settings.assignments.filter { $0.value != id }
        settings.groups.removeAll { $0.category == id }
        settings.separators[id] = nil
        settings.blockSeparators[id] = nil
        settings.collapsed.remove(id)
        for tile in tiles where placement[tile.id] == id {
            placement[tile.id] = settings.categoryID(for: tile)
        }
        save()
    }

    /// Puts the categories that have apps in this order. Empty ones keep their places.
    func reorderCategories(_ ids: [String]) {
        guard ids != filledCategories.map(\.id), Set(ids) == Set(filledCategories.map(\.id)) else { return }
        recordUndo(localized("移動類別"))
        setCategoryOrder(ids)
        save()
    }

    func setCategoryOrder(_ ids: [String]) {
        let byID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var next = ids.makeIterator()
        let filled = Set(ids)
        settings.categories = categories.map { category in
            filled.contains(category.id) ? next.next().flatMap { byID[$0] } ?? category : category
        }
    }

    /// Swaps a category with the next one of its kind, skipping empty ones. A category whose apps are in the Dock
    /// one by one only trades places with another such one, and a folder with a folder: anything else would
    /// change nothing in the Dock.
    func shiftCategory(_ id: String, by offset: Int) {
        guard let other = neighbour(of: id, offset: offset) else { return }
        var ids = filledCategories.map(\.id)
        guard let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: other) else { return }
        ids.swapAt(from, to)
        reorderCategories(ids)
    }

    func neighbour(of id: String, offset: Int) -> String? {
        let isFolder = settings.collapsed.contains(id)
        let alike = filledCategories.filter { settings.collapsed.contains($0.id) == isFolder }
        guard let index = alike.firstIndex(where: { $0.id == id }),
              alike.indices.contains(index + offset) else { return nil }
        return alike[index + offset].id
    }

    func setCollapsed(_ isCollapsed: Bool, _ id: String) {
        guard settings.collapsed.contains(id) != isCollapsed else { return }
        toggleCollapsed(id)
    }
}
