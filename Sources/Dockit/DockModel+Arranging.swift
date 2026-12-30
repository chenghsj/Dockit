import AppKit
import DockitCore

// Changes to the arrangement. Each is one step to undo.
extension DockModel {
    // MARK: Arranging

    /// Puts an app in a category, adding it to the Dock if needed, before `target` when given, otherwise to the end.
    /// Without `groupID` it ends up outside any group.
    func move(tileID: String, to categoryID: String, group groupID: String? = nil, before target: String? = nil) {
        guard tileID != target, let tile = tile(tileID) else { return }
        let name = arrangement.tile(tileID) == nil ? String(localized: "加入「\(tile.label)」", bundle: .shown)
            : String(localized: "移動「\(tile.label)」", bundle: .shown)
        change(name) { $0.move(tile, to: categoryID, group: groupID, before: target) }
    }

    /// Adds an app to the category it seems to belong to.
    func add(tileID: String) {
        guard let tile = tile(tileID) else { return }
        move(tileID: tileID, to: settings.categoryID(for: tile))
    }

    func remove(tileID: String) {
        guard let tile = arrangement.tile(tileID) else { return }
        change(String(localized: "移除「\(tile.label)」", bundle: .shown)) { $0.remove(tileID) }
    }

    func resetAssignments() {
        change(localized("重新自動分類")) { $0.forgetAssignments() }
    }

    func toggleCollapsed(_ id: String) {
        change(settings.collapsed.contains(id) ? localized("展開類別") : localized("收合類別")) {
            $0.settings.collapsed.formSymmetricDifference([id])
        }
    }

    /// Pass false while a slider moves, so that the whole movement is one step to undo.
    func setDividerStyle(_ style: DividerStyle, recordsUndo: Bool = true) {
        changeLook(localized("調整分隔線"), recordsUndo: recordsUndo) { $0.dividerStyle = style }
    }

    func recordDividerChange() {
        recordUndo(localized("調整分隔線"))
    }

    /// Pass false for `recordsUndo` while a slider moves, so that the whole movement is one step to undo.
    func setSpacer(_ spacer: Separator, recordsUndo: Bool = true) {
        changeLook(localized("變更分隔方式"), recordsUndo: recordsUndo) { $0.currentSpacer = spacer }
    }

    /// Nil follows the setting for all categories. In front of the first one, after the Finder, nil is nothing.
    func setSeparator(_ separator: Separator?, before categoryID: String, recordsUndo: Bool = true) {
        let isFirst = categoryID == expandedCategories.first?.id
        let key = isFirst ? DockLook.afterFinder : categoryID
        let separator = isFirst && separator == Separator.none ? nil : separator
        changeLook(localized("變更分隔方式"), recordsUndo: recordsUndo) { $0.currentSeparators[key] = separator }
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
        changeLook(localized("變更分隔方式")) {
            $0.separatesRunning = kind != .none
            if kind != .none { $0.currentSeparators[DockLook.beforeRunning] = Separator(kind) }
        }
    }

    /// Only a Dock in blocks has the choice: in one piece the Dock's own line is all there is.
    func setFoldersSeparator(_ kind: Separator.Kind) {
        guard settings.splitsDock, kind != foldersSeparatorKind, foldersSeparatorKinds.contains(kind) else { return }
        changeLook(localized("變更分隔方式")) { $0.currentSeparators[DockLook.beforeFolders] = kind == .line ? .line : nil }
    }

    func setSeparatesRunning(_ separates: Bool) {
        changeLook(localized("變更分隔方式")) { $0.separatesRunning = separates }
    }

    /// Nothing of the arrangement, and so no step to undo.
    func setLeavesDockPlain(_ leaves: Bool) {
        guard leaves != settings.leavesDockPlain else { return }
        arrangement.settings.leavesDockPlain = leaves
        save()
    }

    /// The colour chosen to put behind the Dock, with its opacity.
    var dockTint: NSColor? { settings.look.tint }

    /// A colour that is being picked changes with every move of the pointer, which is one step to undo.
    func setDockTint(_ color: NSColor?) {
        let color = color?.usingColorSpace(.sRGB)
        let now = ProcessInfo.processInfo.systemUptime
        let before = arrangement
        changeLook(localized("Dock 底色"), recordsUndo: color == nil || now - tintedAt > 1) {
            $0.dockColor = color?.hex
            if let color { $0.dockOpacity = min(max(color.alphaComponent, 0), 1) }
        }
        if color != nil, arrangement != before { tintedAt = now }
    }

    func setSplitsDock(_ splits: Bool) {
        changeLook(localized("變更分隔方式")) { $0.splitsDock = splits }
    }

