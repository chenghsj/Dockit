import AppKit
import DockPopup
import DockitCore
import SwiftUI
import Testing
@testable import Dockit

/// Runs a model on a scratch preferences domain. The real Dock is never read or restarted.
@MainActor
final class Fixture {
    let preferences = DockPreferences(domain: "local.docksorter.tests.\(UUID().uuidString)")
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let model: DockModel
    /// The scratch domain keeps what is written at once, and there is no Dock to start.
    static let noWait: DockWriter.Wait = { _ in }

    /// `installed` creates real, empty apps in a folder of their own.
    init(_ apps: [(String, String)], installed: [(String, String)] = []) throws {
        let folder = directory.appending(path: "Apps")
        for (id, name) in installed {
            let contents = folder.appending(path: "\(name).app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
        }
        // Without suggested and recent apps, which a Dock shows unless that is turned off.
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanFalse, preferences.domain as CFString)
        try preferences.write(DockContents(apps: apps.map(Self.tile), others: [Self.downloads]))
        model = DockModel(preferences: preferences, storage: Storage(directory: directory), appFolders: [folder], wait: Self.noWait)
    }

    func tearDown() {
        deleteDomain(preferences.domain)
        try? FileManager.default.removeItem(at: directory)
    }

    static func tile(_ id: String, _ label: String) -> [String: Any] {
        DockItem.app(at: URL(filePath: "/Missing/\(label).app", directoryHint: .isDirectory), name: label, identifier: id).raw
    }

    static let downloads = DockItem.folder(at: URL(filePath: "/Users/me/Downloads", directoryHint: .isDirectory), name: "Downloads").raw

    var dock: [String] { get throws { try DockLayout.signature(preferences.read().apps) } }
    /// Names of what is on the right side.
    var others: [String] {
        get throws { try preferences.read().others.compactMap { DockItem($0).name } }
    }
}

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome")]

@MainActor @Suite struct DockModelTests {
    @Test func givingUpChangesGoesBackToWhatWasApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        #expect(!model.canDiscard, "Nothing to go back to before the first apply")
        model.setSpacer(.small)
        await model.apply()
        let applied = model.settings
        #expect(!model.hasChanges && model.changeCount == 0)

