import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome"), ("com.apple.TV", "TV")]
private let gap = "spacer:small-spacer-tile"

/// An app that is taken out in the Dock itself leaves the gaps on both sides of it.
@MainActor @Suite struct LeftoverGapsTests {
    private func start(_ fixture: Fixture) -> DockModel {
        DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait
        )
    }

    /// As the Dock does it, which leaves everything else.
    private func takeOut(_ ids: String..., from fixture: Fixture) throws {
        let contents = try fixture.preferences.read()
        let kept = contents.apps.filter { !ids.contains(DockItem($0).identifier ?? "") }
        try fixture.preferences.write(DockContents(apps: kept, others: contents.others))
    }

    @Test(arguments: [
        ("com.apple.mail", ["app:com.apple.Safari", "app:com.google.Chrome", gap, "app:com.apple.TV", gap]),
        ("com.apple.TV", ["app:com.apple.Safari", "app:com.google.Chrome", gap, "app:com.apple.mail", gap]),
    ])
    func theGapOfAnEmptiedCategoryGoes(_ id: String, _ left: [String]) async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSeparatesRunning(true)
        await model.apply()
        let backups = model.backups.count
        try takeOut(id, from: fixture)
        model.reload()
        #expect(model.canCloseGaps && model.changeCount == 1)
        await model.closeGaps()
        #expect(try fixture.dock == left)
        #expect(!model.hasChanges && !model.canCloseGaps && model.backups.count == backups)
        #expect(try fixture.others == ["Downloads"])

        // Put back and taken out again, it is the same Dock once more.
        await model.loadInstalledApps()
        try fixture.preferences.write(DockContents(apps: apps.map(Fixture.tile), others: [Fixture.downloads]))
        model.reload()
        await model.apply()
        try takeOut(id, from: fixture)
        model.reload()
        await model.closeGaps()
        #expect(try fixture.dock == left)
    }

    @Test func theFirstCategoryLeavesNoGapAfterTheFinder() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        try takeOut("com.apple.Safari", "com.google.Chrome", from: fixture)
        model.reload()
        await model.closeGaps()
        #expect(try fixture.dock == ["app:com.apple.mail", gap, "app:com.apple.TV"])
    }

    @Test func dividersThatAreAppsGoTheSameWay() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.divider)
        await model.apply()
        try takeOut("com.apple.mail", from: fixture)
        model.reload()
        await model.closeGaps()
        let dock = try fixture.dock
        #expect(dock.count == 4 && dock[2].hasPrefix("spacer:") && dock[3] == "app:com.apple.TV" && !model.hasChanges)
    }

    @Test func whatWaitsIsNotAppliedWithIt() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        try takeOut("com.apple.mail", from: fixture)
        model.reload()
        model.setSpacer(.large)
        model.move(tileID: "com.google.Chrome", to: "browser", before: "com.apple.Safari")
        let chosen = model.arrangement
        await model.closeGaps()
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome", gap, "app:com.apple.TV"])
        #expect(model.arrangement == chosen && model.hasChanges && model.applied.settings.spacer == .line)
        #expect(start(fixture).arrangement == chosen, "It still waits after quitting")
    }

    @Test func aGapFromWhileTheAppWasNotOpenGoesToo() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        await fixture.model.apply()
        try takeOut("com.apple.mail", from: fixture)
        let again = start(fixture)
        #expect(again.canCloseGaps)
        await again.closeGaps()
        #expect(try fixture.dock == ["app:com.apple.Safari", "app:com.google.Chrome", gap, "app:com.apple.TV"])
    }

    @Test func aDockThatIsWantedAgainIsNotStartedAgain() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        let whole = try fixture.preferences.read()
        try takeOut("com.apple.mail", from: fixture)
        model.reload()
        let dock = try fixture.dock
        await model.closeGaps { false }
        #expect(try fixture.dock == dock && model.canCloseGaps, "It is tried again later")
        // Put back between the gaps meanwhile, which nobody has read yet.
        try fixture.preferences.write(DockContents(apps: whole.apps, others: whole.others))
        await model.closeGaps()
        #expect(try fixture.dock == DockLayout.signature(whole.apps))
        #expect(model.placement["com.apple.mail"] == "communication" && !model.hasChanges && !model.canCloseGaps)
        // Another app went as well since the last look: its user may not be done.
        try takeOut("com.apple.mail", from: fixture)
        model.reload()
        try takeOut("com.apple.Safari", from: fixture)
        await model.closeGaps()
        #expect(try fixture.dock.filter { $0 == gap }.count == 2 && model.canCloseGaps)
        await model.closeGaps()
        #expect(try fixture.dock == ["app:com.google.Chrome", gap, "app:com.apple.TV"])
    }

    @Test func otherGapsStay() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        #expect(!model.canCloseGaps, "Never arranged")
        await model.apply()
        // The category still has an app.
        try takeOut("com.apple.Safari", from: fixture)
        model.reload()
        #expect(!model.canCloseGaps && !model.hasChanges)
        // A gap that its user added.
        var contents = try fixture.preferences.read()
        contents.apps += DockItem.gaps(halves: 1).map(\.raw)
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others))
        model.reload()
        #expect(model.hasChanges && !model.canCloseGaps)
        let dock = try fixture.dock
        await model.closeGaps()
        #expect(try fixture.dock == dock)
    }
}

