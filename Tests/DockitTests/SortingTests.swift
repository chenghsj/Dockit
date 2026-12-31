import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome")]
private let music = DockCategory(id: "music", name: "Music", symbol: "music.note", color: .red)

/// What the model was asked.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [SortingQuestion] = []
    var questions: [SortingQuestion] { lock.withLock { kept } }
    func note(_ question: SortingQuestion) { lock.withLock { kept.append(question) } }
}

@MainActor @Suite struct ModelSortingTests {
    /// Sorts with a model that gives this answer, after doing something to the arrangement in the meantime.
    @discardableResult
    private func sort(
        _ model: DockModel, answer: [String: String], unanswered: Int = 0, meanwhile: @escaping @MainActor @Sendable () -> Void = {}
    ) async -> Asked {
        let asked = Asked()
        model.sortingModel = SortingModel(availability: { .ready }) { question, _ in
            asked.note(question)
            await meanwhile()
            return SortingModel.Answer(places: answer, unanswered: unanswered)
        }
        model.sort()
        await model.sortingTask?.value
        #expect(!model.isSorting && model.canSort)
        return asked
    }

    /// Nothing is moved, and why is said beside the button, not at the bottom of the window.
    private func expectHurdle(_ model: DockModel, _ hurdle: DockModel.SortingHurdle, _ act: () async -> Void) async {
        let before = model.settings, places = model.placement
        model.status = nil
        #expect(model.sortingHurdle == hurdle)
        await act()
        #expect(model.settings == before && model.placement == places && model.message == nil)
    }

    /// Nothing is moved, and why is said.
    private func expectNothingMoved(_ model: DockModel, _ why: String, _ act: () async -> Void) async {
        let before = model.settings, places = model.placement
        await act()
        #expect(model.settings == before && model.placement == places)
        #expect(model.status == .notice(localized(why)))
    }