        model.move(tileID: "com.apple.mail", to: "browser", before: "com.apple.Safari")
        model.saveCategory(DockCategory(name: "New", symbol: "folder", color: .blue))
        model.setSpacer(.regular)
        #expect(model.hasChanges && model.canDiscard)
        // Steps of one pass through the event loop are undone together, as one click would be.
        try await Task.sleep(for: .milliseconds(50))
        model.discardChanges()
        #expect(!model.hasChanges)
        #expect(model.settings == applied)
        #expect(model.tiles(in: "browser").map(\.id) == ["com.apple.Safari", "com.google.Chrome"])
        undo.undo()
        #expect(model.hasChanges && model.settings.spacer == .regular)
        #expect(model.tiles(in: "browser").first?.id == "com.apple.mail")
    }

    @Test func gapsAndLinesAreAsWideAsChosenAndALineIsWhereItIsPut() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        // Two and a half items wide: two whole gaps and a half one.
        model.setSpacer(Separator(.gap, halves: 5))
        await model.apply()
        let gaps = try fixture.dock.filter { $0.hasPrefix("spacer:") }
        #expect(gaps.prefix(3) == ["spacer:spacer-tile", "spacer:spacer-tile", "spacer:small-spacer-tile"] && !model.hasChanges)
        // One place can have a width of its own.
        model.setSeparator(Separator(.gap, halves: 1), before: "browser")
        #expect(model.hasChanges && model.separator(before: "browser").halves == 1)
        await model.apply()
        // A thin line is in a gap as wide as chosen. Where it is in the gap is drawn by this app, which waits
        // for "apply" like the rest.
        model.setSpacer(Separator(.line, halves: 2))
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing.lines.allSatisfy { $0.position == 0.5 } && !model.applied.drawing.lines.isEmpty)
        model.setSpacer(Separator(.line, halves: 2, position: 0.2))
        #expect(model.hasChanges && !model.changes.changesDock && model.changeCount == 1 && model.settings.spacer.position == 0.2)
        #expect(model.applied.drawing.lines.allSatisfy { $0.position == 0.5 })
        // Another kind in the same place is as wide, where it has a choice.
        #expect(Separator(.line, halves: 4, position: 0.2).changed(to: .gap) == Separator(.gap, halves: 4))
        // A gap where there was none is as wide as the others, when it is told what they are.
        #expect(Separator.none.changed(to: .gap, like: Separator(.line, halves: 3)) == Separator(.gap, halves: 3))
        #expect(Separator.divider.changed(to: .line, like: .divider) == Separator(.line, halves: 1))
        #expect(Separator(.gap, halves: 4).changed(to: .divider) == .divider && Separator.divider.changed(to: .line) == .line)
        #expect(model.separatorKinds == [.line, .divider, .gap, .none])
    }

    @Test func takingBackAnApplyRestoresTheDockAndTheArrangement() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        let first = (dock: try fixture.dock, settings: model.settings)
        #expect(model.revertible != nil)

        model.move(tileID: "com.apple.mail", to: "browser")
        #expect(model.revertible == nil, "Only right after an apply")
        model.createGroup(with: "com.apple.Safari")
        model.endRenaming()
        await model.apply()
        #expect(try fixture.dock != first.dock)
        await model.revertApply()
        #expect(try fixture.dock == first.dock)
        #expect(model.settings == first.settings)
        #expect(!model.hasChanges, "Nothing waits to be applied again")
        #expect(model.status == .success("已還原 Dock。"))
    }

    @Test func restoringTheOriginalSaysThatTheArrangementWaits() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        model.move(tileID: "com.google.Chrome", to: "browser", before: "com.apple.Safari")
        await model.apply()
        await model.restore(try #require(model.originalBackup))
        #expect(model.hasChanges)
        #expect(model.status == .success("已還原 Dock。你的排列還留在這裡，尚未套用。"))
        #expect(!model.canDiscard, "That Dock was never arranged here")
    }

    @Test func anOrderThatWasNotAppliedOutlastsQuitting() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        model.move(tileID: "com.google.Chrome", to: "browser", before: "com.apple.Safari")
        #expect(model.changeCount == 1)

        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(again.tiles(in: "browser").map(\.id) == ["com.google.Chrome", "com.apple.Safari"])
        #expect(again.hasChanges && again.canDiscard)
        again.discardChanges()
        #expect(again.tiles(in: "browser").map(\.id) == ["com.apple.Safari", "com.google.Chrome"])
        // Given up, it does not come back.
        let third = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(!third.hasChanges)
    }

    @Test func commandsForSeveralAppsAreOneStepEach() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        step { model.move(tileIDs: ["com.apple.Safari", "com.google.Chrome"], to: "communication") }
        #expect(model.tiles(in: "communication").map(\.id) == ["com.apple.mail", "com.apple.Safari", "com.google.Chrome"])
        #expect(model.settings.assignments.count == 2)

        step { model.shift(tileIDs: ["com.apple.Safari", "com.google.Chrome"], by: -1) }
        #expect(model.tiles(in: "communication").map(\.id) == ["com.apple.Safari", "com.google.Chrome", "com.apple.mail"])
        model.shift(tileIDs: ["com.apple.Safari", "com.google.Chrome"], by: -1)
        #expect(model.tiles(in: "communication").first?.id == "com.apple.Safari", "Already at the front")

        step { model.group(tileIDs: ["com.google.Chrome", "com.apple.mail"]) }
        let group = try #require(model.groups(in: "communication").first)
        #expect(model.tiles(in: group).map(\.id) == ["com.google.Chrome", "com.apple.mail"])
        #expect(model.renaming == group.id)
        model.endRenaming()
        #expect(model.isGrouped(["com.apple.mail"]) && !model.isGrouped(["com.apple.Safari"]))
        step { model.ungroup(tileIDs: ["com.apple.mail"]) }
        #expect(model.tiles(in: group).map(\.id) == ["com.google.Chrome"])

        model.selection = ["com.apple.Safari", "com.apple.mail"]
        step { model.remove(tileIDs: model.selectedTiles.map(\.id)) }
        #expect(model.tiles.map(\.id) == ["com.google.Chrome"] && model.selection.isEmpty)
        undo.undo()
        #expect(model.tiles.count == 3)
        undo.undo()
        #expect(model.tiles(in: group).count == 2)
        undo.undo()
        #expect(model.settings.groups.isEmpty)
        undo.undo()
        undo.undo()
        #expect(model.tiles(in: "browser").count == 2 && model.settings.assignments.isEmpty)
        #expect(!undo.canUndo)
    }

    @Test func aNewCategoryTakesTheSelectedAppsIn() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let made = DockCategory(name: "Mine", symbol: "star", color: .pink)
        model.addCategory(made, with: ["com.apple.mail", "com.google.Chrome"])
        #expect(model.tiles(in: made.id).map(\.id) == ["com.apple.mail", "com.google.Chrome"])
        #expect(model.categories.last?.id == DockCategory.other.id, "In front of the one for everything else")
    }

    @Test func differencesCountEachPlaceOnce() {
        #expect(AppliedDock.differences(["a", "b", "c"], ["a", "b", "c"]) == 0)
        #expect(AppliedDock.differences(["a", "b", "c"], ["b", "a", "c"]) == 1)
        #expect(AppliedDock.differences(["a", "b", "c"], ["a", "b", "c", "d"]) == 1)
        #expect(AppliedDock.differences(["a", "b", "c"], ["a", "c"]) == 1)
        #expect(AppliedDock.differences([], ["a", "b"]) == 2)
    }

    @Test func appliesThenRestores() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let original = try fixture.dock
        model.setSpacer(.small)
        model.move(tileID: "com.google.Chrome", to: "browser", before: "com.apple.Safari")
        await model.apply()
        #expect(model.status == .success("已套用到 Dock。"))
        #expect(try fixture.dock
            == ["app:com.google.Chrome", "app:com.apple.Safari", "spacer:small-spacer-tile", "app:com.apple.mail"])
        #expect(!model.hasChanges)

        await model.restore(try #require(model.backups.first))
        #expect(try fixture.dock == original)
        #expect(model.backups.count == 2)
    }

    @Test func quittingLeavesAPlainDockAndStartingArrangesItAgain() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        model.createGroup(with: "com.apple.Safari")
        model.toggleCollapsed(model.placement["com.apple.mail"] ?? "")
        await model.apply()
        let arranged = try fixture.dock
        #expect(arranged.contains { $0.hasPrefix("group:") })
        #expect(try fixture.others.count == 2)
        let backups = model.backups.count

        await model.makeDockPlain()
        #expect(try Set(fixture.dock) == ["app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.mail"])
        #expect(try fixture.others == ["Downloads"])
        #expect(model.backups.count == backups)

        let again = DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
        await again.arrangeDockAgain()
        #expect(try fixture.dock == arranged)
        #expect(try fixture.others.count == 2)
        #expect(!again.hasChanges)
        #expect(again.backups.count == backups)

        // Only once, and not at all when it is turned off.
        await again.arrangeDockAgain()
        again.setLeavesDockPlain(false)
        await again.makeDockPlain()
        #expect(try fixture.dock == arranged)
    }

    /// As the app does it when it is removed, whatever is chosen for quitting. The data stays for the other copy.
    @Test func removingLeavesAPlainDockAndTheOtherCopyArrangesItAgain() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        model.createGroup(with: "com.apple.Safari")
        model.setLeavesDockPlain(false)
        await model.apply()
        let arranged = try fixture.dock
        await model.makeDockPlain(always: true)
        #expect(try Set(fixture.dock) == ["app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.mail"])

        let other = DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
        await other.arrangeDockAgain()
        #expect(try fixture.dock == arranged)
        #expect(!other.hasChanges)
    }

    @Test func anAppDraggedPastAGapInTheDockChangesCategory() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail"])
        let mail = try #require(model.placement["com.apple.mail"])

        // As the Dock writes it after Chrome was dragged to the end.
        var contents = try fixture.preferences.read()
        contents.apps.append(contents.apps.remove(at: 1))
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others))
        model.reload()
        #expect(model.placement["com.google.Chrome"] == mail)
        #expect(model.placement["com.apple.Safari"] == "browser")
        #expect(!model.hasChanges, "The gaps are where the categories begin again")
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(again.placement["com.google.Chrome"] == mail)

        // A backup put back is not taken as its user moving things.
        await model.restore(try #require(model.backups.last))
        #expect(model.placement["com.google.Chrome"] == mail)
    }

    @Test func aDockThatDoesNotKeepItsArrangementGetsItOnceMore() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.small)
        await fixture.model.apply()
        let arranged = try fixture.dock
        await fixture.model.makeDockPlain()
        let plain = try fixture.preferences.read()

        // As at login: the Dock is still starting, and at first writes back what it had.
        var waits: [Duration] = []
        var refusals = 1
        let preferences = fixture.preferences
        let again = DockModel(preferences: preferences, storage: Storage(directory: fixture.directory), appFolders: []) {
            waits.append($0)
            guard $0 == .seconds(1.5), refusals > 0 else { return }
            refusals -= 1
            try? preferences.write(plain)
        }
        await again.arrangeDockAgain()
        #expect(waits == [.seconds(1.5), .seconds(3), .seconds(1.5)])
        #expect(try fixture.dock == arranged && again.status == .success("已套用到 Dock。"))

        // Twice is enough. The next start tries again.
        await again.makeDockPlain()
        refusals = 2
        await again.arrangeDockAgain()
        #expect(again.status == .failure(DockError.notKept.localizedDescription))
        #expect(try fixture.dock == DockLayout.signature(plain.apps))
        await again.arrangeDockAgain()
        #expect(try fixture.dock == arranged)
    }

    @Test func aDockThatWasNeverArrangedIsLeftAlone() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        // A gap that its user put there.
        var contents = try fixture.preferences.read()
        contents.apps.insert(DockItem.gaps(halves: 1)[0].raw, at: 1)
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others))
        let before = try fixture.dock
        #expect(before.count == 4)
        await fixture.model.makeDockPlain()
        #expect(fixture.model.status == nil)
        await fixture.model.arrangeDockAgain()
        #expect(try fixture.dock == before)
    }

    @Test func anArrangementBroughtBackFromABackupIsMadePlainAtQuitting() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        let arranged = try fixture.dock
        model.setSpacer(.regular)
        await model.apply()
        // The Dock from before the second "apply": gaps only, so nothing in it says whose they are.
        await model.restore(try #require(model.backups.first))
        #expect(try fixture.dock == arranged && arranged.contains("spacer:small-spacer-tile"))
        await model.makeDockPlain()
        #expect(try !fixture.dock.contains { $0.hasPrefix("spacer:") })

        let again = DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
        await again.arrangeDockAgain()
        #expect(try fixture.dock == arranged)
    }

    @Test func theDockFromBeforeFirstUseKeepsItsGapsAtQuitting() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        // A gap that its user put there.
        var contents = try fixture.preferences.read()
        contents.apps.insert(DockItem.gaps(halves: 1)[0].raw, at: 1)
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others))
        model.reload()
        let before = try fixture.dock
        model.setSpacer(.regular)
        await model.apply()
        #expect(try fixture.dock != before)
        await model.restore(try #require(model.originalBackup))
        #expect(try fixture.dock == before)
        await model.makeDockPlain()
        #expect(try fixture.dock == before)
    }

    @Test func gapsOfAnAppliedArrangementGoAndComeBackWithoutPendingChanges() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        let arranged = try fixture.dock
        #expect(arranged.contains("spacer:small-spacer-tile"))
        // Changed, but not applied.
        model.setSpacer(.regular)
        await model.makeDockPlain()
        #expect(try !fixture.dock.contains { $0.hasPrefix("spacer:") })

        let again = DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
        await again.arrangeDockAgain()
        #expect(try fixture.dock == arranged, "The Dock is as it was, without what was never applied")
        #expect(again.hasChanges)
        // Quitting again still knows the arrangement as its own.
        await again.makeDockPlain()
        #expect(try !fixture.dock.contains { $0.hasPrefix("spacer:") })
    }

    @Test func applyingDividersCreatesAnAppForEach() async throws {
        let fixture = try Fixture(apps + [("com.spotify.client", "Spotify")])
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.divider)
        await model.apply()
        #expect(model.status == .success("已套用到 Dock。"))
        #expect(try fixture.dock.filter { $0.hasPrefix("spacer:local.docksorter.divider.thin") }.count == 2)
        for index in 1...2 {
            let divider = DockDivider(index: index, style: DividerStyle(), before: .other,
                                      in: fixture.directory.appending(path: "Dividers"))
            #expect(Bundle(url: divider.url)?.bundleIdentifier == divider.bundleIdentifier)
            let process = try Process.run(try #require(Bundle(url: divider.url)?.executableURL), arguments: [])
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            // A plain icon would get a grey plate from macOS. The corner of the line's icon stays clear.
            let icon = NSWorkspace.shared.icon(forFile: divider.url.path)
            let image = try #require(icon.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let bitmap = NSBitmapImageRep(cgImage: image)
            #expect(bitmap.colorAt(x: bitmap.pixelsWide / 4, y: bitmap.pixelsHigh / 2)?.alphaComponent == 0)
            let middle = (bitmap.pixelsWide / 2 - 2...bitmap.pixelsWide / 2 + 1)
                .compactMap { bitmap.colorAt(x: $0, y: bitmap.pixelsHigh / 2)?.alphaComponent }
            #expect(middle.max() ?? 0 > 0.3)
        }
    }

    @Test func undoAndRedoStepThroughChanges() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        step { model.move(tileID: "com.google.Chrome", to: "ai") }
        step { model.reorderCategories(["ai", "communication", "browser"]) }
        step { model.deleteCategory("ai") }
        #expect(model.placement["com.google.Chrome"] == "browser")

        undo.undo()
        #expect(model.placement["com.google.Chrome"] == "ai")
        #expect(model.filledCategories.map(\.id) == ["ai", "communication", "browser"])
        undo.undo()
        #expect(model.filledCategories.map(\.id) == ["browser", "communication", "ai"])
        undo.undo()
        #expect(model.placement["com.google.Chrome"] == "browser")
        #expect(model.settings.assignments.isEmpty)
        model.refreshUndoState()
        #expect(!model.canUndo && model.canRedo)

        for _ in 0..<3 { undo.redo() }
        #expect(!model.categories.contains { $0.id == "ai" })
        #expect(!undo.canRedo)
    }

    @Test func addsAndRemovesApps() async throws {
        let fixture = try Fixture(apps, installed: [("com.apple.Safari", "Safari"), ("com.spotify.client", "Spotify"),
                                                    ("com.apple.TV", "TV")])
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.loadInstalledApps()
        #expect(model.library(matching: "").map(\.label) == ["Spotify", "TV"], "Apps in the Dock are left out")
        #expect(model.library(matching: "spot").map(\.label) == ["Spotify"])

        model.setSpacer(.none)
        model.add(tileID: "com.apple.TV")
        #expect(model.placement["com.apple.TV"] == "entertainment")
        model.remove(tileID: "com.apple.mail")
        await model.apply()
        #expect(model.status == .success("已套用到 Dock。"))
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.TV"])
        #expect(!model.hasChanges)
        #expect(model.library(matching: "").map(\.label) == ["Spotify"])
    }

    @Test func removedAppCanBeUndoneAfterApplying() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        model.setSpacer(.none)
        try await Task.sleep(for: .milliseconds(20))
        model.remove(tileID: "com.apple.mail")
        await model.apply()
        undo.undo()
        await model.apply()
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.mail"])
    }

    @Test func newDividerStyleCanBeAppliedAndUndone() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.divider)
        let undo = UndoManager()
        model.undoManager = undo
        await model.apply()
        #expect(!model.hasChanges)
        var style = DividerStyle()
        style.shape = .dashed
        style.thickness = 3
        style.tint = .category
        model.setDividerStyle(style)
        #expect(model.hasChanges)
        await model.apply()
        #expect(try fixture.dock.contains("spacer:local.docksorter.divider.dashed-30-70-60-green.1"))
        #expect(Storage(directory: fixture.directory).loadSettings().dividerStyle == style)
        undo.undo()
        #expect(model.settings.dividerStyle == DividerStyle())
        #expect(NSColor(hex: "3366CC")?.hex == "3366CC")
    }

    @Test func collapsedCategoryBecomesAFolder() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let original = try fixture.preferences.read()
        model.setSpacer(.none)
        model.toggleCollapsed("browser")
        #expect(model.hasChanges)
        await model.apply()
        #expect(model.status == .success("已套用到 Dock。"))
        #expect(try fixture.dock == ["app:com.apple.mail"])
        #expect(try fixture.others == ["瀏覽器", "Downloads"])
        #expect(!model.hasChanges)

        // The folder holds an opener for each app.
        let folder = try #require(DockItem(try fixture.preferences.read().others[0]).address)
        let openers = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                  options: .skipsHiddenFiles)
        #expect(openers.map(\.lastPathComponent).sorted() == ["Chrome.app", "Safari.app"])
        let target = try String(contentsOf: folder.appending(path: "Safari.app/Contents/Resources/target"), encoding: .utf8)
        #expect(target == "/Missing/Safari.app\ncom.apple.Safari\n")

        // A fresh start still knows the apps inside, and can put them back.
        let again = DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
        #expect(again.tiles(in: "browser").map(\.label) == ["Safari", "Chrome"])
        #expect(!again.hasChanges)
        again.toggleCollapsed("browser")
        await again.apply()
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.mail"])
        #expect(try fixture.others == ["Downloads"])

        await again.restore(try #require(again.originalBackup))
        #expect(try fixture.preferences.read().apps as NSArray == original.apps as NSArray)
        #expect(try fixture.others == ["Downloads"])
    }

    @Test func blocksAreAsFarApartAsTheirGapsAreWide() async throws {
        let fixture = try Fixture(apps + [("com.apple.TV", "TV"), ("com.apple.dt.Xcode", "Xcode")])
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        model.setSeparator(.regular, before: "development")
        model.setSeparator(.divider, before: "entertainment")
        model.setRunning(.overall)
        await model.apply()
        let plain = [
            "app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail",
            "spacer:spacer-tile", "app:com.apple.dt.Xcode", "spacer:local.docksorter.divider.thin.3", "app:com.apple.TV",
            "spacer:small-spacer-tile",
        ]
        #expect(try fixture.dock == plain)
        // A Dock in blocks has separators of its own, to begin with a small gap everywhere.
        model.setSplitsDock(true)
        model.setRunning(.overall)
        #expect(model.hasChanges)
        #expect(model.separatorKinds == [.gap, .line, .divider, .none], "It can have thin lines as well")
        // Each place can have its own width. The gap in front of the running apps is as wide as most are.
        model.setSpacer(.regular)
        model.setSeparator(.large, before: "communication")
        model.setSeparator(.divider, before: "entertainment")
        await model.apply()
        let wide = ["spacer:spacer-tile", "spacer:small-spacer-tile"]
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome"] + wide + ["app:com.apple.mail"]
            + ["spacer:spacer-tile", "app:com.apple.dt.Xcode", "spacer:local.docksorter.divider.thin.3", "app:com.apple.TV"]
            + ["spacer:spacer-tile"])
        #expect(!model.hasChanges)
        // The categories are still told apart in a Dock with such gaps.
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory))
        #expect(!again.hasChanges && DockPieces.categories(again) == [["browser"], ["communication"], ["development", "entertainment"]])
        // A width waits for "apply", and can be taken back.
        undo.removeAllActions()
        model.setSeparator(.small, before: "communication")
        #expect(model.hasChanges)
        undo.undo()
        #expect(!model.hasChanges && model.settings.blockSeparators["communication"] == .large)
        // A Dock in one piece still has what it had. Giving up changes goes back to a Dock in blocks,
        // as its gaps were made for one.
        model.setSplitsDock(false)
        #expect(model.hasChanges && model.settings.spacer == .line && model.separator(before: "development") == .regular)
        model.discardChanges()
        #expect(model.settings.splitsDock && !model.hasChanges)
        // How much room the blocks have and how round they are does not touch the Dock, and waits all the same.
        model.setBlockPadding(2)
        model.setBlockCorner(-1)
        #expect(model.settings.blockPadding == 1 && model.settings.blockCorner == 0)
        #expect(model.hasChanges && !model.changes.changesDock && model.changeCount == 1 && model.applied.settings.blockPadding != 1)
        model.setBlockCorner(1)
        #expect(model.settings.blockCorner == 0.5 && SorterSettings().blockCorner == DockLook.dockCorner)
        // Back to how the blocks are to begin with, which can be taken back in one step.
        #expect(!model.hasStandardBlocks)
        // Steps that follow each other without a pause, as here, would be taken back together.
        undo.removeAllActions()
        model.resetBlocks()
        #expect(model.hasStandardBlocks && !model.hasChanges)
        #expect(model.settings.blockPadding == SorterSettings().blockPadding && model.settings.blockCorner == DockLook.dockCorner)
        undo.undo()
        #expect(model.settings.blockPadding == 1 && model.settings.blockCorner == 0.5)
    }

    @Test func theColourBehindTheDockWaitsToBeApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        model.setDockTint(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.4))
        // Chosen, and shown in the window, but not behind the Dock yet.
        #expect(model.dockTint != nil && model.applied.drawing.look.tint == nil)
        #expect(model.hasChanges && !model.changes.changesDock && model.changeCount == 1)
        // The Dock itself stays as it is, so there is nothing to take back afterwards.
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing.look.tint == model.dockTint && model.revertible == nil)
        // It is still there after the app has been opened again, and so is a choice that waits.
        model.setDockTint(nil)
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(again.applied.drawing.look.tint != nil && again.dockTint == nil && again.hasChanges)
        again.discardChanges()
        #expect(again.dockTint != nil && !again.hasChanges)
    }

    @Test func whetherTheDockIsInBlocksWaitsToBeApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        let dock = try fixture.dock
        // Blocks have small gaps to begin with, as wide as those of thin lines, so the Dock itself would stay
        // as it is. It is in blocks only once that is applied all the same, like the gaps that go with it,
        // and until then has the lines of a Dock in one piece.
        model.setSplitsDock(true)
        #expect(model.hasChanges && model.changeCount == 1 && !model.changes.changesDock && !model.applied.settings.splitsDock)
        #expect(model.applied.drawing.lines.map(\.category.id) == ["communication"])
        await model.apply()
        #expect(!model.hasChanges && model.applied.settings.splitsDock && model.applied.drawing.lines.isEmpty)
        #expect(try fixture.dock == dock && model.status == .success("已套用到 Dock。"))
        // That outlasts quitting, and so does a choice that still waits.
        #expect(DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory)).applied.settings.splitsDock)
        // What is chosen for a Dock in blocks leaves a Dock in one piece as it is.
        model.setSpacer(.regular)
        #expect(model.hasChanges && model.settings.spacer == .line && model.settings.blockSpacer == .regular)
        // Giving up changes goes back to the blocks that the Dock's gaps were made for.
        model.discardChanges()
        #expect(model.settings.splitsDock && model.settings.blockSpacer == .small && !model.hasChanges)
        // Back to one piece waits as well, can be given up, and is one step to take back.
        let undo = UndoManager()
        model.undoManager = undo
        model.setSplitsDock(false)
        #expect(model.hasChanges && model.applied.settings.splitsDock && model.settings.spacer == .line)
        let waiting = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory))
        #expect(waiting.applied.settings.splitsDock && !waiting.settings.splitsDock && waiting.hasChanges)
        model.discardChanges()
        #expect(model.settings.splitsDock && !model.hasChanges)
        model.setSplitsDock(false)
        undo.undo()
        #expect(model.settings.splitsDock && !model.hasChanges)
        model.setSplitsDock(false)
        await model.apply()
        #expect(!model.hasChanges && !model.applied.settings.splitsDock && model.applied.drawing.lines.map(\.category.id) == ["communication"])
    }

    @Test func marksOfItsOwnForOpenAppsWaitToBeApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        await model.apply()
        #expect(model.marks == .system && !model.applied.drawsMarks)
        // The Dock's own dots are turned off for them, which waits for "apply", and so do the marks.
        model.setMarks(.own)
        #expect(model.hasChanges && model.changeCount == 1 && model.timing.showsIndicators == false && !model.applied.drawsMarks)
        // What they look like is no change to the Dock, and can be taken back.
        var style = model.settings.indicator
        style.shape = .bar
        style.isOwn = false
        undo.removeAllActions()
        model.setIndicator(style)
        #expect(model.settings.indicator.shape == .bar && model.settings.indicator.isOwn && model.changeCount == 1)
        undo.undo()
        #expect(model.settings.indicator.shape == .dot && model.marks == .own)
        model.setIndicator(style)
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawsMarks && model.applied.settings.indicator.isOwn)
        #expect(try fixture.preferences.read().timing?.showsIndicators == false)
        // No marks at all leaves the Dock as it is, and waits all the same.
        model.setMarks(.none)
        #expect(model.hasChanges && model.changeCount == 1 && !model.changes.changesDock && model.applied.drawsMarks)
        // What they look like waits too, and giving up goes back to how they look in the Dock.
        style.size = 6
        model.setIndicator(style)
        #expect(model.applied.settings.indicator.size == 4 && model.applied.settings.indicator.shape == .bar)
        model.discardChanges()
        #expect(model.marks == .own && !model.hasChanges && model.settings.indicator.size == 4)
        // Back to the Dock's own dots.
        model.setMarks(.system)
        #expect(model.hasChanges && model.applied.drawsMarks)
        await model.apply()
        #expect(!model.hasChanges && !model.applied.drawsMarks && model.marks == .system)
        #expect(try fixture.preferences.read().timing?.showsIndicators == true)
        #expect(!DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory)).applied.settings.indicator.isOwn)
    }

    @Test func theFinderCanBeSetApart() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        // Nothing is after the Finder unless chosen, whatever goes between categories.
        #expect(model.separator(before: "browser") == .none && model.settings.spacer == .line)
        model.setSeparator(.regular, before: "browser")
        #expect(model.settings.separators == [DockLook.afterFinder: .regular] && model.hasChanges)
        await model.apply()
        #expect(try fixture.dock == [
            "spacer:spacer-tile", "app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail",
        ])
        // The gap at the start opens no category of its own, and the thin line between the two is within a block.
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory))
        #expect(!again.hasChanges && DockPieces.categories(again) == [["browser", "communication"]])
        // A thin line there is drawn in front of the first app.
        model.setSeparator(.line, before: "browser")
        await model.apply()
        #expect(model.applied.drawing.lines.map(\.category.id) == ["browser", "communication"])
        // The place stays after the Finder when another category comes first.
        model.setSpacer(.small)
        #expect(model.separator(before: "browser") == .line && model.separator(before: "communication") == .small)
        // Nothing is no choice at all.
        model.setSeparator(Separator.none, before: "browser")
        #expect(model.settings.separators.isEmpty)
    }

    @Test func eachCategoryCanHaveItsOwnSeparator() async throws {
        let fixture = try Fixture(apps + [("com.apple.TV", "TV")])
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        #expect(model.filledCategories.map(\.id) == ["browser", "communication", "entertainment"])
        model.setSeparator(Separator.none, before: "communication")
        try await Task.sleep(for: .milliseconds(20))
        model.setSeparator(.divider, before: "entertainment")
        model.setSpacer(.small)
        await model.apply()
        #expect(try fixture.dock == [
            "app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.mail",
            "spacer:local.docksorter.divider.thin.2", "app:com.apple.TV",
        ])
        let divider = fixture.directory.appending(path: "Dividers/thin/Divider 2.app")
        #expect(FileManager.default.fileExists(atPath: divider.path))
        #expect(!model.hasChanges)
        undo.undo()
        #expect(model.settings.separators == ["communication": .none])
        undo.redo()
        model.resetSeparators()
        #expect(model.separator(before: "communication") == .small)
        #expect(model.hasChanges)
    }

    @Test func groupsKeepTheirAppsThroughEveryChange() async throws {
        let fixture = try Fixture(apps + [("company.thebrowser.dia", "Dia")])
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.none)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        step { model.createGroup(with: "com.apple.Safari") }
        #expect(model.renaming != nil)
        model.newName = "  Apple "
        step { model.endRenaming() }
        let group = try #require(model.groups(in: "browser").first)
        #expect(group.name == "Apple")
        step { model.move(tileID: "com.google.Chrome", to: "browser", group: group.id) }
        #expect(model.looseTiles(in: "browser").map(\.label) == ["Dia"])
        // The group is where its first app was.
        #expect(model.tiles(in: "browser").map(\.label) == ["Safari", "Chrome", "Dia"])
        await model.apply()
        // The group takes one place, with an app of its own.
        let dock = try fixture.dock
        #expect(dock.count == 3 && dock[1] == "app:company.thebrowser.dia" && dock[2] == "app:com.apple.mail")
        #expect(dock[0].hasPrefix("group:local.docksorter.group."))
        #expect(!model.hasChanges)
        let bundle = try #require(DockItem(try fixture.preferences.read().apps[0]).address.flatMap(Bundle.init(url:)))
        #expect("group:\(bundle.bundleIdentifier ?? "")" == dock[0])
        #expect(FileManager.default.isExecutableFile(atPath: bundle.executablePath ?? ""))
        let contents = try PropertyListDecoder().decode(
            GroupContents.self, from: Data(contentsOf: #require(bundle.url(forResource: "group.plist", withExtension: nil)))
        )
        #expect(contents.name == "Apple" && contents.apps.map(\.bundleIdentifier) == ["com.apple.Safari", "com.google.Chrome"])
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(again.groups(in: "browser") == [group])
        #expect(again.tiles(in: group).map(\.label) == ["Safari", "Chrome"])
        #expect(!again.hasChanges)

        step { model.move(group, to: "ai") }
        #expect(model.tiles(in: "ai").map(\.label) == ["Safari", "Chrome"])
        #expect(model.settings.assignments["com.apple.Safari"] == "ai")
        let moved = try #require(model.groups(in: "ai").first)
        step { model.dissolve(moved) }
        #expect(model.looseTiles(in: "ai").count == 2 && model.settings.grouped.isEmpty)
        undo.undo()
        undo.undo()
        #expect(model.groups(in: "browser") == [group])
        step { model.remove(tileID: "com.apple.Safari") }
        step { model.move(tileID: "com.google.Chrome", to: "browser") }
        #expect(model.settings.groups.isEmpty, "A group without apps goes away")
        for _ in 0..<5 { undo.undo() }
        #expect(model.settings.groups.isEmpty && !undo.canUndo)
        for _ in 0..<5 { undo.redo() }
        #expect(model.settings.groups.isEmpty && !undo.canRedo)
    }

    @Test func startingBringsAGroupsProgramUpToDate() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.createGroup(with: "com.apple.Safari")
        model.endRenaming()
        await model.apply()
        let files = FileManager.default
        let found = files.enumerator(at: fixture.directory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.first { $0.lastPathComponent == "DockGroup" }
        let program = try #require(found)
        let current = try Data(contentsOf: program)
        try Data("old".utf8).write(to: program)
        HelperApps.refreshGroupPrograms(in: model.groupFolder)
        #expect(try Data(contentsOf: program) == current)
    }

    @Test func groupsCanBeAnywhereAmongTheApps() async throws {
        let fixture = try Fixture([("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome"), ("org.mozilla.firefox", "Firefox"),
                                   ("com.microsoft.edgemac", "Edge")])
        defer { fixture.tearDown() }
        let model = fixture.model
        model.move(tileID: "org.mozilla.firefox", to: "browser")
        model.move(tileID: "com.microsoft.edgemac", to: "browser")
        #expect(model.tiles(in: "browser").map(\.label) == ["Safari", "Chrome", "Firefox", "Edge"])
        // A new group stays where its app was.
        model.createGroup(with: "com.google.Chrome")
        model.endRenaming()
        let group = try #require(model.groups(in: "browser").first)
        #expect(model.items(in: "browser").map(\.id) == ["com.apple.Safari", group.id, "org.mozilla.firefox", "com.microsoft.edgemac"])
        #expect(model.runs(in: "browser").count == 3)
        model.beginDrag()
        // The group goes to the front, and an app in front of it again.
        model.preview(group.id, .place(in: "browser", before: "com.apple.Safari"))
        #expect(model.items(in: "browser").map(\.id).first == group.id)
        model.preview("com.microsoft.edgemac", .place(in: "browser", before: group.id))
        model.preview("org.mozilla.firefox", .place(in: "browser", group: group.id))
        model.endDrag()
        #expect(model.items(in: "browser").map(\.id) == ["com.microsoft.edgemac", group.id, "com.apple.Safari"])
        #expect(model.tiles(in: group).map(\.label) == ["Chrome", "Firefox"])
        await model.apply()
        let dock = try fixture.dock
        #expect(dock.count == 3 && dock[0] == "app:com.microsoft.edgemac" && dock[2] == "app:com.apple.Safari")
        #expect(dock[1].hasPrefix("group:"))
        // Read back from the Dock, the group is still in the middle. Its first app can leave without moving it.
        #expect(DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory)).items(in: "browser").map(\.id) == ["com.microsoft.edgemac", group.id, "com.apple.Safari"])
        model.move(tileID: "com.google.Chrome", to: "browser")
        #expect(model.items(in: "browser").map(\.id) == ["com.microsoft.edgemac", group.id, "com.apple.Safari", "com.google.Chrome"])
        model.beginDrag()
        model.preview(group.id, .place(in: "browser"))
        model.endDrag()
        #expect(model.items(in: "browser").map(\.id).last == group.id)
    }

    /// macOS asks for each size of a file's icon at twice the pixels as well, and complains of one that is missing.
    @Test func iconsHaveEverySizeAlsoAtTwiceThePixels() {
        for icon in [HelperApps.folderIcon([], color: .blue), HelperApps.dividerIcon(DividerStyle(), before: .other)] {
            let sizes = Set(icon.representations.map(\.pixelsWide))
            #expect([32, 128, 256, 512].allSatisfy { sizes.contains($0) && sizes.contains(2 * $0) }, "\(sizes.sorted())")
        }
    }

    @Test func groupBackgroundMakesANewIcon() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        model.createGroup(with: "com.apple.Safari")
        model.endRenaming()
        await model.apply()
        let before = try fixture.dock
        let group = try #require(model.groups(in: "browser").first)
        model.setBackground("black", of: group)
        #expect(model.hasChanges)
        await model.apply()
        #expect(try fixture.dock != before && !model.hasChanges)
        #expect(Storage(directory: fixture.directory).loadSettings().groups.first?.background == "black")
        // The middle of the plate's edge is dark now.
        func shade(_ background: String?) throws -> CGFloat {
            let icon = HelperApps.folderIcon([], color: .blue, background: background)
            let image = try #require(icon.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let bitmap = NSBitmapImageRep(cgImage: image)
            return try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)).brightnessComponent
        }
        #expect(try shade("black") < 0.2 && shade(nil) > 0.85 && shade("white") > 0.9)
        // Half of the colour shows what is behind the icon.
        func alpha(_ background: String?) throws -> CGFloat {
            let icon = HelperApps.folderIcon([], color: .blue, background: background)
            let image = try #require(icon.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let bitmap = NSBitmapImageRep(cgImage: image)
            return try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)).alphaComponent
        }
        #expect(try alpha("black") > 0.98 && abs(alpha("black@50") - 0.5) < 0.03 && abs(alpha("@25") - 0.25) < 0.03)
        #expect(GroupShade("blue@50") == GroupShade(name: "blue", opacity: 0.5) && GroupShade("@25").name == nil)
        #expect(GroupShade(name: "blue", opacity: 0.5).stored == "blue@50" && GroupShade(name: nil).stored == nil)
        #expect(GroupShade(name: "clear", opacity: 0.5).stored == "clear" && GroupShade("gray") == GroupShade(name: "gray"))
        undo.undo()
        #expect(model.groups(in: "browser").first?.background == nil)
    }

    @Test func deletingACategoryDissolvesItsGroups() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.createGroup(with: "com.apple.mail")
        model.setSeparator(.small, before: "communication")
        model.deleteCategory("communication")
        #expect(model.settings.groups.isEmpty && model.settings.grouped.isEmpty && model.settings.separators.isEmpty)
        #expect(model.looseTiles(in: "other").map(\.label) == ["Mail"])
    }

    @Test func aFolderHasTheAppsOfGroupsSideBySideAndTheGroupsComeBack() async throws {
        let fixture = try Fixture(apps + [("company.thebrowser.dia", "Dia")])
        defer { fixture.tearDown() }
        let model = fixture.model
        model.createGroup(with: "com.apple.Safari")
        model.newName = "A/B"
        model.endRenaming()
        let group = try #require(model.groups(in: "browser").first)
        model.setBackground("black", of: group)
        model.move(tileID: "company.thebrowser.dia", to: "browser", group: group.id)
        await model.apply()
        let before = (
            groups: model.groups(in: "browser"), labels: model.tiles(in: "browser").map(\.label),
            dock: try fixture.dock.map { $0.hasPrefix("group:") ? "group" : $0 }
        )
        model.toggleCollapsed("browser")
        await model.apply()
        #expect(model.status == .success("已套用到 Dock。"))
        #expect(!model.hasChanges)
        let folder = try #require(DockItem(try fixture.preferences.read().others[0]).address)
        func names(_ url: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                .map(\.lastPathComponent).sorted()
        }
        #expect(try names(folder) == ["Chrome.app", "Dia.app", "Safari.app"])
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(again.tiles(in: "browser").map(\.label) == before.labels)
        #expect(!again.hasChanges)
        #expect(again.groups(in: "browser") == before.groups)
        again.setCollapsed(false, "browser")
        await again.apply()
        #expect(!again.hasChanges && again.groups(in: "browser") == before.groups)
        #expect(again.tiles(in: "browser").map(\.label) == before.labels)
        #expect(again.tiles(in: try #require(before.groups.first)).map(\.label) == ["Safari", "Dia"])
        #expect(try fixture.dock.map { $0.hasPrefix("group:") ? "group" : $0 } == before.dock)
    }

    @Test func aLineCanSetRunningAppsApart() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing.lines.count == 1)
        model.setRunning(.overall)
        #expect(model.hasChanges)
        await model.apply()
        // The gap is after the last app, where the Dock puts running apps that have no place of their own.
        #expect(try fixture.dock == [
            "app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail",
            "spacer:small-spacer-tile",
        ])
        #expect(!model.hasChanges)
        #expect(model.applied.drawing.lines.map(\.url?.lastPathComponent) == ["Mail.app", nil])
        let again = DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [])
        #expect(again.settings.running == .overall && !again.hasChanges)
        #expect(again.tiles.map(\.id) == model.tiles.map(\.id))
        model.undoManager = UndoManager()
        model.setRunning(.none)
        #expect(model.hasChanges && model.applied.drawing.lines.count == 2)
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing.lines.count == 1)
    }

    @Test func whatGoesInFrontOfTheRunningAppsAndTheFoldersCanBeChosen() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        let plain = ["app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail"]
        // In one piece: a thin line, a gap without one, or nothing. The Dock's own line is all there is at the folders.
        #expect(model.runningChoices == [.overall, .line, .gap, .none] && model.settings.running == .none)
        model.setRunning(.gap)
        #expect(model.settings.runningSeparator == .small && model.hasChanges)
        await model.apply()
        #expect(try fixture.dock == plain + ["spacer:small-spacer-tile"])
        // The gap has no line in it.
        #expect(BlockLook(model.applied.drawing.look, isAllowed: true).drawn(model.applied.drawing.lines, showsRecents: false, arrangement: []).lines.count == 1)
        model.setFoldersSeparator(.line)
        #expect(model.settings.separators[DockLook.beforeFolders] == nil)
        // In blocks: a gap, where the Dock is cut, as wide as the gaps between the other blocks.
        model.setSplitsDock(true)
        model.setSpacer(.regular)
        #expect(model.runningChoices == [.overall, .gap, .line, .none])
        // What was chosen for the one in one piece says nothing about this one.
        #expect(model.settings.runningSeparator == .none)
        model.setRunning(.gap)
        #expect(model.settings.runningSeparator == .regular && model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 2)
        model.setSpacer(.large)
        #expect(model.settings.runningSeparator == .large)
        model.setRunning(.line)
        #expect(model.settings.runningSeparator == .line && model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 1)
        model.setRunning(.none)
        #expect(model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 0)
        model.setRunning(.gap)
        #expect(model.settings.runningSeparator == .large)
        // The Dock is cut at its own line in front of the folders, unless that line is chosen.
        #expect(model.foldersSeparatorKind == .gap)
        let undo = UndoManager()
        model.undoManager = undo
        model.setFoldersSeparator(.line)
        #expect(model.foldersSeparatorKind == .line && !model.settings.cutsAtFolders)
        undo.undo()
        #expect(model.foldersSeparatorKind == .gap)
        // Having the places between the categories follow the overall one again leaves these two as chosen.
        model.setFoldersSeparator(.line)
        #expect(!model.hasOwnSeparators)
        model.setSeparator(.divider, before: "communication")
        model.resetSeparators()
        #expect(model.settings.blockSeparators == [DockLook.beforeFolders: .line] && model.settings.blockRunning == .gap)
        // What was chosen in one piece is still there, also after nothing was chosen in blocks.
        model.setRunning(.none)
        model.setSplitsDock(false)
        #expect(model.settings.runningSeparator == .small)
    }

    @Test func aDockWithSuggestedAndRecentAppsHasItsOwnLineInFrontOfThem() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setRunning(.overall)
        await model.apply()
        let apart = ["app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail"]
        #expect(try fixture.dock == apart + ["spacer:small-spacer-tile"])
        // Turned on in System Settings: the Dock now has a line of its own where the gap was put, which does
        // for a Dock in one piece. The gap is one too many, and waits to be taken out.
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanTrue, fixture.preferences.domain as CFString)
        model.reload()
        #expect(model.applied.showsRecents && model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 0 && model.hasChanges && model.changes.changesDock)
        await model.apply()
        #expect(try fixture.dock == apart)
        #expect(!model.hasChanges && model.settings.running == .overall)
        // In blocks the line's own place is cut along with the gap, and is about half an item wide:
        // the gap is that much narrower, and gone where a small one is all there would be.
        model.setSplitsDock(true)
        model.setRunning(.overall)
        #expect(model.settings.runningSeparator.halves == 1 && model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 0)
        model.setSpacer(.regular)
        #expect(model.settings.runningSeparator.halves == 2 && model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 1)
        await model.apply()
        #expect(try fixture.dock.last == "spacer:small-spacer-tile" && fixture.dock.filter { $0.hasPrefix("spacer:") }.count == 2)
        // Turned off again, the gap is all there is.
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanFalse, fixture.preferences.domain as CFString)
        model.reload()
        #expect(!model.applied.showsRecents && model.arrangement.trailingGapHalves(showsRecents: model.applied.showsRecents) == 2 && model.hasChanges)
    }

    @Test func thinLinesAreSmallGapsInTheDock() async throws {
        let fixture = try Fixture(apps + [("com.apple.TV", "TV")])
        defer { fixture.tearDown() }
        let model = fixture.model
        #expect(model.settings.spacer == .line)
        await model.apply()
        #expect(try fixture.dock == [
            "app:com.apple.Safari", "app:com.google.Chrome", "spacer:small-spacer-tile", "app:com.apple.mail",
            "spacer:small-spacer-tile", "app:com.apple.TV",
        ])
        #expect(model.applied.drawing.lines.map(\.url?.lastPathComponent) == ["Mail.app", "TV.app"])
        model.setSeparator(.small, before: "communication")
        #expect(model.hasChanges && !model.changes.changesDock, "Only the drawing differs, which waits all the same")
        #expect(model.applied.drawing.lines.count == 2)
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing.lines.map(\.category.id) == ["entertainment"])
        model.createGroup(with: "com.apple.TV")
        #expect(model.applied.drawing.lines.first?.url?.lastPathComponent == "TV.app", "The Dock has no group yet")
        model.beginDrag()
        model.preview("com.apple.TV", .outside)
        #expect(model.applied.drawing.lines.count == 1, "The Dock stays the same during a drag")
        model.cancelDrag()
    }

    @Test func timingIsAppliedUndoneAndRestored() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        func saved() throws -> DockTiming? { try fixture.preferences.read().timing }
        let original = DockTiming(hides: true, delay: 0, showsIndicators: true, side: .bottom)
        try fixture.preferences.write(DockContents(apps: apps.map(Fixture.tile), others: [Fixture.downloads], timing: original))
        model.reload()
        #expect(model.timing == original, "A change made elsewhere shows up")
        await model.apply()
        #expect(try saved() == original)
        let quick = DockTiming(hides: true, delay: 0.1, duration: 0.25, showsIndicators: false, side: .bottom)
        model.setTiming(quick)
        #expect(model.hasChanges)
        undo.undo()
        #expect(model.timing == original && !model.hasChanges)
        undo.redo()
        await model.apply()
        #expect(try saved() == quick)
        #expect(!model.hasChanges)
        model.setTiming(DockTiming(hides: true, showsIndicators: false, side: .bottom))
        await model.apply()
        #expect(try saved() == DockTiming(hides: true, showsIndicators: false, side: .bottom), "The system's own values are back")
        await model.restore(try #require(model.backups.first))
        #expect(try saved() == quick && model.timing == quick)
        await model.restore(try #require(model.originalBackup))
        #expect(try saved() == original && model.timing == original)
        var atSide = original
        atSide.side = .right
        model.setTiming(atSide)
        #expect(model.hasChanges)
        await model.apply()
        #expect(try saved()?.side == .right, "The Dock is told to move")
        await model.restore(try #require(model.backups.first))
        #expect(try saved() == original && model.timing == original, "The backup has the Dock back where it was")
    }

    @Test func symbolsAreSearchableInEnglishAndChinese() {
        let catalog = SymbolCatalog.shared
        #expect(catalog.symbols(in: SymbolCatalog.all, matching: "").count > 5000)
        #expect(catalog.categories.count > 20)
        #expect(catalog.symbols(in: SymbolCatalog.common, matching: "music").contains("music.note"))
        #expect(catalog.symbols(in: SymbolCatalog.common, matching: "音樂").contains("music.note"))
        #expect(catalog.symbols(in: SymbolCatalog.common, matching: "circle heart").contains("heart.circle"))
        #expect(catalog.symbols(in: SymbolCatalog.common, matching: "zzzz").isEmpty)
        #expect(SymbolCatalog.commonSymbols.allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })
        // Every name can be drawn, so the grid has no blanks.
        let missing = catalog.symbols(in: SymbolCatalog.all, matching: "").filter {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil
        }
        #expect(missing.isEmpty)
        #expect(SymbolCatalog(folder: URL(filePath: "/nowhere")).symbols(in: SymbolCatalog.all, matching: "").count > 20)
    }

    @Test func returnsToTheDockFromBeforeFirstUse() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let original = try fixture.preferences.read()
        #expect(model.originalBackup == nil)
        await model.apply()
        model.setSpacer(.regular)
        await model.apply()
        await model.restore(try #require(model.originalBackup))
        #expect(try fixture.preferences.read().apps as NSArray == original.apps as NSArray)
        #expect(try fixture.preferences.read().others as NSArray == original.others as NSArray)
    }

    @Test func refusesToOverwriteAnOutsideChange() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        try fixture.preferences.write(DockContents(apps: (apps + [("com.spotify.client", "Spotify")]).map(Fixture.tile)))
        await fixture.model.apply()
        #expect(fixture.model.status == .failure(DockError.changedMeanwhile.localizedDescription))
        #expect(try fixture.dock.count == 4)
        #expect(fixture.model.tiles.count == 4)
    }

    @Test func deletingACategoryKeepsItsApps() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let custom = DockCategory(name: "學習", symbol: "book", color: .teal)
        model.saveCategory(custom)
        #expect(model.categories.last?.id == "other")
        model.move(tileID: "com.apple.mail", to: custom.id)
        model.deleteCategory(custom.id)
        #expect(model.placement["com.apple.mail"] == "communication")
        model.deleteCategory("communication")
        #expect(model.placement["com.apple.mail"] == "other")
    }
}

/// cfprefsd leaves an empty file behind when a domain is deleted, so remove that too.
func deleteDomain(_ domain: String) {
    let process = try? Process.run(URL(fileURLWithPath: "/usr/bin/defaults"), arguments: ["delete", domain])
    process?.waitUntilExit()
    try? FileManager.default.removeItem(at: .libraryDirectory.appending(path: "Preferences/\(domain).plist"))
}
