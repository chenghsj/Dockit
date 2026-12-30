import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome")]

@MainActor @Suite struct SortingTests {
    /// Sorts with a tool that gives this answer, after doing something to the arrangement in the meantime.
    private func sort(
        _ model: DockModel, answer: [String: String], meanwhile: @escaping @MainActor @Sendable () -> Void = {}
    ) async {
        model.askAgent = { _, _ in
            await meanwhile()
            return answer
        }
        model.sort(with: SortingAgent(.claude))
        #expect(model.sorting == SortingAgent(.claude) && !model.canSort)
        await model.sortingTask?.value
        #expect(model.sorting == nil && model.canSort)
    }

    @Test func movesAppsInOneStepAndWaitsForApply() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.undoManager = undo
        let dock = try fixture.dock
        let before = model.placement
        await sort(model, answer: [
            "com.apple.mail": "productivity", "com.apple.Safari": "development", "com.google.Chrome": "browser",
        ])
        #expect(model.placement["com.apple.mail"] == "productivity" && model.placement["com.apple.Safari"] == "development")
        #expect(model.settings.assignments == ["com.apple.mail": "productivity", "com.apple.Safari": "development"])
        #expect(try fixture.dock == dock, "The Dock itself waits for apply")
        guard case .success = model.status else { return #expect(Bool(false), "\(String(describing: model.status))") }
        #expect(fixture.model.storage.loadSettings().assignments.count == 2, "It is saved")
        undo.undo()
        #expect(model.placement == before && model.settings.assignments.isEmpty)
    }

    @Test func leavesWhatWasMovedByHandInTheMeantime() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        await sort(model, answer: ["com.apple.mail": "ai", "com.apple.Safari": "ai", "com.google.Chrome": "gone"]) {
            model.move(tileID: "com.apple.mail", to: "finance")
        }
        #expect(model.placement["com.apple.mail"] == "finance" && model.placement["com.apple.Safari"] == "ai")
        #expect(model.placement["com.google.Chrome"] == "browser", "There is no such category")
    }

    @Test func aGroupMovesAsOne() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.group(tileIDs: ["com.apple.Safari", "com.google.Chrome"])
        let group = try #require(model.settings.groups.first)
        let start = model.placement
        #expect(start["com.apple.Safari"] == "browser")
        await sort(model, answer: [group.id: "productivity", "com.apple.mail": "communication"])
        #expect(model.groups(in: "productivity").map(\.id) == [group.id])
        #expect(model.tiles(in: "productivity").map(\.id) == ["com.apple.Safari", "com.google.Chrome"])
        #expect(model.placement["com.apple.mail"] == "communication")
    }

    @Test func withoutAToolTheRulesDecideAndGroupsStay() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let undo = UndoManager()
        model.sort(with: nil)
        #expect(model.sorting == nil && model.settings.assignments.isEmpty, "They are where the rules have them")
        model.group(tileIDs: ["com.apple.Safari", "com.google.Chrome"])
        model.move(try #require(model.settings.groups.first), to: "ai")
        model.move(tileID: "com.apple.mail", to: "finance")
        let before = model.placement
        model.undoManager = undo
        model.sort(with: nil)
        #expect(model.placement == [
            "com.apple.mail": "communication", "com.apple.Safari": "ai", "com.google.Chrome": "ai",
        ])
        #expect(model.settings.assignments["com.apple.mail"] == nil && model.settings.groups.count == 1)
        undo.undo()
        #expect(model.placement == before)
    }

    @Test func aPartialAnswerIsSaidToBeOne() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        await sort(fixture.model, answer: ["com.apple.mail": "ai"])
        guard case .notice = fixture.model.status else { return #expect(Bool(false)) }
        #expect(fixture.model.placement["com.apple.mail"] == "ai")
    }

    @Test func failingOrCancellingChangesNothing() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        let before = model.settings
        model.askAgent = { _, _ in throw SortingError.failed("Not logged in") }
        model.sort(with: SortingAgent(.codex))
        await model.sortingTask?.value
        guard case .failure(let text) = model.status else { return #expect(Bool(false)) }
        #expect(text.contains("Codex") && text.contains("Not logged in"))

        model.askAgent = { _, _ in
            try await Task.sleep(for: .seconds(20))
            return ["com.apple.mail": "ai"]
        }
        model.sort(with: SortingAgent(.codex))
        let task = model.sortingTask
        model.cancelSorting()
        await task?.value
        #expect(model.settings == before && model.status == nil && model.canSort)
    }
}
