import CoreGraphics
import Foundation
import Observation
import Testing
@testable import Dockit

@MainActor @Suite struct PermissionsTests {
    /// Stands in for the system, which would show its requests to whoever runs the tests.
    private final class Fake: PermissionSystem {
        var now: TimeInterval = 100
        var given: Set<Permissions.Use> = []
        /// What a request says yes to, though it is not given.
        var wronglySaidYesTo: Set<Permissions.Use> = []
        var asked: [Permissions.Use] = []
        var requested: [Permissions.Use] = []
        var opened: [Permissions.Use] = []
        var reach = Permissions.Reach.none
        var settingsAreOpen = false
        var recordsNext = false
        var looksAtRecording = 0
        var requestWindows: Set<CGWindowID> = []
        /// The window that the next request shows.
        var shows: CGWindowID?

        func isGiven(_ use: Permissions.Use) -> Bool {
            asked.append(use)
            return given.contains(use)
        }
        func request(_ use: Permissions.Use) -> Bool {
            requested.append(use)
            if let window = shows { requestWindows.insert(window) }
            return given.contains(use) || wronglySaidYesTo.contains(use)
        }
        func openSettings(for use: Permissions.Use) { opened.append(use) }
        func recordsOnceReopened() async -> Bool {
            looksAtRecording += 1
            return recordsNext
        }
    }

    @Test func theSheetShowsOnceWhereThePermissionIsMissing() throws {
        let suite = "dockit-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let permissions = Permissions(system: Fake())
        let state = WindowState()
        AccessibilitySheet.showAtFirst(state, permissions: permissions, defaults: defaults)
        #expect(state.asking == .readingDock)
        state.asking = nil
        AccessibilitySheet.showAtFirst(state, permissions: permissions, defaults: defaults)
        #expect(state.asking == nil)
    }

    @Test func theSheetStaysAwayWhereThePermissionIsGiven() throws {
        let suite = "dockit-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let system = Fake()
        system.given = [.readingDock]
        let state = WindowState()
        AccessibilitySheet.showAtFirst(state, permissions: Permissions(system: system), defaults: defaults)
        #expect(state.asking == nil)
    }

    @Test func whetherTheScreenCanBeRecordedIsAskedRarely() {
        let system = Fake()
        let permissions = Permissions(system: system)
        #expect(!permissions.mayRecordScreen && !permissions.mayRecordScreen && system.asked.count == 1)
        // A no is kept for two seconds.
        system.given = [.recordingScreen]
        system.now += 1.9
        #expect(!permissions.mayRecordScreen && system.asked.count == 1)
        system.now += 0.2
        #expect(permissions.mayRecordScreen && system.asked.count == 2)
        // A yes for good.
        system.given = []
        system.now += 1000
        #expect(permissions.mayRecordScreen && system.asked.count == 2)
    }

    @Test func theTwoQuestionsUnderAccessibilityAreKeptApart() {
        let system = Fake()
        let permissions = Permissions(system: system)
        system.given = [.readingDock]
        // Reading the Dock goes by the system's word every time, also when that is taken back.
        #expect(permissions.mayReadDock && !permissions.mayTellDock)
        system.given = [.tellingDock]
        #expect(!permissions.mayReadDock)
        // Telling it something goes by the last look, and asks nothing by itself.
        #expect(!permissions.mayTellDock && !system.asked.contains(.tellingDock))
        permissions.look(at: .tellingDock)
        #expect(permissions.mayTellDock && permissions.mayTellDock && system.asked.filter { $0 == .tellingDock }.count == 1)
    }

    @Test func askingOpensTheSettingsOnlyWhileThePermissionIsMissing() async {
        let system = Fake()
        let permissions = Permissions(system: system, patience: .zero)
        for use in [Permissions.Use.readingDock, .tellingDock, .recordingScreen] { await permissions.ask(for: use)?.value }
        #expect(system.requested == [.readingDock, .tellingDock, .recordingScreen] && system.opened == system.requested)
        // The request alone opens nothing.
        permissions.request(.tellingDock)
        #expect(system.requested.count == 4 && system.opened.count == 3 && !permissions.mayTellDock)
        system.given = [.tellingDock]
        await permissions.ask(for: .tellingDock)?.value
        #expect(system.opened.count == 3 && permissions.mayTellDock)
    }

    /// Accessibility is allowed for some apps, and telling the Dock where the pointer is takes more.
    @Test func askingOpensTheSettingsWhereOnlyTheRequestSaysYes() async {
        let system = Fake()
        let permissions = Permissions(system: system, patience: .zero)
        (system.given, system.reach, system.wronglySaidYesTo) = ([.readingDock], .some, [.tellingDock])
        await permissions.ask(for: .tellingDock)?.value
        #expect(system.opened == [.tellingDock] && !permissions.mayTellDock)
    }

    @Test func theSettingsStayClosedWhereTheSystemAsksItself() async {
        let system = Fake()
        let permissions = Permissions(system: system, patience: .milliseconds(1))
        system.shows = 7
        await permissions.ask(for: .recordingScreen)?.value
        #expect(system.requested == [.recordingScreen] && system.opened.isEmpty)
        // It is still there, maybe behind other windows, and no other one shows.
        await permissions.ask(for: .recordingScreen)?.value
        #expect(system.opened == [.recordingScreen])
    }

    @Test func askingTwiceInARowOpensTheSettingsOnce() async {
        let system = Fake()
        let permissions = Permissions(system: system, patience: .milliseconds(30))
        let first = permissions.ask(for: .recordingScreen)
        await permissions.ask(for: .recordingScreen)?.value
        await first?.value
        #expect(system.opened == [.recordingScreen])
    }

