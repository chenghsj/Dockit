import DockitCore
import Foundation
import Testing
@testable import Dockit

/// Counts the steps, since those of one pass through the event loop are undone together.
private final class Steps: UndoManager {
    var names: [String] = []
    override func setActionName(_ name: String) {
        names.append(name)
        super.setActionName(name)
    }
}

/// A drag without a window: the places are worked out here, and the time only passes when told to.
@MainActor
private final class Desk {
    let fixture: Fixture
    let geometry = WorkspaceGeometry()
    let board: BoardDrag
    let undo = Steps()
    private var now = ContinuousClock.now
    private var start = CGPoint.zero
    var model: DockModel { fixture.model }

    init(_ apps: [(String, String)] = apps, installed: [(String, String)] = [],
         arrange: (DockModel) -> Void = { _ in }) async throws {
        fixture = try Fixture(apps, installed: installed)
        await fixture.model.loadInstalledApps()
        arrange(fixture.model)
        fixture.model.endRenaming()
        fixture.model.undoManager = undo
        board = BoardDrag(model: fixture.model, geometry: geometry)
        layOut()
    }

    func tearDown() { fixture.tearDown() }

    /// Empty categories in a row at the top, the cards below them with their apps in one line each,
    /// and the other apps on the right. The view does the same after every change.
    func layOut() {
        geometry.boardPane = CGRect(x: 0, y: 50, width: 900, height: 950)
        geometry.libraryPane = CGRect(x: 900, y: 0, width: 300, height: 1000)
        geometry.libraryList = CGRect(x: 900, y: 100, width: 300, height: 900)
        geometry.chips = [:]
        for (index, category) in model.emptyBoardCategories.enumerated() {
            geometry.chips[category.id] = CGRect(x: Double(index) * 90, y: 5, width: 80, height: 40)
        }
        (geometry.cards, geometry.cells, geometry.groups, geometry.libraryCells) = ([:], [:], [:], [:])
        for (index, category) in model.boardCategories.enumerated() {
            let card = CGRect(x: 0, y: Double(index) * 160, width: 900, height: 150)
            geometry.cards[category.id] = card
            var x = card.minX + 156
            func add(_ tile: DockTile) {
                geometry.cells[tile.id] = CGRect(x: x, y: card.minY + 42, width: 76, height: 90)
                x += 76
            }
            for item in model.items(in: category.id) {
                switch item {
                case .tile(let tile): add(tile)
                case .group(let group):
                    let tiles = model.tiles(in: group)
                    let box = CGRect(x: x, y: card.minY + 12, width: Double(max(tiles.count, 2)) * 76 + 20, height: 126)
                    geometry.groups[group.id] = box
                    x += 10
                    tiles.forEach(add)
                    x = box.maxX
                }
            }
        }
        for (index, tile) in model.library(matching: "").enumerated() {
            geometry.libraryCells[tile.id] = CGRect(x: Double(index) * 76, y: 0, width: 76, height: 90)
        }
    }

    // MARK: Places in the workspace