    @Test func withoutCategoriesOfOnesOwnThereIsNothingToSort() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.move(tileID: "com.apple.mail", to: "finance")
        let places = model.placement
        let asked = await sort(model, answer: ["com.apple.Safari": "finance"])
        #expect(!model.offersSorting && asked.questions.isEmpty && model.placement == places)
        model.saveCategory(music)
        #expect(model.offersSorting, "The button comes with the first one")
        model.deleteCategory(music.id)
        #expect(!model.offersSorting)
    }

    @Test func sortsIntoCategoriesOfOnesOwnAndLeavesWhatWasPlacedByHand() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.move(tileID: "com.apple.mail", to: "finance")
        let undo = UndoManager()
        model.undoManager = undo
        let dock = try fixture.dock
        let before = model.placement
        let asked = await sort(model, answer: ["com.apple.Safari": "music", "com.apple.mail": "music"])
        #expect(asked.questions.first?.items.map(\.id) == ["com.apple.Safari", "com.google.Chrome"], "Mail is not asked about")
        #expect(asked.questions.first?.answers == ["Music", SortingQuestion.none])
        #expect(model.placement == [
            "com.apple.mail": "finance", "com.apple.Safari": "music", "com.google.Chrome": "browser",
        ])
        let assignments = ["com.apple.mail": "finance", "com.apple.Safari": "music"]
        #expect(model.settings.assignments == assignments)
        #expect(try fixture.dock == dock, "The Dock itself waits for apply")
        #expect(model.message == .success(String(localized: "「\("Safari")」移到「\("Music")」。", bundle: .shown)))
        #expect(fixture.model.storage.loadSettings().assignments == assignments, "It is saved")
        undo.undo()
        #expect(model.placement == before && model.settings.assignments == ["com.apple.mail": "finance"], "One step")
    }

    @Test func aMacWithoutAModelLeavesEverythingWhereItIs() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.move(tileID: "com.apple.mail", to: "music")
        model.sortingModel = SortingModel(availability: { .notNow }) { _, _ in SortingModel.Answer(places: ["com.apple.Safari": "music"]) }
        await expectHurdle(model, .noModel) {
            model.sort()
            #expect(model.sortingTask == nil && !model.isSorting)
        }
    }

    @Test func whenAllIsPlacedByHandNothingIsAsked() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        for (id, _) in apps { model.move(tileID: id, to: "finance") }
        await expectHurdle(model, .allPlacedByHand) {
            let asked = await sort(model, answer: ["com.apple.Safari": "music"])
            #expect(asked.questions.isEmpty)
        }
        model.resetAssignments()
        #expect(model.sortingHurdle == nil)
        await sort(model, answer: ["com.apple.Safari": "music"])
        #expect(model.placement["com.apple.Safari"] == "music", "Started over, they are asked about again")
    }

    @Test func leavesWhatWasMovedByHandInTheMeantime() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        await sort(model, answer: ["com.apple.mail": "music", "com.apple.Safari": "music", "com.google.Chrome": "gone"]) {
            model.move(tileID: "com.apple.mail", to: "finance")
        }
        #expect(model.placement["com.apple.mail"] == "finance" && model.placement["com.apple.Safari"] == "music")
        #expect(model.placement["com.google.Chrome"] == "browser", "There is no such category")
    }

    @Test func aGroupIsNotAskedAbout() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.group(tileIDs: ["com.apple.Safari", "com.google.Chrome"])
        let group = try #require(model.settings.groups.first)
        let asked = await sort(model, answer: [group.id: "music", "com.apple.Safari": "music"])
        #expect(asked.questions.first?.items.map(\.id) == ["com.apple.mail"])
        #expect(model.groups(in: "browser").map(\.id) == [group.id] && model.tiles(in: group).count == 2)
    }

    @Test func withoutAnAnswerNothingMovesAndItIsSaid() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.move(tileID: "com.apple.mail", to: "music")
        model.sortingModel = SortingModel(availability: { .ready }) { _, _ in throw CocoaError(.featureUnsupported) }
        await expectNothingMoved(model, "Apple Intelligence 沒有回答，沒有移動 app。") {
            model.sort()
            #expect(model.isSorting && !model.canSort)
            await model.sortingTask?.value
        }
    }

    @Test func cancellingChangesNothing() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.move(tileID: "com.apple.mail", to: "finance")
        let before = model.settings
        model.status = nil
        model.sortingModel = SortingModel(availability: { .ready }) { _, _ in
            try await Task.sleep(for: .seconds(20))
            return SortingModel.Answer(places: ["com.apple.mail": "music"])
        }
        model.sort()
        let task = model.sortingTask
        model.cancelSorting()
        await task?.value
        #expect(model.settings == before && model.status == nil && model.canSort)
    }

    @Test func itSaysWhichAppIsAskedAbout() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        var seen: [DockModel.Sorting?] = []
        let see: @MainActor @Sendable () -> Void = { seen.append(model.sorting) }
        model.sortingModel = SortingModel(availability: { .ready }) { question, asking in
            await see()
            for item in question.items {
                await asking(item)
                await see()
            }
            return SortingModel.Answer(places: [:])
        }
        model.sort()
        await model.sortingTask?.value
        #expect(seen.map { $0?.number } == [0, 1, 2, 3] && seen.allSatisfy { $0?.count == 3 })
        #expect(seen.map { $0?.id } == [nil, "com.apple.Safari", "com.google.Chrome", "com.apple.mail"])
        #expect(seen.last??.name == "Mail" && model.sorting == nil)
    }

    @Test func whatIsOnlyMovedWithinItsCategoryMeanwhileStaysToo() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        let answer = ["com.apple.Safari": "music", "com.google.Chrome": "music"]
        await sort(model, answer: answer) {
            model.beginDrag()
            model.preview("com.apple.Safari", .place(in: "browser"))
            model.endDrag(of: "com.apple.Safari")
        }
        #expect(model.placement["com.apple.Safari"] == "browser" && model.placement["com.google.Chrome"] == "music")
        #expect(model.settings.assignments["com.apple.Safari"] == nil, "It is only left alone this time")
        await sort(model, answer: answer)
        #expect(model.placement["com.apple.Safari"] == "music")

        model.resetAssignments()
        await sort(model, answer: answer) { model.shift(tileIDs: ["com.google.Chrome"], by: -1) }
        #expect(model.placement["com.google.Chrome"] == "browser" && model.placement["com.apple.Safari"] == "music")
    }

    @Test func stopsWhenItsAnswersNoLongerFit() async throws {
        let changes: [@MainActor @Sendable (DockModel) -> Void] = [
            { $0.saveCategory(DockCategory(id: "music", name: "Money", symbol: "music.note", color: .red)) },
            { $0.deleteCategory("music") },
            { $0.resetAssignments() },
        ]
        for change in changes {
            let fixture = try Fixture(apps)
            defer { fixture.tearDown() }
            let model = fixture.model
            model.saveCategory(music)
            model.move(tileID: "com.apple.mail", to: "finance")
            await sort(model, answer: ["com.apple.Safari": "music"]) { change(model) }
            #expect(model.placement["com.apple.Safari"] == "browser")
            #expect(model.status == .notice(localized("類別有變動，已停止分類。")))
        }
    }

    @Test func aNewColourOrCategoryMeanwhileDoesNotStopIt() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        await sort(model, answer: ["com.apple.Safari": "music"]) {
            model.saveCategory(DockCategory(id: "music", name: "Music", symbol: "star", color: .blue))
            model.saveCategory(DockCategory(id: "money", name: "Money", symbol: "star", color: .blue))
        }
        #expect(model.placement["com.apple.Safari"] == "music")
    }

    @Test func anAppThatIsAddedIsAskedAbout() async throws {
        let fixture = try Fixture(apps, installed: [("com.apple.TV", "TV")])
        defer { fixture.tearDown() }
        let model = fixture.model
        await model.loadInstalledApps()
        model.saveCategory(music)
        model.add(tileID: "com.apple.TV")
        #expect(model.placement["com.apple.TV"] == "entertainment" && model.settings.assignments.isEmpty)
        await sort(model, answer: ["com.apple.TV": "music"])
        #expect(model.placement["com.apple.TV"] == "music")
    }

    @Test func saysHowManyThereWasNoAnswerAbout() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        await sort(model, answer: [:], unanswered: 2)
        #expect(model.message == .notice(String(localized: "沒有移動 app，\(2) 個沒得到回答。", bundle: .shown)))
        await sort(model, answer: ["com.apple.Safari": "music"], unanswered: 2)
        #expect(model.message == .notice(
            String(localized: "「\("Safari")」移到「\("Music")」，\(2) 個沒得到回答。", bundle: .shown)
        ))
    }

    @Test func whatWasMovedIsMarkedUntilItIsElsewhereOrTheMessageIsClosed() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        func step(_ act: () -> Void) { undo.beginUndoGrouping(); act(); undo.endUndoGrouping() }
        func marked() -> [String] { model.tiles.map(\.id).filter { model.sortedMove(of: $0) != nil }.sorted() }
        undo.beginUndoGrouping()
        await sort(model, answer: ["com.apple.Safari": "music", "com.google.Chrome": "music"])
        undo.endUndoGrouping()
        let both = DockModel.Status.success(String(localized: "\(2) 個 app 換了類別，已標圓點。", bundle: .shown))
        #expect(marked() == ["com.apple.Safari", "com.google.Chrome"] && model.message == both)
        #expect(try model.title(of: #require(model.tile("com.apple.mail"))) == "Mail")
        undo.undo()
        #expect(marked().isEmpty && model.message == nil)
        undo.redo()
        #expect(marked().count == 2 && model.message == both)

        model.status = .notice("x")
        #expect(model.message == .notice("x"))
        model.closeMessage()
        #expect(model.message == both, "It only made way")

        step { model.move(tileID: "com.google.Chrome", to: "finance") }
        #expect(marked() == ["com.apple.Safari"])
        #expect(model.message == .success(String(localized: "「\("Safari")」移到「\("Music")」。", bundle: .shown)))
        model.closeMessage()
        #expect(marked().isEmpty && model.message == nil)
        #expect(model.placement["com.apple.Safari"] == "music", "Only the mark is gone")
    }

    @Test func oneThatWasMovedCanBePutBackInItsPlace() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        let answer = ["com.apple.Safari": "music", "com.google.Chrome": "music"]
        await sort(model, answer: answer)
        #expect(model.categoryBeforeSorting(of: "com.apple.Safari")?.id == "browser")
        model.moveBack(tileID: "com.google.Chrome")
        model.moveBack(tileID: "com.apple.Safari")
        #expect(model.tiles(in: "browser").map(\.id) == ["com.apple.Safari", "com.google.Chrome"], "In front of Chrome again")
        #expect(model.sortedMove(of: "com.apple.Safari") == nil && model.message == nil)
        await sort(model, answer: answer)
        #expect(model.placement["com.apple.Safari"] == "browser", "It is placed by hand now")
    }

    @Test func applyingAndSortingAnewTakeTheMarksAway() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        await sort(model, answer: ["com.apple.Safari": "music"])
        #expect(model.sorted != nil)
        await sort(model, answer: [:]) { #expect(model.sorted == nil) }
        #expect(model.sorted == nil)
        await sort(model, answer: ["com.google.Chrome": "music"])
        #expect(model.sorted != nil)
        #expect(await model.apply())
        #expect(model.sorted == nil && model.message == .success(localized("已套用到 Dock。")))
    }

    /// Apps in groups and those placed by hand, but not what is only moved in the meantime.
    @Test func saysHowManyWereLeftAsArranged() async throws {
        let fixture = try Fixture(apps + [("com.apple.Notes", "Notes"), ("com.apple.TV", "TV")])
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.group(tileIDs: ["com.apple.Safari", "com.google.Chrome"])
        model.move(tileID: "com.apple.mail", to: "finance")
        await sort(model, answer: [:]) { model.move(tileID: "com.apple.Notes", to: "finance") }
        #expect(model.status == .notice(String(localized: "沒有適合自建類別的 app，\(3) 個照你的安排沒動。", bundle: .shown)))
    }

    /// Only a success has the button that takes back the last "apply" next to it.
    @Test func doesNotOfferToTakeBackAnApply() async throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        await model.apply()
        #expect(model.revertible != nil)
        await sort(model, answer: [:])
        #expect(model.status == .notice(localized("沒有適合自建類別的 app。")))
        await sort(model, answer: ["com.apple.Safari": "music"])
        #expect(model.revertible == nil)
    }
}
