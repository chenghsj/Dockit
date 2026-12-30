import Foundation
import Testing
@testable import DockitCore

private func tile(_ id: String) -> DockTile {
    DockTile.tiles(from: [["tile-type": "file-tile", "tile-data": [
        "file-label": id, "bundle-identifier": id,
        "file-data": ["_CFURLString": "file:///Applications/\(id).app/", "_CFURLStringType": 15],
    ] as [String: Any]]])[0]
}

private func arrangement(_ places: [(String, String)]) -> Arrangement {
    var settings = SorterSettings()
    for (id, category) in places { settings.assignments[tile(id).key] = category }
    return Arrangement(tiles: places.map { tile($0.0) }, settings: settings)
}

/// An arrangement by itself: no Dock, no files and no window.
@Suite struct ArrangementTests {
    private let four = arrangement([("a", "browser"), ("b", "browser"), ("c", "communication"), ("d", "communication")])

    @Test func anAppThatIsMovedStaysThere() {
        var changed = four
        changed.move(tile("a"), to: "communication", before: "d")
        #expect(changed.tiles(in: "communication").map(\.id) == ["c", "a", "d"])
        #expect(Arrangement(tiles: changed.tiles, settings: changed.settings) == changed, "What it says is all in the settings and the order")
        // A drag only shows it, until it ends.
        var dragged = four
        dragged.place(tile("a"), in: "communication", group: nil, before: "d")
        #expect(dragged.placement == changed.placement && dragged.settings.assignments == four.settings.assignments)
        dragged.pin(tile("a"))
        #expect(dragged == changed)
    }

    @Test func aGroupIsInOnePieceWhateverIsDoneToIt() {
        var changed = four
        let group = changed.addGroup([tile("b"), tile("c")], to: "browser")
        #expect(changed.items(in: "browser").map(\.id) == ["a", group.id] && changed.tiles(in: group).map(\.id) == ["b", "c"])
        changed.move(tile("a"), to: "browser", group: group.id, before: "c")
        #expect(changed.tiles(in: group).map(\.id) == ["b", "a", "c"])
        changed.move(group, to: "communication")
        #expect(changed.tiles(in: "communication").map(\.id) == ["d", "b", "a", "c"])
        #expect(changed.filledCategories.map(\.id) == ["communication"])
        #expect(Arrangement(tiles: changed.tiles, settings: changed.settings) == changed)
        // A second one gets a name of its own.
        let other = changed.addGroup([tile("d")], to: "communication")
        #expect(other.name != group.name)
        changed.deleteCategory("communication")
        #expect(changed.settings.groups.isEmpty && changed.tiles.count == 4 && changed.placement.count == 4)
    }

    @Test func emptyGroupsGoWhenAChangeSettles() {
        var changed = four
        let group = changed.addGroup([tile("a")], to: "browser")
        changed.heldGroups = [group.id]
        changed.remove("a")
        #expect(changed.groups(in: "browser").map(\.id) == [group.id])
        changed.settle()
        #expect(changed.settings.groups.isEmpty && changed.settings.grouped.isEmpty)
    }

    @Test func movesInTheDockItselfAreTakenOver() {
        var chosen = four
        // Waits here: "a" goes to the other category. In the Dock, "b" goes there, and "a" to its end.
        chosen.move(tile("a"), to: "development")
        let moves = four.moves(to: [["b"], ["c", "d", "a"]])
        #expect(moves.count == 1)
        var applied = four
        applied.adopt(moves)
        #expect(applied.settings.assignments["a"] == "communication")
        chosen.adopt(moves)
        #expect(chosen.settings.assignments["a"] == "development", "What was chosen here goes before it")
        // Where nothing is between two categories, there is no telling.
        var close = four
        close.settings.currentSpacer = .none
        #expect(close.moves(to: [["b"], ["c", "d", "a"]]).isEmpty && four.moves(to: [["b", "c", "d", "a"]]).isEmpty)
    }

    @Test func aGroupMovesAsOneAndAnAppLeavesIt() {
        var grouped = four
        let group = grouped.addGroup([tile("a"), tile("b")], to: "browser")
        grouped.move(tile("d"), to: "browser")
        var whole = grouped
        whole.adopt(grouped.moves(to: [["d"], ["c", "a", "b"]]))
        #expect(whole.settings.groups.first?.category == "communication" && whole.settings.grouped.count == 2)
        var split = grouped
        split.adopt(grouped.moves(to: [["d", "a"], ["c", "b"]]))
        #expect(split.settings.groups.first?.category == "browser" && split.settings.grouped == [tile("a").key: group.id])
    }

    @Test func choicesOfTimingStayAndTheRestFollowsTheDock() {
        let old = DockTiming(hides: false, delay: 0.2, showsIndicators: true, side: .bottom)
        var chosen = old
        chosen.delay = nil
        let new = DockTiming(hides: true, delay: 0.5, showsIndicators: true, side: .left)
        #expect(chosen.rebased(from: old, onto: new) == DockTiming(hides: true, delay: nil, showsIndicators: true, side: .left))
    }
}
