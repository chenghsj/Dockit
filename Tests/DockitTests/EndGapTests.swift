import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.apple.TV", "TV")]
private let gap = "spacer:small-spacer-tile"
private let (safari, mail, tv) = ("app:com.apple.Safari", "app:com.apple.mail", "app:com.apple.TV")
private let bare = [safari, gap, mail, gap, tv]

/// The gap after the last app sets apart those that are open without a place of their own. With none of them open it
/// goes, at a Dock that hides.
@MainActor @Suite struct EndGapTests {
    /// A Dock that hides and says where it is, arranged with that gap.
    private func arranged(_ apps: [(String, String)] = apps, _ choose: (DockModel) -> Void = { _ in }) async throws -> Fixture {
        let fixture = try Fixture(apps)
        try setHides(true, fixture)
        let model = fixture.model
        model.applied.mayTidyEnd = true
        model.reload()
        model.setRunning(.overall)
        choose(model)
        await model.apply()
        #expect(!model.hasChanges)
        return fixture
    }

    private func setHides(_ hides: Bool, _ fixture: Fixture) throws {
        let contents = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others, timing: DockTiming(hides: hides)))
    }

    private func setApps(_ apps: [[String: Any]], _ fixture: Fixture) throws {
        try fixture.preferences.write(DockContents(apps: apps, others: fixture.preferences.read().others))
        fixture.model.reload()
    }

    private func start(_ fixture: Fixture, mayTidyEnd: Bool = true) -> DockModel {
        DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), mayTidyEnd: mayTidyEnd, appFolders: [],
            wait: Fixture.noWait
        )
    }

    @Test func itComesAndGoesWithTheAppsItSetsApart() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        let backups = model.backups.count
        #expect(try fixture.dock == bare + [gap])
        #expect(!model.canTidyGaps() && !model.canTidyGaps(hasExtras: true) && model.canTidyGaps(hasExtras: false))
        for _ in 0..<2 {
            await model.tidyGaps(hasExtras: false)
            #expect(try fixture.dock == bare)
            #expect(model.changeCount == 0 && !model.canTidyGaps(hasExtras: false) && model.canTidyGaps(hasExtras: true))
            model.reload()
            #expect(model.changeCount == 0)
            await model.tidyGaps(hasExtras: true)
            #expect(try fixture.dock == bare + [gap])
            #expect(model.changeCount == 0 && !model.canTidyGaps(hasExtras: true))
        }
        #expect(model.backups.count == backups)
        #expect(try fixture.others == ["Downloads"])
        // Called just then, or an app came or went.
        await model.tidyGaps(hasExtras: false) { false }
        #expect(try fixture.dock == bare + [gap] && model.canTidyGaps(hasExtras: false))
    }

    @Test func aWideGapAndOneWithALineDoTheSame() async throws {
        for (choice, spacer, gaps) in [(RunningChoice.gap, Separator.large, 2), (.line, .small, 1), (.overall, Separator(.line, halves: 3), 2)] {
            let fixture = try await arranged { model in
                model.setSplitsDock(true)
                // As wide as between the categories, but for a line that was chosen by itself: that is in a small gap.
                model.setRunning(choice)
                model.setSpacer(spacer)
            }
            defer { fixture.tearDown() }
            let whole = try fixture.dock
            let end = whole.reversed().prefix { $0.hasPrefix("spacer:") }.count
            #expect(end == gaps)
            await fixture.model.tidyGaps(hasExtras: false)
            #expect(try fixture.dock == Array(whole.dropLast(end)) && !fixture.model.hasChanges)
            await fixture.model.tidyGaps(hasExtras: true)
            #expect(try fixture.dock == whole && !fixture.model.hasChanges)
        }
    }

    @Test func itStaysWhereTheDockCannotStartAgainUnseen() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        model.applied.mayTidyEnd = false
        #expect(!model.canTidyGaps(hasExtras: false), "Nothing tells when the Dock is away")
        model.applied.mayTidyEnd = true
        try setHides(false, fixture)
        model.reload()
        #expect(!model.canTidyGaps(hasExtras: false))
        try setHides(true, fixture)
        CFPreferencesSetAppValue(DockPreferences.recents as CFString, kCFBooleanTrue, fixture.preferences.domain as CFString)
        model.reload()
        #expect(!model.canTidyGaps(hasExtras: false), "The Dock has its own line there")
    }

    /// Where nothing would put it back by itself any more, it waits for "apply".
    @Test func aDockThatNoLongerHidesGetsItBack() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.tidyGaps(hasExtras: false)
        model.applied.mayTidyEnd = false
        #expect(model.changeCount == 1)
        model.applied.mayTidyEnd = true
        #expect(!model.hasChanges)
        // Chosen here.
        model.timing.hides = false
        #expect(model.hasChanges)
        await model.apply()
        #expect(try fixture.dock == bare + [gap] && !model.hasChanges)
    }

    @Test func applyingLeavesItAway() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.tidyGaps(hasExtras: false)
        model.move(tileID: "com.apple.TV", to: "browser")
        #expect(model.changeCount == 2)
        // What waits is not applied with the gap, and still waits after that.
        let chosen = model.arrangement
        await model.tidyGaps(hasExtras: true)
        #expect(try fixture.dock == bare + [gap] && model.arrangement == chosen && model.changeCount == 2)
        #expect(start(fixture).arrangement == chosen)
        await model.tidyGaps(hasExtras: false)
        await model.apply()
        #expect(try fixture.dock == [safari, tv, gap, mail] && !model.hasChanges)
        // No gap there any more, and one again.
        model.setRunning(.none)
        await model.apply()
        #expect(!model.hasChanges && !model.canTidyGaps(hasExtras: true))
        model.setRunning(.overall)
        #expect(model.hasChanges)
        await model.apply()
        #expect(try fixture.dock == [safari, tv, gap, mail, gap] && !model.hasChanges)
    }

    /// Put in all the same, it would be a hole in front of the folders until the Dock has been away for a while.
    @Test func applyingPutsItInOnlyForAnAppThatItSetsApart() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        let kept: [String?] = ["com.apple.finder", "com.apple.mail"]
        // Chosen again after it was not, as when someone tries what there is.
        for (open, end) in [(kept, []), (kept + ["com.apple.calculator"], [gap]), (kept + [nil], [gap]), ([], [])] {
            model.openApps = { nil }
            model.setRunning(.none)
            await model.apply()
            #expect(try fixture.dock == bare && !model.hasChanges)
            model.openApps = { open }
            model.setRunning(.overall)
            #expect(model.changeCount == 1)
            let backups = model.backups.count
            #expect(await model.apply())
            #expect(try fixture.dock == bare + end && !model.hasChanges, "\(open)")
            // Without it the Dock is as it was, and is not written at all.
            #expect(model.backups.count == backups + end.count && start(fixture).changeCount == 0)
            #expect(model.canTidyGaps(hasExtras: end.isEmpty) && !model.canTidyGaps(hasExtras: !end.isEmpty))
        }
        // Another change brings it or takes it along.
        model.openApps = { kept + ["com.apple.calculator"] }
        model.move(tileID: "com.apple.TV", to: "browser")
        await model.apply()
        #expect(try fixture.dock == [safari, tv, gap, mail, gap] && !model.hasChanges)
        model.openApps = { kept }
        model.move(tileID: "com.apple.TV", to: "entertainment")
        await model.apply()
        #expect(try fixture.dock == bare && !model.hasChanges)
        // Going back to a Dock that had it does not bring it back.
        await model.revertApply()
        #expect(try fixture.dock == [safari, tv, gap, mail] && !model.hasChanges)
        #expect(model.canTidyGaps(hasExtras: true) && !model.canTidyGaps(hasExtras: false))
        // An app that is open and gets or loses its place with this very change.
        model.openApps = { ["com.apple.TV"] }
        model.remove(tileIDs: ["com.apple.TV"])
        await model.apply()
        #expect(try fixture.dock == [safari, gap, mail, gap] && !model.hasChanges)
        // A Dock that stays on the screen always has it.
        model.openApps = { [] }
        model.timing.hides = false
        await model.apply()
        #expect(try fixture.dock == [safari, gap, mail, gap] && !model.hasChanges)
    }

    @Test func oneThatItsUserTookOutIsAChange() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        try setApps(fixture.preferences.read().apps.dropLast(), fixture)
        #expect(model.changeCount == 1 && !model.canTidyGaps(hasExtras: true) && !model.canTidyGaps(hasExtras: false))
    }

    @Test func theGapOfAnEmptiedCategoryGoesAtTheSameTime() async throws {
        for (lacks, hasExtras) in [(true, true), (true, false), (false, true), (false, false)] {
            let fixture = try await arranged { model in
                model.setSpacer(.regular)
                model.setRunning(.line)
            }
            defer { fixture.tearDown() }
            let model = fixture.model
            if lacks { await model.tidyGaps(hasExtras: false) }
            try setApps(fixture.preferences.read().apps.filter { DockItem($0).identifier != "com.apple.TV" }, fixture)
            #expect(model.canTidyGaps())
            await model.tidyGaps(hasExtras: hasExtras)
            #expect(try fixture.dock == [safari, "spacer:spacer-tile", mail] + (hasExtras ? [gap] : []), "\(lacks) \(hasExtras)")
            #expect(!model.hasChanges && !model.canTidyGaps(hasExtras: hasExtras))
        }
    }

    /// An app that is open at the end and is kept in the Dock from there.
    @Test func anAppThatIsKeptInTheDockGoesWhereItBelongs() async throws {
        for lacks in [true, false] {
            let fixture = try await arranged()
            defer { fixture.tearDown() }
            let model = fixture.model
            if lacks { await model.tidyGaps(hasExtras: false) }
            try setApps(fixture.preferences.read().apps + [Fixture.tile("com.google.Chrome", "Chrome")], fixture)
            #expect(model.placement["com.google.Chrome"] == "browser" && model.hasChanges)
            await model.apply()
            #expect(try fixture.dock == [safari, "app:com.google.Chrome"] + bare.dropFirst() + (lacks ? [] : [gap]))
            #expect(!model.hasChanges)
            // One that has a place already is moved there, as ever.
            var entries = try fixture.preferences.read().apps
            guard lacks else { continue }
            entries.append(entries.remove(at: 1))
            try setApps(entries, fixture)
            #expect(model.placement["com.google.Chrome"] == "entertainment" && !model.hasChanges)
        }
    }

    @Test func itIsStillAwayAfterQuitting() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        await fixture.model.tidyGaps(hasExtras: false)
        var again = start(fixture)
        #expect(!again.hasChanges && again.canTidyGaps(hasExtras: true))
        await again.makeDockPlain(always: true)
        #expect(try fixture.dock == [safari, mail, tv])
        again = start(fixture)
        #expect(!again.canTidyGaps(hasExtras: true), "Not while it is plain")
        await again.arrangeDockAgain()
        #expect(try fixture.dock == bare && !again.hasChanges)
        await again.tidyGaps(hasExtras: true)
        #expect(try fixture.dock == bare + [gap] && !again.hasChanges)
    }

    @Test func aBackupWithoutItIsNoChangeEither() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.tidyGaps(hasExtras: false)
        model.move(tileID: "com.apple.TV", to: "browser")
        await model.apply()
        await model.tidyGaps(hasExtras: true)
        await model.revertApply()
        #expect(try fixture.dock == bare && !model.hasChanges)
        await model.tidyGaps(hasExtras: true)
        #expect(try fixture.dock == bare + [gap] && !model.hasChanges)
    }

    /// What is put back says by itself whether the Dock will hide, and not the Dock that it replaces.
    @Test func goingBackToADockThatHidesOrNotGoesByThatOne() async throws {
        let fixture = try await arranged()
        defer { fixture.tearDown() }
        let model = fixture.model
        model.openApps = { [] }
        model.timing.hides = false
        #expect(await model.apply())
        #expect(try fixture.dock == bare + [gap])
        model.timing.hides = true
        #expect(await model.apply())
        #expect(try fixture.dock == bare)
        await model.revertApply()
        #expect(try !model.applied.timing.hides && fixture.dock == bare + [gap] && !model.hasChanges)
        // The other way around: it was there for an app that is not open any more.
        model.openApps = { ["com.apple.calculator"] }
        model.timing.hides = true
        await model.apply()
        model.timing.hides = false
        await model.apply()
        #expect(try fixture.dock == bare + [gap])
        model.openApps = { [] }
        await model.revertApply()
        #expect(try model.applied.timing.hides && fixture.dock == bare && !model.hasChanges)
    }

    @Test func appsThatComeAndGoAtOnceMakeNoDifference() {
        var extras = SettledExtras()
        #expect(extras.note(false, at: 0) == nil && extras.note(false, at: 0.5) == nil && extras.note(false, at: 1) == false)
        #expect(extras.note(true, at: 11) == nil && extras.note(true, at: 13.5) == nil && extras.note(false, at: 13.8) == nil)
        #expect(extras.note(true, at: 14) == nil && extras.note(true, at: 17) == true)
        #expect(extras.note(nil, at: 18) == nil && extras.note(true, at: 19) == nil && extras.note(true, at: 22) == true)
    }
}
