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

    /// Adds an app to the category it seems to belong to. That is the rules' choice and not its user's, so it does
    /// not count as placed by hand.
    func add(tileID: String) {
        guard let tile = tile(tileID), arrangement.tile(tileID) == nil else { return }
        change(String(localized: "加入「\(tile.label)」", bundle: .shown)) {
            $0.place(tile, in: $0.settings.categoryID(for: tile), group: nil, before: nil)
        }
    }

    func remove(tileID: String) {
        guard let tile = arrangement.tile(tileID) else { return }
        change(String(localized: "移除「\(tile.label)」", bundle: .shown)) { $0.remove(tileID) }
    }

    func resetAssignments() {
        change(localized("全部移回內建類別")) { $0.forgetAssignments() }
        // Its answers would put apps right back.
        stopSorting()
    }

    /// An app that `resetAssignments` moves.
    struct Return: Identifiable, Equatable {
        let tile: DockTile
        let from: DockCategory
        let to: DockCategory

        var id: String { tile.id }
        static func == (one: Return, other: Return) -> Bool {
            one.id == other.id && one.from == other.from && one.to == other.to
        }
    }

    /// What `resetAssignments` moves, in the order of the Dock.
    var returns: [Return] {
        var sorted = arrangement
        sorted.forgetAssignments()
        let byID = Dictionary(categories.map { ($0.id, $0) }) { first, _ in first }
        return categories.flatMap { tiles(in: $0.id) }.compactMap { tile in
            guard let from = placement[tile.id], let to = sorted.placement[tile.id], from != to,
                  let from = byID[from], let to = byID[to] else { return nil }
            return Return(tile: tile, from: from, to: to)
        }
    }

    /// Whether `resetAssignments` takes apps out of their groups, as it does where the rules have an app in another
    /// category than its group.
    var resettingSplitsGroups: Bool {
        var sorted = arrangement
        sorted.forgetAssignments()
        sorted.settle()
        return sorted.settings.grouped != settings.grouped
    }

    func toggleCollapsed(_ id: String) {
        change(settings.collapsed.contains(id) ? localized("展開類別") : localized("收合類別")) {
            $0.settings.collapsed.formSymmetricDifference([id])
        }
    }

    /// A colour of one's own is always one that is being picked.
    private func pickedAt(_ time: TimeInterval, _ tint: DividerStyle.Tint, after old: DividerStyle.Tint) -> TimeInterval? {
        guard case .custom = tint, tint != old else { return nil }
        return time
    }

    func setDividerStyle(_ style: DividerStyle, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let time = pickedAt(time, style.tint, after: settings.dividerStyle.tint)
        changeLook(localized("調整分隔線"), pickedAt: time) { $0.dividerStyle = style }
    }

    func setSpacer(_ spacer: Separator) {
        changeLook(localized("變更分隔方式")) { $0.currentSpacer = spacer }
    }

    /// Nil follows the setting for all categories. In front of the first one, after the Finder, nil is nothing.
    func setSeparator(_ separator: Separator?, before categoryID: String) {
        let isFirst = categoryID == expandedCategories.first?.id
        let key = isFirst ? DockLook.afterFinder : categoryID
        let separator = isFirst && separator == Separator.none ? nil : separator
        changeLook(localized("變更分隔方式")) { $0.currentSeparators[key] = separator }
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

    /// Any colour is one that is being picked, and none is a choice of its own.
    func setDockTint(_ color: NSColor?, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let color = color?.usingColorSpace(.sRGB)
        changeLook(localized("Dock 底色"), pickedAt: color == nil ? nil : time) {
            $0.dockColor = color?.hex
            if let color { $0.dockOpacity = min(max(color.alphaComponent, 0), 1) }
        }
    }

    func setSplitsDock(_ splits: Bool) {
        changeLook(localized("變更分隔方式")) { $0.splitsDock = splits }
    }

    func setBlockPadding(_ padding: Double) {
        let padding = min(max(padding, DockLook.blockPaddings.lowerBound), DockLook.blockPaddings.upperBound)
        changeLook(localized("區塊留白")) { $0.blockPadding = padding }
    }

    func setBlockCorner(_ corner: Double) {
        let corner = min(max(corner, DockLook.blockCorners.lowerBound), DockLook.blockCorners.upperBound)
        changeLook(localized("圓角")) { $0.blockCorner = corner }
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

    func setTiming(_ timing: DockTiming) {
        changeAll(localized("調整 Dock 出現方式")) { $0.timing = timing }
    }

    /// How open apps are marked in the Dock: not at all, with the Dock's own dots, or by this app.
    enum Marks { case none, system, own }

    var marks: Marks { settings.indicator.isOwn ? .own : timing.showsIndicators ?? true ? .system : .none }

    /// The Dock's own dots are off while this app marks open apps, so this waits for "apply" either way.
    func setMarks(_ marks: Marks) {
        guard marks != self.marks else { return }
        let before = arrangement
        changeAll(localized("調整指示燈")) {
            $0.timing.showsIndicators = marks == .system
            $0.arrangement.settings.indicator.isOwn = marks == .own
        }
        // The settings too where only the Dock's own dots change: they are half of this choice. Otherwise
        // they are saved already.
        if arrangement == before { save() }
    }

    /// What the marks of this app look like.
    func setIndicator(_ style: IndicatorStyle, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let style = settings.indicator.keepingLook(of: style)
        let time = pickedAt(time, style.tint, after: settings.indicator.tint)
        changeLook(localized("調整指示燈"), pickedAt: time) { $0.indicator = style }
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
            if let other = nameClash(name, for: id) {
                // The card said so while it was typed, but no longer does.
                status = .notice(String(localized: "已經有「\(other.name)」了，名稱沒有改。", bundle: .shown))
                return
            }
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

    /// Another category with this name, whatever the case of its letters and the space around it.
    func category(named name: String, besides id: String) -> DockCategory? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return categories.first { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The category that already has this name, which keeps the one with `id` from getting it: menus and messages
    /// only have the name to tell two apart by. Two can still share one, from before this was so or since a built-in
    /// one was brought back. Such a category keeps its name until it gets another.
    func nameClash(_ name: String, for id: String) -> DockCategory? {
        guard let other = category(named: name, besides: id) else { return nil }
        let own = categories.first { $0.id == id }?.name
        return own?.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame ? nil : other
    }

    /// What keeps the name that is being typed on a card from being taken.
    var newNameClash: DockCategory? { renamingCategory.flatMap { nameClash(newName, for: $0) } }

    /// Does nothing when the name is taken.
    func saveCategory(_ category: DockCategory, as name: String? = nil) {
        guard nameClash(category.name, for: category.id) == nil else { return }
        let isKnown = categories.contains { $0.id == category.id }
        change(name ?? (isKnown ? localized("編輯類別") : localized("新增類別"))) { $0.save(category) }
    }

    func deleteCategory(_ id: String) {
        change(localized("刪除類別")) { $0.deleteCategory(id) }
    }

    /// Those this app comes with that were deleted.
    var deletedDefaults: [DockCategory] { arrangement.deletedDefaults }

    /// Brings one of them back, with the apps that belong there by the rules, and says how many came. One without
    /// apps shows only among the empty ones.
    func restoreDefault(_ category: DockCategory) {
        guard deletedDefaults.contains(category) else { return }
        change(localized("加回內建類別")) { $0.restoreDefault(category.id) }
        // Saving failed, which matters more.
        if case .failure = status { return }
        let count = tiles(in: category.id).count
        let text = count > 0 ? String(localized: "「\(category.name)」已加回，移入 \(count) 個 app。", bundle: .shown)
            : String(localized: "「\(category.name)」已加回。", bundle: .shown)
        // As after making one of the same name in its place.
        if let other = self.category(named: category.name, besides: category.id) {
            status = .notice(text + " " + String(localized: "另一個類別也叫「\(other.name)」，改個名稱比較好分辨。", bundle: .shown))
        } else {
            status = .success(text)
        }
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
