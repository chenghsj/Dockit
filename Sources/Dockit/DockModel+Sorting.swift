import DockitCore
import Foundation

// Sorting by an AI tool. It only moves apps between the categories there are, as one step to undo,
// and like every other change it waits for "apply".
extension DockModel {
    var canSort: Bool { sorting == nil && !isApplying && !tiles.isEmpty }

    /// Without a tool, by the rules of this app.
    func sort(with agent: SortingAgent?) {
        guard canSort else { return }
        guard let agent else { return sortByRules() }
        let asked = itemPlaces
        let items = categories.flatMap { items(in: $0.id) }.map { item in
            switch item {
            case .tile(let tile):
                let facts = AppFacts(tile: tile)
                return SortingRequest.Item(
                    id: tile.id, name: tile.label, bundleIdentifier: facts.bundleIdentifier, declaredCategory: facts.declaredCategory
                )
            case .group(let group):
                return SortingRequest.Item(id: group.id, name: group.name, members: tiles(in: group).map(\.label))
            }
        }
        let request = SortingRequest(items: items, categories: categories)
        sorting = agent
        status = nil
        sortingTask = Task {
            defer {
                sorting = nil
                sortingTask = nil
            }
            do {
                let answer = try await askAgent(agent, request)
                // A drag and an "apply" each have the arrangement to themselves.
                while dragOrigin != nil || isApplying { try await Task.sleep(for: .milliseconds(50)) }
                try Task.checkCancellation()
                adopt(answer, asked: asked, from: agent)
            } catch {
                guard !Task.isCancelled else { return }
                status = .failure(String(localized: "\(agent.name) 沒有分好類：\(error.localizedDescription)"))
            }
        }
    }

    /// Puts each app where the rules have it, whatever was chosen for it before. Groups stay as they are.
    private func sortByRules() {
        let loose = tiles.filter { group(of: $0) == nil }
        var rules = settings
        for tile in loose { rules.assignments[tile.key] = nil }
        let places = Dictionary(uniqueKeysWithValues: loose.map { ($0.id, rules.categoryID(for: $0)) })
        let count = places.filter { placement[$0.key] != $0.value }.count
        guard count > 0 else {
            status = .success(localized("已用內建的規則分類，沒有 app 需要換類別。"))
            return
        }
        recordUndo(localized("自動分類"))
        settings.assignments = rules.assignments
        placement.merge(places) { $1 }
        save()
        status = .success(String(localized: "已用內建的規則分類，\(count) 個 app 換了類別。"))
    }

    func cancelSorting() { sortingTask?.cancel() }

    /// The category of each app outside any group, and of each group.
    private var itemPlaces: [String: String] {
        Dictionary(uniqueKeysWithValues: categories.flatMap { category in items(in: category.id).map { ($0.id, category.id) } })
    }

    private func adopt(_ answer: [String: String], asked: [String: String], from agent: SortingAgent) {
        let places = itemPlaces
        let known = Set(categories.map(\.id))
        // What was moved by hand in the meantime stays where it was put.
        let moves = answer.filter { id, category in
            asked[id] != category && places[id] == asked[id] && known.contains(category)
        }
        var count = 0
        if !moves.isEmpty { recordUndo(String(localized: "用 \(agent.name) 分類")) }
        for (id, category) in moves {
            let group = settings.groups.firstIndex { $0.id == id }
            let members = group.map { tiles(in: settings.groups[$0]) } ?? tiles.filter { $0.id == id }
            if let group { settings.groups[group].category = category }
            for tile in members {
                settings.assignments[tile.key] = category
                placement[tile.id] = category
            }
            count += members.count
        }
        if !moves.isEmpty { save() }
        let unanswered = asked.keys.filter { answer[$0] == nil }.count
        status = if unanswered > 0 {
            .notice(String(localized: "\(agent.name) 只分了一部分：\(count) 個 app 換了類別，\(unanswered) 個沒有分到，留在原來的類別。"))
        } else if count > 0 {
            .success(String(localized: "\(agent.name) 分好類了，\(count) 個 app 換了類別。"))
        } else {
            .success(String(localized: "\(agent.name) 分好類了，沒有 app 需要換類別。"))
        }
    }
}