/// What is done in the Dock itself while something waits here.
@MainActor @Suite struct DockMovesTests {
    private func write(_ order: [String], to fixture: Fixture, adding added: [(String, String)] = []) throws {
        let contents = try fixture.preferences.read()
        var entries = Dictionary(zip(DockLayout.signature(contents.apps), contents.apps)) { first, _ in first }
        for app in added { entries["app:" + app.0] = Fixture.tile(app.0, app.1) }
        let list = try order.map { try #require(entries[$0]) }
        try fixture.preferences.write(DockContents(apps: list, others: contents.others))
    }

    private func ids(_ model: DockModel, _ category: String) -> [String] { model.tiles(in: category).map(\.id) }

    @Test func aCategoryWhoseLastAppIsMovedToAnotherLeavesNoGap() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        let (safari, chrome, mail, tv) = ("app:com.apple.Safari", "app:com.google.Chrome", "app:com.apple.mail", "app:com.apple.TV")
        #expect(try fixture.dock == [safari, chrome, gap, mail, gap, tv])
        // The only app of the one in the middle, into the first.
        try write([safari, mail, chrome, gap, gap, tv], to: fixture)
        model.reload()
        #expect(model.placement["com.apple.mail"] == "browser" && model.canCloseGaps)
        // And another one before the gap is gone: into the category that is empty now.
        try write([safari, mail, gap, chrome, gap, tv], to: fixture)
        model.reload()
        #expect(model.placement["com.google.Chrome"] == "communication" && !model.canCloseGaps && !model.hasChanges)
        try write([safari, mail, gap, gap, tv, chrome], to: fixture)
        model.reload()
        await model.closeGaps()
        #expect(try fixture.dock == [safari, mail, gap, tv, chrome])
        #expect(ids(model, "entertainment") == ["com.apple.TV", "com.google.Chrome"] && !model.hasChanges)
    }

    @Test func aGroupThatWasAllOfItsCategoryLeavesNoGap() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.group(tileIDs: ["com.apple.mail"])
        model.endRenaming()
        await model.apply()
        var dock = try fixture.dock
        let group = dock.remove(at: try #require(dock.firstIndex { $0.hasPrefix("group:") }))
        try write(dock + [group], to: fixture)
        model.reload()
        #expect(model.groups(in: "entertainment").count == 1 && model.canCloseGaps)
        await model.closeGaps()
        let now = try fixture.dock
        #expect(now.filter { $0 == gap }.count == 1 && now.last?.hasPrefix("group:") == true && !model.hasChanges)
    }