    func setBlockPadding(_ padding: Double, recordsUndo: Bool = true) {
        let padding = min(max(padding, DockLook.blockPaddings.lowerBound), DockLook.blockPaddings.upperBound)
        changeLook(localized("區塊留白"), recordsUndo: recordsUndo) { $0.blockPadding = padding }
    }

    func setBlockCorner(_ corner: Double, recordsUndo: Bool = true) {
        let corner = min(max(corner, DockLook.blockCorners.lowerBound), DockLook.blockCorners.upperBound)
        changeLook(localized("圓角"), recordsUndo: recordsUndo) { $0.blockCorner = corner }
    }

    /// Whether the blocks are as roomy and as round as they are to begin with.
    var hasStandardBlocks: Bool {
        let standard = SorterSettings()
        return settings.blockPadding == standard.blockPadding && settings.blockCorner == standard.blockCorner
    }

    /// Makes the blocks look as they do to begin with.
    func resetBlocks() {
        let standard = DockLook()
        changeLook(localized("恢復區塊預設")) {
            $0.blockPadding = standard.blockPadding
            $0.blockCorner = standard.blockCorner
        }
    }

    /// Whether a place between the categories has a separator of its own. The two places after the last
    /// app are not among them: those follow nothing, and have their own choice.
    var hasOwnSeparators: Bool { settings.currentSeparators.keys.contains { !DockLook.ends.contains($0) } }

    func resetSeparators() {
        guard hasOwnSeparators else { return }
        changeLook(localized("變更分隔方式")) { look in
            look.currentSeparators = look.currentSeparators.filter { DockLook.ends.contains($0.key) }
        }
    }

    /// Pass false while a slider moves, so that the whole movement is one step to undo.
    func setTiming(_ timing: DockTiming, recordsUndo: Bool = true) {
        guard timing != self.timing else { return }
        if recordsUndo { recordTimingChange() }
        self.timing = timing
        status = nil
        noteChanges()
    }

    /// How open apps are marked in the Dock: not at all, with the Dock's own dots, or by this app.
    enum Marks { case none, system, own }

    var marks: Marks { settings.indicator.isOwn ? .own : timing.showsIndicators ?? true ? .system : .none }

    /// The Dock's own dots are off while this app marks open apps, so this waits for "apply" either way.
    func setMarks(_ marks: Marks) {
        guard marks != self.marks else { return }
        recordUndo(localized("調整指示燈"))
        timing.showsIndicators = marks == .system
        arrangement.settings.indicator.isOwn = marks == .own
        status = nil
        save()
    }

    /// What the marks of this app look like.
    func setIndicator(_ style: IndicatorStyle, recordsUndo: Bool = true) {
        let style = settings.indicator.keepingLook(of: style)
        changeLook(localized("調整指示燈"), recordsUndo: recordsUndo) { $0.indicator = style }
    }

    func recordIndicatorChange() {
        recordUndo(localized("調整指示燈"))
    }

    func recordTimingChange() {
        recordUndo(localized("調整 Dock 出現方式"))
    }

    // MARK: Groups

    func createGroup(with tileID: String) {
        group(tileIDs: [tileID])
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
            guard keepsName, !name.isEmpty, var category = categories.first(where: { $0.id == id }) else { return }
            category.name = name
            saveCategory(category, as: localized("重新命名類別"))
            return
        }
        guard let id = renaming else { return }
        renaming = nil
        guard keepsName, !name.isEmpty else { return }
        change(localized("重新命名子群組")) { $0.edit(id) { $0.name = name } }
    }

    /// Moves the group with its apps, to the end of the category.
    func move(_ group: AppGroup, to categoryID: String) {
        guard group.category != categoryID else { return }
        change(localized("移動子群組")) { $0.move(group, to: categoryID) }
    }

    func setBackground(_ background: String?, of group: AppGroup) {
        change(localized("變更子群組底色")) { $0.edit(group.id) { $0.background = background } }
    }

    /// The apps stay in the category.
    func dissolve(_ group: AppGroup) {
        change(localized("解散子群組")) { $0.dissolve(group) }
    }

    // MARK: Categories

    func saveCategory(_ category: DockCategory, as name: String? = nil) {
        let isKnown = categories.contains { $0.id == category.id }
        change(name ?? (isKnown ? localized("編輯類別") : localized("新增類別"))) { $0.save(category) }
    }

    func deleteCategory(_ id: String) {
        change(localized("刪除類別")) { $0.deleteCategory(id) }
    }

    /// Puts the categories that have apps in this order. Empty ones keep their places.
    func reorderCategories(_ ids: [String]) {
        guard Set(ids) == Set(filledCategories.map(\.id)) else { return }
        change(localized("移動類別")) { $0.setCategoryOrder(ids) }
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
