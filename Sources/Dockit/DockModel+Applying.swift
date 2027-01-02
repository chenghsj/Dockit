import AppKit
import DockitCore

// What goes into the Dock, and putting it there.
extension DockModel {
    /// What there is to choose from for between two categories. A Dock in blocks has what cuts it first.
    var separatorKinds: [Separator.Kind] {
        settings.splitsDock ? [.gap, .line, .divider, .none] : [.line, .divider, .gap, .none]
    }

    /// What the Dock would be made of.
    private var plan: DockPlan { arrangement.plan(on: applied.site(for: timing)) }

    private func folder(for category: DockCategory) -> DockFolder {
        arrangement.folder(for: category, in: storage.folderDirectory)
    }

    /// What waits for "apply".
    var changes: AppliedDock.Changes { applied.changes(to: arrangement, timing: timing) }
    var hasChanges: Bool { !changes.isEmpty }
    /// How many places in the Dock would look different.
    var changeCount: Int { changes.count }
    var canApply: Bool { hasChanges && !isApplying && !tiles.isEmpty && dragOrigin == nil }

    /// Whether there is an arrangement to go back to. Before the first "apply" there is none.
    var canDiscard: Bool { hasChanges && applied.isKnown && !isApplying && dragOrigin == nil }

    /// Goes back to the Dock as it is: its apps in their order, with the settings it was arranged with.
    func discardChanges() {
        guard canDiscard else { return }
        endRenaming()
        recordUndo(localized("放棄變更"))
        let leavesDockPlain = settings.leavesDockPlain
        arrangement = applied.arrangement
        arrangement.settings.leavesDockPlain = leavesDockPlain
        timing = applied.timing
        rebuildPool()
        selection = []
        status = nil
        save()
    }

