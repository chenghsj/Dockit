import DockitCore
import Foundation
import Testing
@testable import Dockit

/// The Dock's own dots while this app is not open to make its marks.
@MainActor
struct ReturnedDotsTests {
    private let apps = [("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome"), ("com.apple.mail", "Mail")]

    private func start(_ fixture: Fixture) -> DockModel {
        DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait)
    }

    private func dots(_ fixture: Fixture) throws -> Bool? { try fixture.preferences.read().timing?.showsIndicators }

    private func add(_ identifier: String, to fixture: Fixture) throws {
        let now = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: now.apps + [Fixture.tile(identifier, identifier)], others: now.others))
    }

    @Test func quittingTurnsThemOnAndStartingOffAgain() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.small)
        fixture.model.setMarks(.own)
        await fixture.model.apply()
        let arranged = try fixture.dock
        #expect(try dots(fixture) == false && arranged.contains("spacer:small-spacer-tile"))

        await fixture.model.makeDockPlain()
        #expect(try dots(fixture) == true)
        #expect(try !fixture.dock.contains("spacer:small-spacer-tile"))

        let again = start(fixture)
        #expect(!again.hasChanges && again.marks == .own, "Not taken for a change that waits")
        await again.arrangeDockAgain()
        #expect(try dots(fixture) == false)
        #expect(try fixture.dock == arranged)
        #expect(!again.hasChanges && again.applied.drawsMarks)
        #expect(!start(fixture).hasChanges)
    }

    @Test func aDockWithNothingToTakeOutGetsThemToo() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.none)
        fixture.model.setSplitsDock(false)
        fixture.model.setRunningSeparator(.none)
        fixture.model.setMarks(.own)
        await fixture.model.apply()
        let arranged = try fixture.dock
        #expect(!arranged.contains { $0.hasPrefix("spacer:") })

        await fixture.model.makeDockPlain()
        #expect(try dots(fixture) == true)
        #expect(try fixture.dock == arranged)

        // An app that came to the Dock meanwhile stays.
        try add("com.apple.Music", to: fixture)
        let again = start(fixture)
        await again.arrangeDockAgain()
        #expect(try dots(fixture) == false)
        #expect(try fixture.dock == arranged + ["app:com.apple.Music"])
        #expect(!again.hasChanges && again.applied.drawsMarks)
    }

    @Test func aDockChangedMeanwhileLosesThemAsWell() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.small)
        fixture.model.setMarks(.own)
        await fixture.model.apply()
        await fixture.model.makeDockPlain()
        try add("com.apple.Music", to: fixture)

        let again = start(fixture)
        await again.arrangeDockAgain()
        #expect(try dots(fixture) == false)
        #expect(try fixture.dock.contains("spacer:small-spacer-tile") && fixture.dock.contains("app:com.apple.Music"))
        #expect(!again.hasChanges && again.applied.drawsMarks)
    }

    @Test(arguments: [false, true]) func aChoiceThatWaitsStillWaits(isChangedMeanwhile: Bool) async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.small)
        fixture.model.setMarks(.own)
        await fixture.model.apply()
        fixture.model.setMarks(.system)
        await fixture.model.makeDockPlain()
        #expect(try dots(fixture) == true)
        if isChangedMeanwhile { try add("com.apple.Music", to: fixture) }

        let again = start(fixture)
        await again.arrangeDockAgain()
        #expect(try dots(fixture) == false)
        #expect(again.marks == .system && again.hasChanges && again.applied.drawsMarks)
    }

    @Test func theyStayOffWhereNoneWereChosen() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setSpacer(.small)
        fixture.model.setMarks(.none)
        await fixture.model.apply()
        await fixture.model.makeDockPlain()
        #expect(try dots(fixture) == false)
        await start(fixture).arrangeDockAgain()
        #expect(try dots(fixture) == false)
    }

    @Test func aDockThatIsLeftArrangedKeepsThemOffButNotOnceTheAppIsRemoved() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        fixture.model.setMarks(.own)
        await fixture.model.apply()
        fixture.model.setLeavesDockPlain(false)
        await fixture.model.makeDockPlain()
        #expect(try dots(fixture) == false)
        await fixture.model.makeDockPlain(always: true)
        #expect(try dots(fixture) == true)
    }
}
