import CoreGraphics
import DockPopup
import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.apple.TV", "TV")]
private let gap = "spacer:small-spacer-tile"
private let (safari, mail, tv) = ("app:com.apple.Safari", "app:com.apple.mail", "app:com.apple.TV")
private let other = "com.apple.calculator"

/// When the gaps are tidied: a stand-in for the system tells of a Dock that is a scratch one, on a clock of its own.
@MainActor @Suite final class GapTidierTests {
    private let fixture: Fixture
    private let system = Standin()
    private let watcher: DockWatcher
    private let tidier: GapTidier
    private var model: DockModel { fixture.model }
    /// Whether anything is drawn at the Dock. That it is looked at then is not for the tidier to ask for.
    private var isDrawn = true

    /// A Dock that hides and is away, arranged with gaps, and one after the last app for the calculator, which is open.
    init() async throws {
        fixture = try Fixture(apps)
        watcher = DockWatcher(system: system)
        tidier = GapTidier(watcher: watcher, model: fixture.model)
        let contents = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others, timing: DockTiming(hides: true)))
        model.applied.mayTidyEnd = true
        model.reload()
        model.setSpacer(.small)
        model.setRunning(.gap)
        system.open = [other]
        system.isOnScreen = false
        await model.apply()
        try read()
        #expect(try fixture.dock == [safari, gap, mail, gap, tv, gap] && !model.hasChanges)
    }

    isolated deinit { fixture.tearDown() }

    private func read() throws { system.apps = try fixture.preferences.read().apps }

    /// As when its user takes it out of the Dock.
    private func takeOut(_ id: String) throws {
        let contents = try fixture.preferences.read()
        try fixture.preferences.write(
            DockContents(apps: contents.apps.filter { DockItem($0).identifier != id }, others: contents.others)
        )
        try read()
        model.reload()
    }

    private func open(_ open: [String?]) {
        system.open = open
        watcher.appsChanged()
    }

    /// One look at the Dock after this much time, as `DockLines` has it, and all that comes of it.
    @discardableResult
    private func look(after time: TimeInterval = 0, _ change: (inout DockScene) -> Void = { _ in }) async throws -> TimeInterval? {
        system.now += time
        var needs = DockNeeds(hasLines: isDrawn)
        if !needs.any { needs.hasWrongGaps = tidier.needsLook }
        var scene = watcher.look(for: needs)
        change(&scene)
        let wait = tidier.note(scene, isLooked: needs.any)
        await tidier.tidying?.value
        try read()
        return wait
    }

    // MARK: How long it waits

    @Test func aLeftoverGapGoesOnceTheDockHasBeenAwayForASecond() async throws {
        #expect(try await look() == nil, "Nothing is wrong")
        #expect(try await look(after: 5) == nil, "Nothing is wrong")
        try takeOut("com.apple.mail")
        let left = try fixture.dock
        system.place = Standin.atDock
        #expect(try await look(after: 1) == nil, "Its user is still at it")
        #expect(try await look(after: 5) == nil, "Its user is still at it")
        #expect(try fixture.dock == left, "Its user is still at it")
        system.place = Standin.away
        #expect(try await look(after: 0.25) == 1)
        #expect(try await look(after: 0.75) == 0.25)
        #expect(try fixture.dock == left)
        #expect(try await look(after: 0.25) == nil)
        #expect(try fixture.dock == [safari, gap, tv, gap] && !model.hasChanges)
        #expect(try await look(after: 2) == nil)
    }

    @Test func eachOfTheseBeginsTheWaitAnew() async throws {
        try takeOut("com.apple.mail")
        let left = try fixture.dock
        let geometry = DockGeometry(
            measure: DockMeasure(start: 100, length: 400, thickness: 60, places: []), side: .bottom, endsWithGap: false,
            screen: CGRect(x: 0, y: 0, width: 1000, height: 800)
        )
        let changes: [(inout DockScene) -> Void] = [
            { $0.slide.leaving = geometry }, { $0.slide.shown = geometry }, { $0.slide.isKept = true }, { $0.isStirred = true },
            { $0.hides = false },
        ]
        for change in changes {
            #expect(try await look(after: 0.5) == 1)
            #expect(try await look(after: 0.5, change) == nil)
        }
        #expect(try await look(after: 0.5) == 1)
        system.pressedButtons = 1
        #expect(try await look(after: 0.5) == nil)
        system.pressedButtons = 0
        #expect(try await look(after: 0.5) == 1)
        // It cannot be told then that the Dock is away.
        system.mayReadDock = false
        #expect(try await look(after: 0.5) == nil)
        #expect(try await look(after: 5) == nil)
        #expect(try fixture.dock == left)
    }

    @Test func aDockThatStaysOnTheScreenIsLeftAlone() async throws {
        try takeOut("com.apple.mail")
        let left = try fixture.dock
        system.hides = false
        for _ in 0..<5 { #expect(try await look(after: 1) == nil) }
        #expect(try fixture.dock == left && model.canTidyGaps())
    }

    @Test func theGapAtTheEndWaitsUntilTheOpenAppsHaveSettled() async throws {
        let whole = try fixture.dock
        try await look(after: 5)
        open([])
        #expect(try await look(after: 1) == nil)
        #expect(try await look(after: 0.9) == nil)
        #expect(try fixture.dock == whole)
        try await look(after: 0.1)
        #expect(try fixture.dock == whole.dropLast() && !model.hasChanges)
        // Longer for one that is opened, which may be gone again in a moment.
        open([other])
        #expect(try await look(after: 1) == nil)
        #expect(try await look(after: 2.5) == nil)
        open([])
        try await look(after: 0.3)
        open([other])
        #expect(try await look(after: 0.2) == nil)
        #expect(try await look(after: 2.9) == nil)
        #expect(try fixture.dock == whole.dropLast())
        try await look(after: 0.1)
        #expect(try fixture.dock == whole && !model.hasChanges)
    }

    @Test func whetherTheEndMayBeTidiedIsFollowed() async throws {
        open([])
        system.minimizesIntoApps = true
        for _ in 0..<5 { #expect(try await look(after: 1) == nil) }
        #expect(!model.applied.mayTidyEnd)
        system.minimizesIntoApps = false
        for _ in 0..<3 { try await look(after: 1) }
        #expect(try model.applied.mayTidyEnd && fixture.dock.last == tv)
    }

    // MARK: Right before it

    /// Each of these is only asked once it is time, and then again at the next look.
    @Test func theDockIsNotStartedAgainWhileItIsInUse() async throws {
        try takeOut("com.apple.mail")
        let left = try fixture.dock
        try await look()
        system.isCommandDown = true
        try await look(after: 2)
        #expect(try fixture.dock == left, "The Dock shows the open apps to switch between")
        (system.isCommandDown, system.isOnScreen) = (false, true)
        try await look(after: 1)
        #expect(try fixture.dock == left, "It is out, though nothing told of it")
        system.isOnScreen = false
        try await look(after: 1)
        #expect(try fixture.dock == [safari, gap, tv, gap])
    }

    @Test func anAppThatCameOrWentSinceTheLastLookCounts() async throws {
        let whole = try fixture.dock
        open([])
        try await look()
        // Nothing has told of it yet: what is open is only asked for now and then.
        system.open = [other]
        try await look(after: 1)
        #expect(try fixture.dock == whole)
    }

    @Test func minimizedWindowsAreNotBroughtBack() async throws {
        try takeOut("com.apple.mail")
        let left = try fixture.dock
        try await look()
        system.hasMinimizedWindows = true
        try await look(after: 1)
        system.hasMinimizedWindows = false
        #expect(try await look(after: 4.9) == nil, "Asking takes long, so not at every look")
        #expect(try fixture.dock == left, "Asking takes long, so not at every look")
        try await look(after: 0.1)
        #expect(try fixture.dock == [safari, gap, tv, gap])
    }

    // MARK: With nothing drawn

    /// Nothing else has the Dock looked at then.
    @Test func gapsAreTidiedWithNothingDrawnAsWell() async throws {
        isDrawn = false
        try takeOut("com.apple.mail")
        #expect(tidier.needsLook)
        try await look()
        #expect(try await look(after: 0.5) == 0.5)
        try await look(after: 0.5)
        #expect(try fixture.dock == [safari, gap, tv, gap] && !tidier.needsLook)
        open([])
        for _ in 0..<4 { try await look(after: 1) }
        #expect(try fixture.dock == [safari, gap, tv] && !tidier.needsLook)
    }

    @Test func aDockThatIsNotToBeTidiedIsNotLookedAtForIt() async throws {
        #expect(!tidier.needsLook)
        try takeOut("com.apple.mail")
        system.mayReadDock = false
        #expect(!tidier.needsLook)
        system.mayReadDock = true
        #expect(tidier.needsLook)
        let contents = try fixture.preferences.read()
        try fixture.preferences.write(DockContents(apps: contents.apps, others: contents.others, timing: DockTiming(hides: false)))
        model.reload()
        #expect(!tidier.needsLook && model.canTidyGaps(), "It stays on the screen, and its gap waits for apply")
    }

    // MARK: Afterwards

    @Test func aDockThatDidNotKeepItIsNotAskedAgain() async throws {
        try takeOut("com.apple.mail")
        let left = try fixture.preferences.read()
        // As a Dock that writes its own settings again once it has started.
        let model = DockModel(
            preferences: fixture.preferences, storage: Storage(directory: fixture.directory), mayTidyEnd: true, appFolders: []
        ) { [fixture] _ in try? fixture.preferences.write(DockContents(apps: left.apps, others: left.others)) }
        let tidier = GapTidier(watcher: watcher, model: model)
        func look(after time: TimeInterval) async -> TimeInterval? {
            system.now += time
            let wait = tidier.note(watcher.look(for: DockNeeds(hasLines: true)), isLooked: true)
            await tidier.tidying?.value
            return wait
        }
        #expect(await look(after: 1) == 1)
        #expect(await look(after: 1) == nil)
        #expect(try fixture.dock == DockLayout.signature(left.apps) && model.canTidyGaps())
        #expect(await look(after: 0.1) == nil, "It waits for apply now")
        #expect(!tidier.needsLook, "It waits for apply now")
    }
}