    @Test func aPermissionForOtherAppsIsNotOneForTheDock() {
        let system = Fake()
        let permissions = Permissions(system: system)
        #expect(!permissions.mayReadDock && permissions.accessibility == .missing)
        system.reach = .some
        #expect(!permissions.mayReadDock && !permissions.readsDock && permissions.accessibility == .partly)
        system.given = [.readingDock]
        // For views, as of the last look.
        #expect(!permissions.readsDock)
        #expect(permissions.mayReadDock && permissions.readsDock && permissions.accessibility == .partly)
    }

    /// It said "for some apps only", which has other steps to follow, as the other answer was still the one from before.
    @Test(arguments: [false, true]) func takenBackItIsMissing(stillSaysItMayTell: Bool) {
        let system = Fake()
        let permissions = Permissions(system: system)
        (system.given, system.reach) = ([.readingDock, .tellingDock], .all)
        for use in [Permissions.Use.readingDock, .tellingDock] { permissions.look(at: use) }
        #expect(permissions.accessibility == .given)
        // Only whether the Dock may be read is asked all the time.
        (system.given, system.reach) = (stillSaysItMayTell ? [.tellingDock] : [], .none)
        #expect(!permissions.mayReadDock && permissions.accessibility == .missing)
        #expect(permissions.mayTellDock == stillSaysItMayTell)
        let asked = system.asked.filter { $0 == .tellingDock }.count
        #expect(!permissions.mayReadDock && system.asked.filter { $0 == .tellingDock }.count == asked, "Asked once, as it takes long")
        // Given again for some apps only.
        system.reach = .some
        #expect(!permissions.mayReadDock && permissions.accessibility == .partly)
    }

    /// As the system has it in an app that was open when its user allowed everything.
    @Test func allThatIsGivenToARunningAppCountsOnceItIsOpenedAgain() {
        let system = Fake()
        let permissions = Permissions(system: system)
        (system.given, system.reach) = ([.readingDock], .all)
        for use in [Permissions.Use.readingDock, .tellingDock] { permissions.look(at: use) }
        #expect(permissions.readsDock && !permissions.mayTellDock && permissions.accessibility == .needsReopening)
        system.given.insert(.tellingDock)
        permissions.look(at: .tellingDock)
        #expect(permissions.accessibility == .given)
    }

    @Test func openingAgainIsOfferedOnlyOnceRecordingIsAllowed() async {
        let system = Fake()
        let permissions = Permissions(system: system, pause: .milliseconds(1), patience: .zero)
        system.settingsAreOpen = true
        let page = Task { await permissions.watchRecording() }
        // Asking for it is not having it.
        await permissions.ask(for: .recordingScreen)?.value
        while system.looksAtRecording < 3 { await Task.yield() }
        #expect(permissions.recording == .missing)
        system.recordsNext = true
        while permissions.recording == .missing { await Task.yield() }
        #expect(permissions.recording == .needsReopening)
        // Taken back before the app was opened again.
        system.recordsNext = false
        while permissions.recording == .needsReopening { await Task.yield() }
        // Should it count at once, there is nothing more to find out.
        system.given = [.recordingScreen]
        system.now += 10
        await page.value
        #expect(permissions.recording == .given)
    }

    @Test func recordingIsLookedAtOnlyWhileTheSettingsAreOpen() async throws {
        let system = Fake()
        let permissions = Permissions(system: system, pause: .milliseconds(1))
        let page = Task { await permissions.watchRecording() }
        try await Task.sleep(for: .milliseconds(30))
        #expect(system.looksAtRecording == 1)
        system.settingsAreOpen = true
        while system.looksAtRecording < 4 { await Task.yield() }
        // Given right before they were closed.
        (system.settingsAreOpen, system.recordsNext) = (false, true)
        while permissions.recording == .missing { await Task.yield() }
        let looks = system.looksAtRecording
        try await Task.sleep(for: .milliseconds(30))
        #expect(system.looksAtRecording <= looks + 1)
        page.cancel()
        await page.value
    }

    @Test func aPermissionGivenWhileAPageShowsIsNoticed() async throws {
        let system = Fake()
        let permissions = Permissions(system: system, pause: .milliseconds(1))
        let page = Task { await permissions.watch(.tellingDock) }
        while system.asked.count < 3 { await Task.yield() }
        // Seen by whoever goes by the answer, as a view does, and only when there is another one.
        let changes = Changes()
        withObservationTracking { _ = permissions.mayTellDock } onChange: { changes.count += 1 }
        let before = system.asked.count
        while system.asked.count < before + 2 { await Task.yield() }
        #expect(changes.count == 0)
        system.given = [.tellingDock]
        await page.value
        #expect(permissions.mayTellDock && changes.count == 1)
        // Nothing more is asked once it is given.
        let asked = system.asked.count
        try await Task.sleep(for: .milliseconds(20))
        #expect(system.asked.count == asked)
    }

    @Test func nothingIsAskedOnceThePageIsGone() async throws {
        let system = Fake()
        let permissions = Permissions(system: system, pause: .milliseconds(1))
        let page = Task { await permissions.watch(.readingDock) }
        while system.asked.count < 3 { await Task.yield() }
        page.cancel()
        await page.value
        let asked = system.asked.count
        try await Task.sleep(for: .milliseconds(20))
        #expect(system.asked.count == asked && !permissions.mayReadDock)
    }

    /// Changed on the main thread only, like all of this.
    private final class Changes: @unchecked Sendable { var count = 0 }
}
