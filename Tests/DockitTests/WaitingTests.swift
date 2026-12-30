import AppKit
import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome"), ("com.apple.TV", "TV")]

/// What is chosen waits for "apply", and nothing of it shows on the Dock or gets lost until then.
@MainActor @Suite struct WaitingTests {
    /// The app as it starts the next time.
    private func start(_ fixture: Fixture) -> DockModel {
        DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
    }

    private func order(_ model: DockModel) -> [String] { model.tiles.map(\.id) }

    @Test func whatIsDrawnOnTheDockStaysUntilApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setMarks(.own)
        var style = model.settings.indicator
        style.tint = .category
        model.setIndicator(style)
        await model.apply()
        let drawn = model.applied.drawing
        #expect(drawn.lines.map(\.url?.lastPathComponent) == ["Mail.app", "TV.app"])
        #expect(drawn.colors.count == 4)

        // Each of these used to move a line, take one away or give a mark another colour at once.
        model.createGroup(with: "com.apple.TV")
        #expect(model.applied.drawing == drawn)
        model.toggleCollapsed("entertainment")
        #expect(model.applied.drawing == drawn)
        model.move(tileID: "com.apple.mail", to: "browser")
        #expect(model.applied.drawing == drawn)
        model.remove(tileID: "com.apple.TV")
        #expect(model.applied.drawing == drawn)
        #expect(start(fixture).applied.drawing == drawn, "Nor does it after quitting")

        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing != drawn && model.applied.drawing.lines.isEmpty)
    }

    @Test func anotherColourForACategoryWaitsWhereItIsDrawn() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        var category = try #require(model.categories.first { $0.id == "communication" })
        category.color = category.color == .red ? .blue : .red
        model.saveCategory(category)
        let lineIsColoured = model.settings.dividerStyle.tint == .category
        #expect(model.hasChanges == lineIsColoured)
        await model.apply()

        model.setMarks(.own)
        var style = model.settings.indicator
        style.tint = .category
        model.setIndicator(style)
        await model.apply()
        category.color = .green
        model.saveCategory(category)
        #expect(model.changeCount == 1 && !model.changes.changesDock)
        let path = try #require(model.tile("com.apple.mail")?.url?.standardizedFileURL.path)
        #expect(model.applied.drawing.colors[path] != .green)
        await model.apply()
        #expect(!model.hasChanges && model.applied.drawing.colors[path] == .green)
    }

    @Test func theTwoPlacesAfterTheLastAppWaitToo() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSplitsDock(true)
        await model.apply()
        let dock = try fixture.dock
        // In front of the folders is the Dock's own line, so all there is to this is drawn.
        model.setFoldersSeparator(.line)
        #expect(!model.changes.changesDock && model.changeCount == 1)
        #expect(model.applied.drawing.look.cutsAtFolders)
        model.discardChanges()
        #expect(model.foldersSeparatorKind == .gap && !model.hasChanges)
        model.setFoldersSeparator(.line)
        #expect(start(fixture).applied.drawing.look.cutsAtFolders, "It outlasts quitting as something that waits")
        await model.apply()
        #expect(!model.applied.drawing.look.cutsAtFolders && !model.hasChanges)
        #expect(try fixture.dock == dock)
        // In front of the running apps there is a gap to put into the Dock.
        model.setRunningSeparator(.gap)
        #expect(model.changes.changesDock && model.changeCount == 1)
        #expect(model.applied.drawing.look.runningSeparator == .none && model.applied.drawing.lines.allSatisfy { $0.url != nil })
        await model.apply()
        #expect(model.applied.drawing.look.runningSeparator.kind == .gap && !model.hasChanges)
        #expect(try fixture.dock == dock + ["spacer:small-spacer-tile"])
        // A gap or a line there is as wide here: which of them it is waits all the same.
        model.setRunningSeparator(.line)
        #expect(!model.changes.changesDock && model.changeCount == 1)
        #expect(model.applied.drawing.look.runningSeparator.kind == .gap)
        await model.apply()
        #expect(model.applied.drawing.look.runningSeparator == .line && !model.hasChanges)
    }

    @Test func goingBackToABackupAppliesNothingThatWaits() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        model.setSpacer(.small)
        await model.apply()
        model.setDockTint(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.4))
        await model.restore(try #require(model.backups.first))
        #expect(model.applied.drawing.look.tint == nil, "It was never applied")
        #expect(model.dockTint != nil && model.hasChanges)
    }

    @Test func aBackupThatCannotBePutBackLeavesWhatWaits() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        let chosen = DockTiming(hides: true, delay: 0.3)
        model.setTiming(chosen)
        let backup = try #require(model.backups.first)
        // Changed elsewhere just now, so the write is refused.
        try fixture.preferences.write(DockContents(apps: apps.reversed().map(Fixture.tile), others: [Fixture.downloads]))
        await model.restore(backup)
        guard case .failure = model.status else { return #expect(Bool(false), "The Dock had changed") }
        #expect(model.timing.hides == true && model.timing.delay == 0.3)
    }

    @Test func howTheDockHidesOutlastsQuitting() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let first = DockTiming(hides: false, delay: 0, showsIndicators: true, side: .bottom)
        try fixture.preferences.write(DockContents(apps: apps.map(Fixture.tile), others: [Fixture.downloads], timing: first))
        let model = start(fixture)
        await model.apply()
        var chosen = model.timing
        chosen.delay = 0.4
        model.setTiming(chosen)
        model.setMarks(.own)

        // Moved to the left in System Settings while the app was closed. That is no choice made here.
        var moved = first
        moved.side = .left
        let now = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: now.apps, others: now.others, timing: moved))
        let again = start(fixture)
        #expect(again.timing.delay == 0.4 && again.timing.side == .left && again.timing.showsIndicators == false)
        #expect(again.marks == .own && again.hasChanges)
        await again.apply()
        #expect(!again.hasChanges && again.applied.drawsMarks)
        let written = try #require(try fixture.preferences.read().timing)
        #expect(written.showsIndicators == false && written.delay == 0.4 && written.side == .left)
    }

    @Test func marksThatWereChosenBeforeTheTimingWasKeptCanBeApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        model.setMarks(.own)
        // As an earlier version left it: the settings say "own", and nothing says that the dots go.
        try FileManager.default.removeItem(at: fixture.directory.appending(path: "pending.plist"))
        let again = start(fixture)
        #expect(again.marks == .own && again.hasChanges && !again.applied.drawsMarks)
        await again.apply()
        #expect(again.applied.drawsMarks && !again.hasChanges)
    }

    @Test func anOrderThatWaitsOutlastsADockMadePlain() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        let arranged = try fixture.dock
        model.move(tileID: "com.google.Chrome", to: "browser", before: "com.apple.Safari")
        let chosen = order(model)
        await model.makeDockPlain()
        #expect(try !fixture.dock.contains { $0.hasPrefix("spacer:") })
        #expect(order(model) == chosen)

        let again = start(fixture)
        #expect(order(again) == chosen && again.hasChanges)
        await again.arrangeDockAgain()
        #expect(try fixture.dock == arranged, "Only what was applied is arranged again")
        #expect(order(again) == chosen && again.changeCount == 1)
        #expect(order(start(fixture)) == chosen)
    }

    @Test func aDockThatChangedWhileItWasPlainGetsOnlyWhatWasApplied() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        await model.apply()
        let backups = model.backups.count
        model.setSpacer(.regular)
        await model.makeDockPlain()
        // An app that an installer put there.
        let plain = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: plain.apps + [Fixture.tile("com.apple.Music", "Music")], others: plain.others))

        let again = start(fixture)
        await again.arrangeDockAgain()
        let dock = try fixture.dock
        #expect(dock.contains("app:com.apple.Music") && dock.contains("spacer:small-spacer-tile"))
        #expect(!dock.contains("spacer:spacer-tile"), "That was never applied")
        #expect(again.settings.spacer == .regular && again.hasChanges && again.backups.count == backups)
        #expect(again.applied.settings.spacer == .small)
    }

    @Test func whatWaitsIsNotTakenForAppliedNextToAPlainDock() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.none)
        model.group(tileIDs: ["com.apple.TV"])
        model.endRenaming()
        await model.apply()
        // Without the group, what waits is what the plain Dock has.
        model.dissolve(try #require(model.settings.groups.first))
        await model.makeDockPlain()
        let plain = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: plain.apps + [Fixture.tile("com.apple.Music", "Music")], others: plain.others))
        let again = start(fixture)
        #expect(again.applied.settings.groups.count == 1)
        await again.arrangeDockAgain()
        #expect(try fixture.dock.contains { $0.hasPrefix("group:") })
        #expect(again.settings.groups.isEmpty && again.hasChanges && again.applied.settings.groups.count == 1)
        again.discardChanges()
        #expect(!again.hasChanges && !start(fixture).hasChanges)
    }

    @Test func aFolderPinnedWhileTheDockWasPlainStays() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.toggleCollapsed("communication")
        await model.apply()
        #expect(try fixture.others.count == 2)
        await model.makeDockPlain()
        let documents: [String: Any] = ["tile-type": "directory-tile", "tile-data": [
            "file-label": "Documents", "file-data": ["_CFURLString": "file:///Users/me/Documents/", "_CFURLStringType": 15],
        ] as [String: Any]]
        let plain = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: plain.apps, others: plain.others + [documents]))
        let again = start(fixture)
        await again.arrangeDockAgain()
        let others = try fixture.others
        #expect(others.count == 3 && others.contains("Documents") && others.contains("Downloads"))
        #expect(!again.hasChanges)
    }

    @Test func aGroupDraggedPastAGapInTheDockStaysOne() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.small)
        model.group(tileIDs: ["com.apple.Safari"])
        model.endRenaming()
        await model.apply()
        // Something that waits and has nothing to do with it.
        model.setDockTint(.red)
        var contents = try fixture.preferences.read()
        let index = try #require(DockLayout.signature(contents.apps).firstIndex { $0.hasPrefix("group:") })
        let group = contents.apps.remove(at: index)
        let mail = try #require(DockLayout.signature(contents.apps).firstIndex(of: "app:com.apple.mail"))
        contents.apps.insert(group, at: mail + 1)
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others))
        model.reload()
        #expect(model.groups(in: "communication").count == 1 && model.placement["com.apple.Safari"] == "communication")
        // The colour behind the Dock, and the group in the colour of its new category.
        #expect(model.dockTint != nil && model.changeCount == 2)
        await model.apply()
        #expect(!model.hasChanges && model.groups(in: "communication").count == 1)
    }

    @Test func whatADragBeganWithIsWhatItGoesBackTo() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        model.group(tileIDs: ["com.apple.Safari"])
        model.endRenaming()
        let before = model.arrangement
        undo.removeAllActions()
        model.beginDrag()
        model.preview("com.apple.Safari", .place(in: "communication"))
        #expect(model.groups(in: "browser").count == 1, "The emptied group stays while it may be wanted again")
        model.cancelDrag()
        #expect(model.arrangement == before && !undo.canUndo)
        model.beginDrag()
        model.preview("com.apple.Safari", .place(in: "communication"))
        model.endDrag()
        model.releaseBoard()
        #expect(model.settings.groups.isEmpty && model.settings.assignments["com.apple.Safari"] == "communication")
        undo.undo()
        #expect(model.arrangement == before)
    }

    @Test func aColourBeingPickedIsOneStepToUndo() async throws {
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
        step { model.move(tileID: "com.apple.mail", to: "browser") }
        for green in [0.1, 0.2, 0.3] {
            step { model.setDockTint(NSColor(srgbRed: 1, green: green, blue: 0, alpha: 0.4)) }
        }
        #expect(model.dockTint != nil)
        while undo.canUndo, model.dockTint != nil { undo.undo() }
        #expect(model.dockTint == nil && model.placement["com.apple.mail"] == "browser", "The step before it stays")
    }

    @Test func aDockThatWasNeverArrangedSaysNothingAboutCategories() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        // A gap that its user put there, which makes as many parts as there are categories.
        let gap: [String: Any] = ["tile-type": "small-spacer-tile", "tile-data": [String: Any]()]
        func write(_ apps: [[String: Any]]) throws {
            try fixture.preferences.write(DockContents(apps: apps, others: [Fixture.downloads]))
        }
        let (mail, safari, chrome) = (Fixture.tile("com.apple.mail", "Mail"), Fixture.tile("com.apple.Safari", "Safari"),
                                      Fixture.tile("com.google.Chrome", "Chrome"))
        try write([mail, safari, gap, chrome])
        let model = start(fixture)
        try write([mail, safari, gap, chrome, Fixture.tile("com.apple.TV", "TV")])
        model.reload()
        #expect(model.settings.assignments.isEmpty && model.placement["com.apple.mail"] == "communication")
        #expect(model.placement["com.google.Chrome"] == "browser" && model.placement["com.apple.TV"] == "entertainment")
    }

    @Test func whatAnEarlierVersionDrewIsStillDrawn() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        // Chosen in 0.3.3, which drew the colour at once and kept no record of what is drawn.
        model.setSpacer(.regular)
        model.setDockTint(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.4))
        try FileManager.default.removeItem(at: fixture.directory.appending(path: "applied-look.json"))
        let again = start(fixture)
        #expect(again.applied.drawing.look.tint == model.dockTint)
        #expect(again.applied.settings.spacer == .line && again.applied.drawing.lines.count == 2 && again.changeCount > 0)
        again.discardChanges()
        #expect(again.settings.spacer == .line && again.dockTint != nil)
    }

    @Test func applyingWorksWhileTheDockIsStillPlain() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.small)
        await fixture.model.apply()
        fixture.model.setSpacer(.regular)
        await fixture.model.makeDockPlain()
        let again = start(fixture)
        #expect(await again.apply())
        let applied = try fixture.dock
        #expect(applied.contains("spacer:spacer-tile") && !again.hasChanges)
        await again.arrangeDockAgain()
        #expect(try fixture.dock == applied, "What was applied since is not taken back")
    }

    @Test func anAppPutBackIsTheOneThatWasThere() async throws {
        // Installed somewhere else than where the Dock has it.
        let fixture = try Fixture(apps, installed: [("com.apple.TV", "TV")])
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        model.remove(tileID: "com.apple.TV")
        model.reload()
        await model.loadInstalledApps()
        model.add(tileID: "com.apple.TV")
        #expect(!model.hasChanges && model.applied.drawing.lines.last?.url?.path == "/Missing/TV.app")
    }
}