    func icon(for tile: DockTile) -> NSImage {
        if let icon = icons[tile.id] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: tile.url?.path ?? "")
        icons[tile.id] = icon
        return icon
    }

    func folderIcon(for category: DockCategory) -> NSImage { folderIcon(for: folder(for: category)) }

    private func folderIcon(for folder: DockFolder) -> NSImage {
        let id = folder.id
        if let icon = icons[id] { return icon }
        let icon = HelperApps.folderIcon(folder.tiles.map(icon), color: folder.color)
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

    // MARK: Writing

    /// Returns whether the Dock is now as arranged here.
    @discardableResult
    func apply() async -> Bool {
        guard canApply else { return false }
        // Only what is drawn on top of the Dock, which stays as it is, or a gap that it does without for now.
        let isSame = !isPlainForNow && timing == applied.timing && plan(of: arrangement, for: timing).signature == applied.signature
        guard changes.changesDock, !isSame else {
            applied.take(arrangement, isArranged: isSame)
            revertible = nil
            sorted = nil
            save()
            status = .success(localized("已套用到 Dock。"))
            return true
        }
        guard await put(arrangement, timing: timing == applied.timing ? nil : timing, backsUp: true) else { return false }
        revertible = backups.first
        sorted = nil
        return true
    }

    /// What the Dock is written with for an arrangement: with the gap after the last app only where an app is open that
    /// it sets apart. It would have to go again otherwise, and is a hole until then.
    private func plan(of arrangement: Arrangement, for timing: DockTiming) -> DockPlan {
        let plan = arrangement.plan(on: applied.site(for: timing))
        guard let hasExtras = hasExtras(beside: plan.apps) else { return plan }
        return arrangement.plan(on: applied.site(for: timing, chosen: arrangement, hasExtras: hasExtras))
    }

    /// Whether apps are open that would have no place of their own in a Dock with these. Nil where nothing tells.
    private func hasExtras(beside apps: [[String: Any]]) -> Bool? {
        openApps().map { DockContents(apps: apps, others: []).extras(among: $0) > 0 }
    }

    /// Arranges the Dock like this, with all that it takes.
    private func put(_ arrangement: Arrangement, timing: DockTiming?, backsUp: Bool) async -> Bool {
        let plan = plan(of: arrangement, for: timing ?? applied.timing)
        do {
            for helper in plan.helpers { try create(helper) }
        } catch {
            status = .failure(String(localized: "無法建立分隔線或資料夾，Dock 沒有變更：\(error.localizedDescription)", bundle: .shown))
            return false
        }
        return await write(arrangement.settings, message: localized("已套用到 Dock。")) {
            await writer.apply(
                plan, timing: timing, over: foundDock, settings: applied.isKnown ? applied.settings : nil, backsUp: backsUp
            )
        }
    }

    private func create(_ helper: DockPlan.Helper) throws {
        switch helper {
        case .divider(let divider): try HelperApps.create(divider)
        case .group(let group):
            try HelperApps.create(group, icon: HelperApps.folderIcon(
                group.tiles.map(icon), color: group.color, background: group.background
            ))
        case .folder(let folder): try HelperApps.create(folder, icon: folderIcon(for: folder), appIcon: icon)
        }
    }

    /// Whether `tidyGaps` has something to do. A Dock that did not keep it is not asked again and again:
    /// a leftover gap then waits for "apply" like any other change.
    func canTidyGaps(hasExtras: Bool? = nil) -> Bool {
        (applied.hasLeftoverGaps || hasExtras.map(applied.isEndWrong) ?? false)
            && applied.signature != keptGaps && !isApplying && !isPlainForNow && dragOrigin == nil
    }

    /// Takes out what a category leaves in the Dock when its last app is taken out or moved there. With `hasExtras`,
    /// which is whether apps are open that have no place of their own, the gap that sets those apart is put in or
    /// taken out as well: see `AppliedDock.followsExtras`. This is the arrangement that was applied already, so it does
    /// not wait for "apply". What does wait here is not touched.
    /// `isGoodTime` is asked again right before the Dock is written and starts again. Where it never is, as with
    /// a Dock that does not hide, the gap goes with the next "apply".
    func tidyGaps(hasExtras: Bool? = nil, _ isGoodTime: () -> Bool = { true }) async {
        guard canTidyGaps(hasExtras: hasExtras), !writer.hasPlainRecord else { return }
        let known = applied.signature
        reload()
        // Something else was done in the Dock just now, by someone who may not be done.
        guard canTidyGaps(hasExtras: hasExtras), applied.signature == known else { return }
        let plan = applied.arrangement.plan(on: applied.site(for: applied.timing, hasExtras: hasExtras))
        // The dividers are numbered, so those after the gap can be other ones now.
        let areMade = (try? plan.helpers.forEach(create)) != nil
        guard isGoodTime() else { return }
        // Until it has worked.
        keptGaps = known
        guard areMade else { return }
        isApplying = true
        let outcome = await writer.apply(plan, over: foundDock, settings: nil, backsUp: false)
        isApplying = false
        // The apps are the same, in the same order, so all that is chosen here still goes with them.
        guard outcome == .success, let contents = try? readDock(), foundDock == plan.signature else { return reload() }
        keptGaps = nil
        show(contents, .written(applied.settings))
        noteChanges()
    }

    /// Takes back the last "apply": the Dock and the arrangement here are as they were before it.
    func revertApply() async {
        guard let backup = revertible else { return }
        await restore(backup)
    }

    // MARK: Quitting

    /// Takes dividers, groups and folders out of the Dock. Its apps stay, in their order. Where this app marks open
    /// apps, the Dock does that again.
    /// Only where the settings say so, or `always`, as when the app is taken off the Mac.
    func makeDockPlain(always: Bool = false) async {
        guard settings.leavesDockPlain || always, !isApplying else { return }
        reload()
        isApplying = true
        let outcome = await writer.makePlain(over: foundDock, returningDots: applied.settings.indicator.isOwn)
        isApplying = false
        guard let outcome else { return }
        // What waits here is for the Dock that will be arranged again, and has to outlast quitting.
        if outcome == .success { isPlainForNow = true }
        revertible = nil
        show(outcome, message: "")
    }

    /// Puts back what `makeDockPlain` took out: the same Dock, or what was last applied with whatever the Dock got
    /// since. What was chosen and not applied still waits. What cannot be put back is tried again at the next start.
    func arrangeDockAgain() async {
        guard writer.beforePlain != nil else { return }
        var isDone = false
        // The Dock may be starting, as at login.
        for attempt in 0..<2 where !isDone {
            if attempt > 0 { await wait(.seconds(3)) }
            reload()
            // Nothing is left to do when something else was applied or put back meanwhile.
            guard let before = writer.beforePlain else { return }
            guard let current = try? preferences.read() else { continue }
            let root = storage.folderDirectory
            if current.hasHelpers(folders: root) {
                isDone = await turnDotsOff(before, in: current)
            } else if DockContents(apps: before.apps, others: before.others).signature(folders: root) == before.plain {
                // Nothing was taken out of it, so whatever it has by now is its user's.
                isDone = await turnDotsOff(before, in: current)
            } else if current.signature(folders: root) == before.plain {
                isDone = await write(message: localized("已套用到 Dock。")) {
                    await writer.arrangeAgain(before, over: before.plain)
                }
            } else {
                let arranged = applied.arrangement
                // Nothing to arrange is as good as done.
                let isArranged = arranged.plan(on: applied.site(for: applied.timing)).signature == applied.signature
                isDone = if arranged.tiles.isEmpty || isArranged { await turnDotsOff(before, in: current) } else {
                    // With the dots off where they were turned on meanwhile, as `readDock` has it.
                    await put(arranged, timing: before.returnedDots ? applied.timing : nil, backsUp: false)
                }
            }
        }
        // Arranged or not, from here on the Dock is what it is.
        isPlainForNow = false
        if isDone {
            writer.forgetPlain()
            noteChanges()
        } else {
            reload(.written(nil))
        }
    }

    /// The Dock's own dots make way again for the marks of this app, where `makeDockPlain` turned them on.
    private func turnDotsOff(_ before: PlainDock, in current: DockContents) async -> Bool {
        guard before.returnedDots, current.timing?.showsIndicators != false else { return true }
        return await write(message: localized("已套用到 Dock。")) { await writer.setIndicators(false, over: foundDock) }
    }

    func restore(_ backup: DockBackup) async {
        guard !isApplying else { return }
        do {
            let contents = try storage.load(backup)
            let before = snapshot
            // What is a preference and no part of that arrangement stays as it is in the Dock, and here as chosen.
            let kept = contents.settings
            let apps = kept.map { applied.apps(contents.apps, arrangedWith: $0, hasExtras: hasExtras(beside: contents.apps)) }
            let outcome = await write(kept?.keepingPreferences(of: applied.settings), message: localized("已還原 Dock。")) {
                await writer.restore(
                    apps: apps ?? contents.apps, others: contents.others, timing: contents.timing, over: foundDock,
                    settings: applied.isKnown ? applied.settings : nil, isArrangement: kept != nil
                )
            }
            guard outcome else { return }
            // Like pending moves, a pending change to the timing gives way to the backup.
            timing = applied.timing
            if let kept {
                // The arrangement that went with that Dock, so that nothing here waits to be applied again.
                arrangement = Arrangement(tiles: applied.arrangement.tiles, settings: kept.keepingPreferences(of: settings))
                save()
            } else if hasChanges {
                // An earlier backup, without the arrangement that went with it. The Dock is now one that no settings
                // here describe, so giving up changes would lead nowhere.
                applied.forget()
                noteChanges()
            }
            // Undoing brings back the arrangement from before, to apply once more if wanted.
            recordUndo(localized("還原 Dock"), from: before)
            if kept == nil, hasChanges { status = .success(localized("已還原 Dock。你的排列還留在這裡，尚未套用。")) }
        } catch {
            status = .failure(String(localized: "無法讀取備份：\(error.localizedDescription)", bundle: .shown))
        }
    }

    /// Nothing else here reads or changes the Dock while `carryOut` writes to it. Tells how that went, and
    /// returns whether it did. `settings` are those that the Dock is then arranged with, unless they stay the same.
    @discardableResult
    private func write(
        _ settings: SorterSettings? = nil, message: String, _ carryOut: () async -> DockWriter.Outcome
    ) async -> Bool {
        isApplying = true
        status = nil
        revertible = nil
        let outcome = await carryOut()
        isApplying = false
        if outcome == .success {
            // Whatever it was before, there is nothing to put back into it any more.
            writer.forgetPlain()
            isPlainForNow = false
        }
        show(outcome, settings, message: message)
        return outcome == .success
    }

    /// Loads the Dock as it is after a write, and tells how that went.
    private func show(_ outcome: DockWriter.Outcome, _ settings: SorterSettings? = nil, message: String) {
        loadBackups()
        // Nothing was written over a Dock that was changed elsewhere, and what waits here still waits.
        reload(outcome == .failure(.changedMeanwhile) ? .check : .written(outcome == .success ? settings : nil))
        status = switch outcome {
        case .success: .success(message)
        case .failure(let error): .failure(error.localizedDescription)
        }
    }

    // MARK: Old files

    /// Dividers, groups and folders from earlier arrangements, which no backup needs.
    /// None while the Dock cannot be read.
    var unusedFiles: UnusedFiles {
        // A Dock made plain still needs its dividers and groups, to be arranged again.
        guard !writer.hasPlainRecord, let dock = try? preferences.read() else { return .none }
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
