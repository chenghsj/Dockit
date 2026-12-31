import DockitCore
import Foundation

// Sorting at one click. Like every other change it is one step to undo, and waits for "apply".
extension DockModel {
    /// Which app is being asked about, and how many there are.
    struct Sorting: Equatable {
        let count: Int
        /// The first is 1. It is 0 until the first is asked about.
        var number = 0
        var id: String?
        var name = ""
        /// What was moved by hand in the meantime, if only within its category. It stays where it was put.
        var moved: Set<String> = []
    }

    /// What a sorting moved. It is marked until the next "apply" or sorting, or until its message is closed.
    struct Sorted: Equatable {
        struct Move: Equatable {
            let from: String
            let to: String
            /// The apps that came after it where it was, to put it back in its place.
            let following: [String]
        }

        /// By the ID of the app.
        let moves: [String: Move]
        let unanswered: Int
    }

    /// Why nothing can be sorted. It is said beside the button, as that is where one looks after a click that does
    /// nothing: in the line at the bottom of the window it went unseen.
    enum SortingHurdle: Identifiable {
        case noModel, allPlacedByHand

        var id: Self { self }

        var text: String {
            switch self {
            case .noModel: localized("現在不能用 Apple Intelligence，可能還沒開啟或還在下載。")
            case .allPlacedByHand: localized("所有 app 都照你的安排，沒有移動。")
            }
        }
    }

    var isSorting: Bool { sorting != nil }
    var canSort: Bool { !isSorting && !isApplying && !tiles.isEmpty && dragOrigin == nil }

    /// The rules only know the categories this app came with. Where to put an app among the others is a question
    /// for the Mac's model.
    var hasOwnCategories: Bool { categories.contains(where: \.isOwn) }

    /// Without categories of one's own there is nothing to do, as all that was not placed by hand is already where
    /// the rules have it. The button is not there then, nor on a Mac that can never have the model.
    var offersSorting: Bool { hasOwnCategories && sortingModel.availability() != .never }

    var sortingHurdle: SortingHurdle? {
        if sortingModel.availability() != .ready { return .noModel }
        return sortingQuestion == nil ? .allPlacedByHand : nil
    }

    private var sortingQuestion: SortingQuestion? { SortingQuestion(items: sortingItems, categories: categories) }

    /// Puts apps in the categories their user made, where the Mac's model finds that they fit one. What was placed
    /// by hand, and what is in a group, is not even asked about. Does nothing while it
    /// is not offered or there is a `sortingHurdle`.
    func sort() {
        guard canSort, offersSorting, sortingHurdle == nil, let question = sortingQuestion else { return }
        let model = sortingModel
        let skipped = tiles.count - question.items.count
        sorting = Sorting(count: question.items.count)
        sorted = nil
        status = nil
        sortingTask = Task {
            defer {
                sorting = nil
                sortingTask = nil
            }
            let answer = try? await model.answer(question) { [weak self] item in await self?.noteAsking(item, of: question) }
            // All are asked about. The arrangement may still have to wait below.
            sorting?.id = nil
            // A drag and an "apply" each have the arrangement to themselves.
            while !Task.isCancelled, dragOrigin != nil || isApplying { try? await Task.sleep(for: .milliseconds(50)) }
            guard !Task.isCancelled else { return }
            if question.holds(for: categories) { finishSorting(answer, skipped: skipped) } else { stopSorting() }
        }
    }

    private func noteAsking(_ item: SortingQuestion.Item, of question: SortingQuestion) {
        guard question.holds(for: categories) else { return stopSorting() }
        sorting?.number += 1
        sorting?.id = item.id
        sorting?.name = item.name
    }

    /// Nothing changes.
    func cancelSorting() { sortingTask?.cancel() }

    /// The same because the answers would no longer fit, which is said.
    func stopSorting() {
        guard isSorting else { return }
        cancelSorting()
        status = .notice(localized("類別有變動，已停止分類。"))
    }