    @Test func wideGapsAreToldApartAsWell() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSpacer(.large)
        await model.apply()
        let dock = try fixture.dock
        try write(dock.filter { $0 != "app:com.apple.mail" } + ["app:com.apple.mail"], to: fixture)
        model.reload()
        await model.closeGaps()
        #expect(try fixture.dock == Array(dock[..<4]) + ["app:com.apple.TV", "app:com.apple.mail"])
    }

    @Test func suggestedAppsTurnedOnAreNoEmptiedCategory() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.setSeparatesRunning(true)
        await model.apply()
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanTrue, fixture.preferences.domain as CFString)
        try write(fixture.dock.filter { $0 != "app:com.apple.Safari" }, to: fixture)
        model.reload()
        #expect(model.hasChanges && !model.canCloseGaps, "That gap waits for apply, as before")
    }

    @Test func theChosenOrderOutlastsAChangeInTheDock() async throws {
        let more = apps + [("org.mozilla.firefox", "Firefox"), ("com.microsoft.edgemac", "Edge")]
        let fixture = try Fixture(more, installed: [("com.apple.Music", "Music")])
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.loadInstalledApps()
        let (safari, chrome, firefox, edge) = ("com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac")
        model.move(tileID: firefox, to: "browser")
        model.move(tileID: edge, to: "browser")
        await model.apply()
        #expect(ids(model, "browser") == [safari, chrome, firefox, edge])
        // Waits: another order, an app more, and one less.
        model.move(tileID: edge, to: "browser", before: safari)
        model.add(tileID: "com.apple.Music")
        model.remove(tileID: "com.apple.TV")
        let music = try #require(model.placement["com.apple.Music"])

        // Taken out in the Dock.
        try write(fixture.dock.filter { $0 != "app:" + chrome }, to: fixture)
        model.reload()
        #expect(ids(model, "browser") == [edge, safari, firefox])
        #expect(model.placement["com.apple.Music"] == music && model.placement["com.apple.TV"] == nil && model.status == nil)

        // Moved there, and one dropped into it.
        let rest = try fixture.dock.filter { ![safari, firefox, edge].map { "app:" + $0 }.contains($0) }
        try write(["app:" + firefox, "app:org.chromium.Chromium", "app:" + safari, "app:" + edge] + rest, to: fixture,
                  adding: [("org.chromium.Chromium", "Chromium")])
        model.reload()
        let browsers = ids(model, "browser")
        #expect(browsers.first == edge && Set(browsers) == [edge, safari, firefox, "org.chromium.Chromium"])
        #expect(try #require(browsers.firstIndex(of: firefox)) < #require(browsers.firstIndex(of: safari)))
        #expect(browsers.firstIndex(of: "org.chromium.Chromium") == browsers.firstIndex(of: firefox).map { $0 + 1 })
        #expect(model.placement["com.apple.Music"] == music && model.placement["com.apple.TV"] == nil)

        await model.apply()
        #expect(!model.hasChanges && ids(model, "browser") == browsers)
    }

    @Test func anApplyThatComesTooLateKeepsWhatWaits() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.apply()
        model.move(tileID: "com.google.Chrome", to: "browser", before: "com.apple.Safari")
        try write(fixture.dock.filter { $0 != "app:com.apple.TV" }, to: fixture)
        await model.apply()
        #expect(model.status == .failure(DockError.changedMeanwhile.localizedDescription))
        #expect(model.tiles(in: "browser").map(\.id) == ["com.google.Chrome", "com.apple.Safari"] && model.placement["com.apple.TV"] == nil)
        #expect(await model.apply())
        #expect(try fixture.dock == ["app:com.google.Chrome", "app:com.apple.Safari", gap, "app:com.apple.mail"])
    }
}