    func cell(_ id: String) throws -> CGRect { try #require(board.onBoard(geometry.cells[id])) }
    func card(_ id: String) throws -> CGRect { try #require(board.onBoard(geometry.cards[id])) }
    func box(_ id: String) throws -> CGRect { try #require(board.onBoard(geometry.groups[id])) }
    func chip(_ id: String) throws -> CGPoint { try #require(geometry.chips[id]).center }
    func other(_ id: String) throws -> CGPoint {
        try #require(geometry.libraryCells[id]).offsetBy(dx: geometry.libraryList.minX, dy: geometry.libraryList.minY).center
    }
    func icon(_ id: String) throws -> CGPoint { AppLabel.iconFrame(in: try cell(id)).center }
    /// Beside the icon, where nothing merges.
    func before(_ id: String) throws -> CGPoint { let cell = try cell(id); return CGPoint(x: cell.minX + 5, y: cell.midY) }
    func after(_ id: String) throws -> CGPoint { let cell = try cell(id); return CGPoint(x: cell.maxX - 5, y: cell.midY) }
    func title(ofGroup id: String) throws -> CGPoint { let box = try box(id); return CGPoint(x: box.minX + 20, y: box.minY + 10) }
    func title(ofCategory id: String) throws -> CGPoint { let card = try card(id); return CGPoint(x: card.minX + 40, y: card.minY + 20) }

    // MARK: The pointer

    func press(_ point: CGPoint, search: String = "") {
        start = point
        board.move(from: start, to: point, at: now, search: search)
        layOut()
    }

    func move(to point: CGPoint) {
        board.move(from: start, to: point, at: now)
        layOut()
    }

    func stay(_ time: Duration) {
        now += time
        board.wait(until: now)
        layOut()
    }

    /// Stops at `end` for long enough that the others make room, but not for a merge.
    func drag(_ point: CGPoint, to end: CGPoint) {
        press(point)
        move(to: end)
        stay(WorkspaceDrag.landingDelay)
    }

    /// Returns where the item slides to.
    @discardableResult
    func drop() -> CGPoint? {
        guard board.release() != nil else { return nil }
        layOut()
        let origin = board.landingOrigin
        board.finish()
        layOut()
        return origin
    }

    // MARK: The arrangement

    func ids(_ category: String) -> [String] { model.tiles(in: category).map(\.id) }
    func items(_ category: String) -> [String] { model.items(in: category).map(\.id) }
    var groups: [AppGroup] { model.settings.groups }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

private let safari = "com.apple.Safari", chrome = "com.google.Chrome", dia = "company.thebrowser.dia"
private let mail = "com.apple.mail", tv = "com.apple.TV", spotify = "com.spotify.client", notes = "com.apple.Notes"
private let apps = [(safari, "Safari"), (chrome, "Chrome"), (dia, "Dia"), (mail, "Mail"), (tv, "TV")]
private let millisecond = Duration.milliseconds(1)

/// What a drag on the board decides. `BoardDragTests` has the same drags go through the real view.
@MainActor @Suite struct BoardDragRulesTests {
    // MARK: Apps

    @Test func anAppMovesWithinItsCategoryOnceThePointerStays() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.press(try desk.icon(safari))
        desk.move(to: try desk.after(dia))
        desk.stay(WorkspaceDrag.landingDelay - millisecond)
        #expect(desk.ids("browser") == [safari, chrome, dia], "Passing over a place moves nothing")
        desk.stay(millisecond)
        #expect(desk.ids("browser") == [chrome, dia, safari])
        #expect(desk.undo.names.isEmpty, "Only a preview")
        let place = try desk.cell(safari)
        #expect(desk.drop() == place.origin)
        #expect(desk.ids("browser") == [chrome, dia, safari])
        #expect(desk.undo.names == ["移動 app"])
        #expect(desk.board.drag == nil)
        desk.undo.undo()
        #expect(desk.ids("browser") == [safari, chrome, dia])
    }

    @Test func anAppGoesInFrontOfTheOneWhoseLeftSideThePointerIsOn() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.drag(try desk.icon(dia), to: try desk.before(chrome))
        desk.drop()
        #expect(desk.ids("browser") == [safari, dia, chrome])
    }

    @Test func anAppDroppedBackWhereItWasIsNoStep() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        let start = try desk.icon(safari)
        desk.drag(start, to: try desk.after(dia))
        #expect(desk.ids("browser") == [chrome, dia, safari])
        desk.move(to: try desk.before(chrome))
        desk.stay(WorkspaceDrag.landingDelay)
        desk.drop()
        #expect(desk.ids("browser") == [safari, chrome, dia])
        #expect(desk.undo.names.isEmpty)
    }

    @Test func anAppMovesToAnotherCategoryAndIsPinnedThere() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.drag(try desk.icon(chrome), to: try desk.before(mail))
        #expect(desk.ids("communication") == [chrome, mail])
        #expect(desk.model.settings.assignments.isEmpty, "Nothing is saved during the drag")
        desk.drop()
        #expect(desk.ids("communication") == [chrome, mail])
        #expect(desk.ids("browser") == [safari, dia])
        #expect(desk.model.settings.assignments == [chrome: "communication"])
        #expect(desk.undo.names == ["移動 app"])
    }

    @Test func droppingAtOnceStillLandsWhereThePointerIs() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.press(try desk.icon(chrome))
        desk.move(to: try desk.after(mail))
        #expect(desk.ids("communication") == [mail])
        desk.drop()
        #expect(desk.ids("communication") == [mail, chrome])
    }