    /// `answer` is nil when the model did not answer. What was placed by hand in the meantime stays. `skipped` is how
    /// many apps were not asked about.
    private func finishSorting(_ answer: SortingModel.Answer?, skipped: Int) {
        guard let answer else {
            status = .notice(localized("Apple Intelligence 沒有回答，沒有移動 app。"))
            return
        }
        let before = arrangement
        let moved = sorting?.moved ?? []
        change(localized("分到自建類別")) { $0.sort(into: answer.places.filter { !moved.contains($0.key) }) }
        // Saving failed, which matters more.
        if case .failure = status { return }
        let moves = placement.compactMap { id, category -> (String, Sorted.Move)? in
            guard let from = before.placement[id], from != category else { return nil }
            let following = before.tiles(in: from).map(\.id).drop { $0 != id }.dropFirst()
            return (id, Sorted.Move(from: from, to: category, following: Array(following)))
        }
        // These have a message of their own: see `message`.
        guard moves.isEmpty else {
            sorted = Sorted(moves: Dictionary(uniqueKeysWithValues: moves), unanswered: answer.unanswered)
            return
        }
        // No success: next to one there is the offer to take back the last "apply", which would look like taking back
        // the sorting.
        let number = answer.unanswered
        status = if number > 0 {
            .notice(String(localized: "沒有移動 app，\(number) 個沒得到回答。", bundle: .shown))
        } else if skipped > 0 {
            .notice(String(localized: "沒有適合自建類別的 app，\(skipped) 個照你的安排沒動。", bundle: .shown))
        } else {
            .notice(localized("沒有適合自建類別的 app。"))
        }
    }

    // MARK: What was moved

    /// What the last sorting did with this app, for as long as it is where that put it. Undoing the sorting takes
    /// the mark away, and redoing it brings the mark back.
    func sortedMove(of tileID: String) -> Sorted.Move? {
        sorted?.moves[tileID].flatMap { placement[tileID] == $0.to ? $0 : nil }
    }

    /// The category the app was in before the last sorting, if there still is one.
    func categoryBeforeSorting(of tileID: String) -> DockCategory? {
        sortedMove(of: tileID).flatMap { move in categories.first { $0.id == move.from } }
    }

    /// The app's name, and where it came from if the last sorting moved it.
    func title(of tile: DockTile) -> String {
        guard let origin = categoryBeforeSorting(of: tile.id) else { return tile.label }
        return String(localized: "\(tile.label)，從「\(origin.name)」移來", bundle: .shown)
    }

    /// Puts an app that the last sorting moved back in its place. It is placed by hand then, and stays.
    func moveBack(tileID: String) {
        guard let move = sortedMove(of: tileID), let origin = categoryBeforeSorting(of: tileID) else { return }
        let next = move.following.first { id in placement[id] == origin.id && tile(id).flatMap(group) == nil }
        self.move(tileID: tileID, to: origin.id, before: next)
    }

    /// The message to show. The one about what the last sorting moved stays as long as anything is marked, and gives
    /// way to any other.
    var message: Status? { status ?? sortedMessage }

    func closeMessage() {
        if status != nil { status = nil } else { sorted = nil }
    }

    private var sortedMessage: Status? {
        guard let sorted else { return nil }
        let marked = tiles.filter { sortedMove(of: $0.id) != nil }
        let count = marked.count
        let number = sorted.unanswered
        guard let first = marked.first else { return nil }
        if count == 1, let target = categories.first(where: { $0.id == placement[first.id] }) {
            return number > 0
                ? .notice(String(localized: "「\(first.label)」移到「\(target.name)」，\(number) 個沒得到回答。", bundle: .shown))
                : .success(String(localized: "「\(first.label)」移到「\(target.name)」。", bundle: .shown))
        }
        return number > 0
            ? .notice(String(localized: "\(count) 個 app 換了類別，已標圓點，\(number) 個沒得到回答。", bundle: .shown))
            : .success(String(localized: "\(count) 個 app 換了類別，已標圓點。", bundle: .shown))
    }

    /// What is asked about.
    private var sortingItems: [SortingQuestion.Item] {
        categories.flatMap { items(in: $0.id) }.compactMap { item in
            guard case .tile(let tile) = item, !arrangement.isPlacedByHand(tile) else { return nil }
            let facts = AppFacts(tile: tile)
            return SortingQuestion.Item(
                id: tile.id, name: tile.label, bundleIdentifier: facts.bundleIdentifier, declaredCategory: facts.declaredCategory
            )
        }
    }
}
