import Foundation
import Observation
import Testing
@testable import Dockit

@MainActor @Suite struct PermissionsTests {
    /// Stands in for the system, which would show its requests to whoever runs the tests.
    private final class Fake: PermissionSystem {
        var now: TimeInterval = 100
        var given: Set<Permissions.Use> = []
        var asked: [Permissions.Use] = []
        var requested: [Permissions.Use] = []
        var opened: [Permissions.Use] = []

        func isGiven(_ use: Permissions.Use) -> Bool {
            asked.append(use)
            return given.contains(use)
        }
        func request(_ use: Permissions.Use) -> Bool {
            requested.append(use)
            return given.contains(use)
        }
        func openSettings(for use: Permissions.Use) { opened.append(use) }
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

    @Test func askingOpensTheSettingsOnlyWhileThePermissionIsMissing() {
        let system = Fake()
        let permissions = Permissions(system: system)
        for use in [Permissions.Use.readingDock, .tellingDock, .recordingScreen] { permissions.ask(for: use) }
        #expect(system.requested == [.readingDock, .tellingDock, .recordingScreen] && system.opened == system.requested)
        // Once as the app opens, there is only the system's own request.
        permissions.request(.tellingDock)
        #expect(system.requested.count == 4 && system.opened.count == 3 && !permissions.mayTellDock)
        system.given = [.tellingDock]
        permissions.ask(for: .tellingDock)
        #expect(system.opened.count == 3 && permissions.mayTellDock)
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