    @Test func theNameOfAnotherCategoryMeansItsEnd() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.drag(try desk.icon(mail), to: try desk.title(ofCategory: "browser"))
        #expect(desk.ids("browser") == [safari, chrome, dia, mail])
        // On the name of the category it is in already, it stays.
        desk.move(to: try desk.before(safari))
        desk.stay(WorkspaceDrag.landingDelay)
        desk.move(to: try desk.title(ofCategory: "browser"))
        desk.stay(WorkspaceDrag.landingDelay)
        #expect(desk.ids("browser") == [mail, safari, chrome, dia])
    }

    @Test func betweenPlacesTheLastPreviewStays() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.drag(try desk.icon(chrome), to: try desk.before(mail))
        // The gap between two cards.
        desk.move(to: CGPoint(x: 400, y: try desk.card("browser").maxY + 5))
        desk.stay(.seconds(1))
        desk.drop()
        #expect(desk.ids("communication") == [chrome, mail])
    }

    @Test func anEmptiedCategoryStaysOnTheBoardUntilTheAppIsDown() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        let ai = try desk.chip("ai")
        desk.drag(try desk.icon(mail), to: ai)
        #expect(desk.ids("ai") == [mail])
        #expect(desk.model.boardCategories.map(\.id) == ["browser", "communication", "entertainment"])
        let start = try #require(desk.board.release())
        #expect(desk.model.boardCategories.count == 3 && desk.board.isCurrent(start) && !desk.board.isHeld)
        // It slides to the target it was dropped on.
        #expect(desk.board.landingOrigin == CGPoint(x: ai.x - 38, y: ai.y - 20))
        desk.board.finish()
        #expect(desk.model.boardCategories.map(\.id) == ["browser", "ai", "entertainment"])
        #expect(desk.undo.names == ["移動 app"])
    }

    // MARK: In and out of the Dock

    @Test func anAppFromTheListJoinsTheDock() async throws {
        let desk = try await Desk(installed: [(notes, "Notes"), (spotify, "Spotify")])
        defer { desk.tearDown() }
        desk.model.select(safari)
        desk.drag(try desk.other(spotify), to: try desk.after(mail))
        #expect(desk.board.drag?.startedInDock == false)
        #expect(desk.model.library(matching: "").map(\.id) == [notes])
        #expect(desk.model.selection.isEmpty, "It is not one of the apps on the board")
        desk.drop()
        #expect(desk.ids("communication") == [mail, spotify])
        #expect(desk.model.settings.assignments == [spotify: "communication"])
    }

    @Test func onlyWhatTheSearchFoundCanBePickedUp() async throws {
        let desk = try await Desk(installed: [(notes, "Notes"), (spotify, "Spotify")])
        defer { desk.tearDown() }
        let place = try desk.other(notes)
        desk.press(place, search: "Spot")
        #expect(desk.board.drag == nil, "Its place is out of date")
        desk.press(CGPoint(x: place.x, y: place.y + 1), search: "Not")
        #expect(desk.board.drag?.appID == notes)
    }

    @Test func anAppDraggedToTheListLeavesTheDock() async throws {
        let desk = try await Desk(installed: [(chrome, "Chrome")])
        defer { desk.tearDown() }
        desk.drag(try desk.icon(chrome), to: CGPoint(x: 1100, y: 600))
        #expect(desk.board.drag?.startedInDock == true)
        #expect(desk.model.placement[chrome] == nil)
        let origin = desk.drop()
        #expect(origin == desk.geometry.libraryList.origin, "Its place in the list")
        #expect(desk.ids("browser") == [safari, dia])
        #expect(desk.model.library(matching: "").map(\.id) == [chrome])
        #expect(desk.undo.names == ["移動 app"])
        desk.undo.undo()
        #expect(desk.ids("browser") == [safari, chrome, dia])
    }

    @Test func anAppWhosePlaceInTheListIsOutOfViewDoesNotSlide() async throws {
        let desk = try await Desk(installed: [(chrome, "Chrome")])
        defer { desk.tearDown() }
        desk.drag(try desk.icon(chrome), to: CGPoint(x: 1100, y: 600))
        _ = desk.board.release()
        desk.geometry.libraryCells[chrome] = CGRect(x: 0, y: 2000, width: 76, height: 90)
        #expect(desk.board.landingOrigin == nil)
    }

    // MARK: Merging

    @Test func twoAppsMergeOnceThePointerHasStayedOnTheIcon() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        let place = try desk.cell(mail)
        desk.press(try desk.icon(chrome))
        desk.move(to: try desk.icon(mail))
        #expect(desk.board.drag?.hovered?.target == mail)
        desk.stay(WorkspaceDrag.mergeDelay - millisecond)
        #expect(desk.board.drag?.mergeTarget == nil)
        #expect(desk.ids("communication") == [mail], "The app under the pointer does not get out of the way")
        desk.stay(millisecond)
        #expect(desk.board.drag?.mergeTarget == mail)
        #expect(desk.groups.isEmpty, "Only marked until the drop")
        #expect(desk.drop() == place.origin, "Where the other app was")
        let group = try #require(desk.model.groups(in: "communication").first)
        #expect(desk.model.tiles(in: group).map(\.id) == [mail, chrome])
        #expect(desk.model.renaming == group.id)
        #expect(desk.undo.names == ["建立子群組"])
        desk.undo.undo()
        #expect(desk.groups.isEmpty && desk.ids("browser") == [safari, chrome, dia])
    }

    @Test func droppedOnAnIconTooSoonAnAppGoesToTheNearerSide() async throws {
        for (offset, expected) in [(-8.0, [chrome, mail]), (8.0, [mail, chrome])] {
            let desk = try await Desk()
            defer { desk.tearDown() }
            let icon = try desk.icon(mail)
            desk.press(try desk.icon(chrome))
            desk.move(to: CGPoint(x: icon.x + offset, y: icon.y))
            desk.stay(WorkspaceDrag.mergeDelay - millisecond)
            desk.drop()
            #expect(desk.ids("communication") == expected)
            #expect(desk.groups.isEmpty && desk.model.renaming == nil)
        }
    }

    @Test func leavingTheIconStartsTheWaitForAMergeAgain() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.press(try desk.icon(safari))
        desk.move(to: try desk.icon(mail))
        desk.stay(WorkspaceDrag.mergeDelay)
        #expect(desk.board.drag?.mergeTarget == mail)
        desk.move(to: try desk.icon(tv))
        #expect(desk.board.drag?.mergeTarget == nil && desk.board.drag?.hovered?.target == tv)
        desk.stay(WorkspaceDrag.mergeDelay - millisecond)
        desk.move(to: try desk.icon(mail))
        desk.stay(millisecond)
        #expect(desk.board.drag?.mergeTarget == nil)
        desk.drop()
        #expect(desk.groups.isEmpty)
    }

    // MARK: Groups

    @Test func anAppGoesIntoAGroupAtThePointer() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari, chrome]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        // Nothing merges with an app in a group, however long the pointer stays.
        desk.press(try desk.icon(dia))
        desk.move(to: try desk.icon(chrome).applying(.init(translationX: -8, y: 0)))
        desk.stay(WorkspaceDrag.mergeDelay)
        #expect(desk.board.drag?.mergeTarget == nil)
        #expect(desk.model.tiles(in: group).map(\.id) == [safari, dia, chrome])
        desk.drop()
        #expect(desk.model.tiles(in: group).map(\.id) == [safari, dia, chrome])
        #expect(desk.model.settings.grouped[dia] == group.id)
        // From another category onto its title: the end.
        desk.drag(try desk.icon(mail), to: try desk.title(ofGroup: group.id))
        desk.drop()
        #expect(desk.model.tiles(in: group).map(\.id) == [safari, dia, chrome, mail])
        #expect(desk.model.settings.assignments[mail] == "browser")
    }

    @Test func anAppMovesWithinItsGroup() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari, chrome, dia]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        desk.drag(try desk.icon(safari), to: try desk.icon(chrome))
        #expect(desk.model.tiles(in: group).map(\.id) == [chrome, safari, dia], "It takes the place of the other app")
        // Below the last app: the end.
        let box = try desk.box(group.id)
        desk.move(to: CGPoint(x: box.midX, y: box.maxY - 2))
        desk.stay(WorkspaceDrag.landingDelay)
        desk.drop()
        #expect(desk.model.tiles(in: group).map(\.id) == [chrome, dia, safari])
    }

    @Test func anAppLeavesItsGroup() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari, chrome]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        desk.drag(try desk.icon(safari), to: try desk.before(dia))
        desk.drop()
        #expect(desk.items("browser") == [group.id, safari, dia])
        #expect(desk.model.tiles(in: group).map(\.id) == [chrome])
        // The last one leaves too. The group stays until the drop, and is gone after it.
        desk.drag(try desk.icon(chrome), to: try desk.after(dia))
        #expect(desk.model.groups(in: "browser").map(\.id) == [group.id])
        desk.drop()
        #expect(desk.items("browser") == [safari, dia, chrome])
        #expect(desk.groups.isEmpty)
    }

    @Test func aGroupMovesAmongTheAppsOfItsCategory() async throws {
        let desk = try await Desk { $0.group(tileIDs: [dia]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        // It does not wait, and the middle of the app is what counts.
        desk.press(try desk.title(ofGroup: group.id))
        #expect(desk.board.drag?.appID == nil)
        desk.move(to: try desk.before(chrome))
        #expect(desk.items("browser") == [safari, group.id, chrome])
        desk.move(to: try desk.before(safari))
        let origin = desk.drop()
        #expect(origin == (try desk.box(group.id)).origin)
        #expect(desk.items("browser") == [group.id, safari, chrome])
        // Named after the apps, since the group itself is still in the same category.
        #expect(desk.undo.names == ["移動 app"])
    }

    @Test func aGroupMovesToOtherCategoriesWithItsApps() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari, chrome]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        desk.press(try desk.title(ofGroup: group.id))
        desk.move(to: try desk.before(mail))
        #expect(desk.items("communication") == [group.id, mail])
        // On the name of a category: the end.
        desk.move(to: try desk.title(ofCategory: "entertainment"))
        #expect(desk.items("entertainment") == [tv, group.id])
        desk.drop()
        #expect(desk.ids("entertainment") == [tv, safari, chrome])
        #expect(desk.model.settings.assignments == [safari: "entertainment", chrome: "entertainment"])
    }

    @Test func aGroupGoesToAnEmptyCategory() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari, chrome]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        let ai = try desk.chip("ai")
        desk.press(try desk.title(ofGroup: group.id))
        desk.move(to: ai)
        #expect(desk.drop()?.y == ai.y - 20)
        #expect(desk.model.groups(in: "ai").map(\.id) == [group.id])
        #expect(desk.ids("ai") == [safari, chrome])
        #expect(desk.undo.names == ["移動子群組"])
    }

    @Test func aGroupCannotLeaveTheDock() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari, chrome]) }
        defer { desk.tearDown() }
        let group = try #require(desk.groups.first)
        desk.press(try desk.title(ofGroup: group.id))
        desk.move(to: CGPoint(x: 1100, y: 600))
        desk.drop()
        #expect(desk.items("browser") == [group.id, dia])
        #expect(desk.undo.names.isEmpty)
    }

    // MARK: Categories

    @Test func aCategoryTakesThePlaceOfTheCardUnderThePointer() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        let second = try desk.card("communication").center
        desk.press(try desk.title(ofCategory: "browser"))
        desk.move(to: second)
        #expect(desk.model.boardCategories.map(\.id) == ["communication", "browser", "entertainment"])
        // Below the last card: the end.
        desk.move(to: CGPoint(x: 400, y: 900))
        #expect(desk.model.boardCategories.map(\.id) == ["communication", "entertainment", "browser"])
        desk.drop()
        #expect(desk.model.filledCategories.map(\.id) == ["communication", "entertainment", "browser"])
        #expect(desk.undo.names == ["移動類別"])
    }

    // MARK: Several apps

    @Test func selectedAppsFollowTheDraggedOneWhenItIsDropped() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.model.select(safari)
        desk.model.select(dia, .toggle)
        desk.drag(try desk.icon(dia), to: try desk.before(mail))
        #expect(desk.board.drag?.followers == [safari])
        #expect(desk.ids("communication") == [dia, mail], "The others wait for the drop")
        desk.drop()
        #expect(desk.ids("communication") == [safari, dia, mail], "In the order they had")
        #expect(desk.ids("browser") == [chrome])
        #expect(desk.model.settings.assignments == [safari: "communication", dia: "communication"])
        #expect(desk.model.selection == [safari, dia])
        #expect(desk.undo.names == ["移動 app"])
        desk.undo.undo()
        #expect(desk.ids("browser") == [safari, chrome, dia])
    }

    @Test func selectedAppsFollowIntoANewGroupAndOutOfTheDock() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.model.select(safari)
        desk.model.select(chrome, .toggle)
        desk.press(try desk.icon(safari))
        desk.move(to: try desk.icon(mail))
        desk.stay(WorkspaceDrag.mergeDelay)
        desk.drop()
        let group = try #require(desk.model.groups(in: "communication").first)
        #expect(desk.model.tiles(in: group).map(\.id) == [mail, safari, chrome])
        #expect(desk.undo.names == ["建立子群組"])

        desk.model.endRenaming()
        desk.drag(try desk.icon(chrome), to: CGPoint(x: 1100, y: 600))
        desk.drop()
        #expect(desk.model.tiles.map(\.id) == [dia, mail, tv])
    }

    @Test func aDraggedAppThatStaysLeavesTheOthersAlone() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.model.select(safari)
        desk.model.select(dia, .toggle)
        desk.press(try desk.icon(safari))
        desk.move(to: try desk.before(safari))
        desk.stay(.seconds(1))
        desk.drop()
        #expect(desk.ids("browser") == [safari, chrome, dia])
        #expect(desk.undo.names.isEmpty)
    }

    @Test func anotherAppBecomesTheSelectionAndGoesAlone() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.model.select(safari)
        desk.drag(try desk.icon(chrome), to: try desk.before(mail))
        #expect(desk.board.drag?.followers == [])
        desk.drop()
        #expect(desk.ids("browser") == [safari, dia])
        #expect(desk.model.selection == [chrome])
    }

    // MARK: The press and the end

    @Test func cancellingPutsTheArrangementBack() async throws {
        let desk = try await Desk { $0.group(tileIDs: [safari]) }
        defer { desk.tearDown() }
        let settings = desk.model.settings
        let start = try desk.icon(chrome)
        let end = try desk.before(mail)
        desk.drag(start, to: end)
        #expect(desk.ids("communication") == [chrome, mail])
        desk.board.cancel()
        desk.layOut()
        #expect(desk.board.drag == nil)
        #expect(desk.ids("browser") == [safari, chrome, dia] && desk.ids("communication") == [mail])
        #expect(desk.model.settings == settings && desk.undo.names.isEmpty)
        // Moving on with the button still down does not pick the app up again. A new press does.
        desk.move(to: end)
        #expect(desk.board.drag == nil && desk.drop() == nil)
        desk.drag(CGPoint(x: start.x + 1, y: start.y), to: end)
        desk.drop()
        #expect(desk.ids("communication") == [chrome, mail])
    }

    @Test func aDroppedItemCannotBeCancelled() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.drag(try desk.icon(chrome), to: try desk.before(mail))
        _ = desk.board.release()
        desk.board.cancel()
        #expect(desk.board.drag?.isSettling == true)
        #expect(desk.board.release() == nil)
        #expect(desk.ids("communication") == [chrome, mail])
    }

    @Test func aNewDragCanStartWhileTheLastOneSettles() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.drag(try desk.icon(mail), to: try desk.chip("ai"))
        let first = try #require(desk.board.release())
        desk.layOut()
        desk.press(try desk.icon(safari))
        #expect(!desk.board.isCurrent(first) && desk.board.isHeld)
        #expect(desk.board.drag?.appID == safari)
        #expect(!desk.model.boardCategories.contains { $0.id == "communication" }, "The first one is down")
        desk.move(to: try desk.after(dia))
        desk.stay(WorkspaceDrag.landingDelay)
        desk.drop()
        #expect(desk.ids("ai") == [mail] && desk.ids("browser") == [chrome, dia, safari])
        #expect(desk.undo.names == ["移動 app", "移動 app"])
    }

    @Test func nothingIsPickedUpBesideTheItemsOrUnderTheCommands() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        desk.model.select(safari)
        let card = try desk.card("entertainment")
        desk.press(CGPoint(x: card.maxX - 30, y: card.midY))
        #expect(desk.board.drag == nil)
        let icon = try desk.icon(tv)
        desk.geometry.selectionBar = CGRect(x: icon.x - 50, y: icon.y - 20, width: 100, height: 40)
        desk.press(icon)
        #expect(desk.board.drag == nil)
        #expect(desk.model.selection == [safari] && desk.model.dragOrigin == nil)
    }

    @Test func theItemFollowsThePointer() async throws {
        let desk = try await Desk()
        defer { desk.tearDown() }
        let cell = try desk.cell(safari)
        let icon = try desk.icon(safari)
        desk.press(icon)
        desk.move(to: CGPoint(x: icon.x + 30, y: icon.y + 7))
        #expect(desk.board.drag?.origin == CGPoint(x: cell.minX + 30, y: cell.minY + 7))
        #expect(desk.board.drag?.startFrame == cell)
    }
}
