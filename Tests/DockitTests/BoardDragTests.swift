import AppKit
import DockitCore
import SwiftUI
import Testing
@testable import Dockit

/// Drives the board with mouse events in a window outside the visible screen area.
@MainActor
private final class Board {
    let fixture: Fixture
    let state = WindowState()
    var geometry: WorkspaceGeometry { state.geometry }
    let window: NSWindow
    var model: DockModel { fixture.model }

    init(_ apps: [(String, String)], installed: [(String, String)] = [], height: CGFloat = 600) async throws {
        fixture = try Fixture(apps, installed: installed)
        await fixture.model.loadInstalledApps()
        let view = Workspace(model: fixture.model, state: state)
        window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1217, height: height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.background(.background))
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(300))
    }

    func tearDown() {
        window.close()
        fixture.tearDown()
    }

    func ids(_ category: String) -> [String] { model.tiles(in: category).map(\.id) }

    enum Place { case card(String), group(String), cell(String), chip(String), library(String) }

    /// Where something is in the window, from its top left.
    func frame(_ place: Place) throws -> CGRect {
        let (frame, offset) = switch place {
        case .card(let id): (geometry.cards[id], geometry.boardOffset)
        case .group(let id): (geometry.groups[id], geometry.boardOffset)
        case .cell(let id): (geometry.cells[id], geometry.boardOffset)
        case .chip(let id): (geometry.chips[id], CGSize.zero)
        case .library(let id): (geometry.libraryCells[id], geometry.libraryOffset)
        }
        return try #require(frame).offsetBy(dx: offset.width, dy: offset.height)
    }

    /// `point` is measured from the window's top left.
    func send(_ type: NSEvent.EventType, _ point: CGPoint) async throws {
        let height = window.frame.height
        window.sendEvent(try #require(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: point.x, y: height - point.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1
        )))
        try await Task.sleep(for: .milliseconds(12))
    }

    func press(_ start: CGPoint, dragTo end: CGPoint) async throws {
        try await send(.leftMouseDown, start)
        for step in 1...10 {
            let part = Double(step) / 10
            try await send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * part,
                                                      y: start.y + (end.y - start.y) * part))
        }
        // Repeat in place after the others have moved, to catch items swapping back and forth.
        try await Task.sleep(for: .milliseconds(300))
        for _ in 0..<3 { try await send(.leftMouseDragged, end) }
    }

    /// Stays where the pointer is, long enough for two apps to merge.
    func hold() async throws {
        try await Task.sleep(for: WorkspaceDrag.mergeDelay + .milliseconds(150))
    }

    /// Goes straight there, without stopping on the way or at the end.
    func sweep(_ start: CGPoint, to end: CGPoint) async throws {
        try await send(.leftMouseDown, start)
        for step in 1...6 {
            let part = Double(step) / 6
            try await send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * part,
                                                      y: start.y + (end.y - start.y) * part))
        }
    }

    func icon(_ id: String) throws -> CGPoint { AppLabel.iconFrame(in: try frame(.cell(id))).center }

    func click(_ point: CGPoint) async throws {
        try await send(.leftMouseDown, point)
        try await send(.leftMouseUp, point)
        try await Task.sleep(for: .milliseconds(100))
    }

    func release(_ point: CGPoint) async throws {
        try await send(.leftMouseUp, point)
        try await Task.sleep(for: .milliseconds(500))
    }

    func snapshot(_ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["DOCKIT_SNAPSHOTS"],
              let view = window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
    var title: CGPoint { CGPoint(x: minX + 40, y: minY + 16) }
    var header: CGPoint { CGPoint(x: minX + 60, y: minY + 26) }
}

private let apps = [
    ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome"), ("company.thebrowser.dia", "Dia"),
    ("com.apple.mail", "Mail"), ("com.apple.TV", "TV"),
]

@MainActor @Suite(.serialized) struct BoardDragTests {
    @Test func appPreviewsInAnotherCategoryBeforeItIsDropped() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let from = try board.frame(.cell("com.google.Chrome")).center
        let mail = try board.frame(.cell("com.apple.mail"))
        let to = CGPoint(x: mail.minX + 10, y: mail.midY)
        try await board.press(from, dragTo: to)
        try board.snapshot("app")
        #expect(board.ids("communication") == ["com.google.Chrome", "com.apple.mail"])
        #expect(board.model.settings.assignments.isEmpty, "Nothing is saved during the drag")
        try await board.release(to)
        #expect(board.ids("communication") == ["com.google.Chrome", "com.apple.mail"])
        #expect(board.model.settings.assignments == ["com.google.Chrome": "communication"])
    }

    @Test func appMovesWithinItsCategoryToTheEnd() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        // Right on the icon would merge them.
        let last = try board.frame(.cell("company.thebrowser.dia"))
        let to = CGPoint(x: last.maxX - 6, y: last.midY)
        try await board.press(try board.frame(.cell("com.apple.Safari")).center, dragTo: to)
        try await board.release(to)
        #expect(board.ids("browser") == ["com.google.Chrome", "company.thebrowser.dia", "com.apple.Safari"])
    }

    @Test func onlyAppMovesToAnEmptyCategoryAndUndoes() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let undo = UndoManager()
        board.model.undoManager = undo
        let to = try board.frame(.chip("ai")).center
        try await board.press(try board.frame(.cell("com.apple.mail")).center, dragTo: to)
        #expect(board.model.boardCategories.map(\.id) == ["browser", "communication", "entertainment"])
        try await board.release(to)
        #expect(board.model.boardCategories.map(\.id) == ["browser", "ai", "entertainment"])
        undo.undo()
        #expect(board.model.boardCategories.map(\.id) == ["browser", "communication", "entertainment"])
        #expect(!undo.canUndo, "A drag is a single step")
    }

    @Test func headerMovesTheWholeCategoryToTheEnd() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let to = try board.frame(.card("entertainment")).center
        try await board.press(try board.frame(.card("browser")).header, dragTo: to)
        try board.snapshot("category")
        #expect(board.model.boardCategories.map(\.id) == ["communication", "entertainment", "browser"])
        try await board.release(to)
        #expect(board.model.filledCategories.map(\.id) == ["communication", "entertainment", "browser"])
    }

    @Test func appFromTheListJoinsTheDock() async throws {
        let board = try await Board(apps, installed: [("com.spotify.client", "Spotify"), ("com.apple.Notes", "Notes")])
        defer { board.tearDown() }
        let mail = try board.frame(.cell("com.apple.mail"))
        let to = CGPoint(x: mail.maxX + 40, y: mail.midY)
        try await board.press(try board.frame(.library("com.spotify.client")).center, dragTo: to)
        try board.snapshot("add")
        #expect(board.model.library(matching: "").map(\.label) == ["Notes"])
        try await board.release(to)
        #expect(board.ids("communication") == ["com.apple.mail", "com.spotify.client"])
    }

    @Test func appDraggedToTheListLeavesTheDock() async throws {
        let board = try await Board(apps, installed: [("com.apple.Notes", "Notes"), ("com.google.Chrome", "Chrome")])
        defer { board.tearDown() }
        let to = CGPoint(x: board.geometry.libraryPane.midX, y: 400)
        try await board.press(try board.frame(.cell("com.google.Chrome")).center, dragTo: to)
        try board.snapshot("remove")
        try await board.release(to)
        #expect(board.ids("browser") == ["com.apple.Safari", "company.thebrowser.dia"])
        #expect(board.model.library(matching: "").map(\.label) == ["Chrome", "Notes"])
    }

    @Test func escapePutsEverythingBack() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let mail = try board.frame(.cell("com.apple.mail"))
        let to = CGPoint(x: mail.minX + 8, y: mail.midY)
        try await board.press(try board.frame(.cell("com.google.Chrome")).center, dragTo: to)
        #expect(board.ids("browser").count == 2)
        NSApplication.shared.sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: board.window.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        )))
        #expect(board.ids("browser").count == 3)
        // Moving on with the button still down must not pick the app up again.
        try await board.send(.leftMouseDragged, to)
        try await board.release(to)
        #expect(board.ids("browser") == ["com.apple.Safari", "com.google.Chrome", "company.thebrowser.dia"])
        #expect(board.model.settings.assignments.isEmpty)
    }

    @Test func draggingNearTheBottomScrolls() async throws {
        // The empty categories above the list take some of the height and do not scroll.
        let board = try await Board(apps, height: 400)
        defer { board.tearDown() }
        let from = try board.frame(.cell("com.google.Chrome")).center
        try await board.press(from, dragTo: CGPoint(x: from.x, y: 390))
        try await Task.sleep(for: .milliseconds(400))
        #expect((board.geometry.boardScrollView?.documentVisibleRect.minY ?? 0) > 20)
        try await board.release(CGPoint(x: from.x, y: 390))
    }

    @Test func mergeOnAnIconMakesAGroupToName() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let undo = UndoManager()
        board.model.undoManager = undo
        let to = try board.icon("com.apple.mail")
        try await board.press(try board.icon("com.google.Chrome"), dragTo: to)
        try await board.hold()
        try board.snapshot("merge")
        #expect(board.model.settings.groups.isEmpty, "Only marked until the drop")
        try await board.release(to)
        try board.snapshot("merged")
        let group = try #require(board.model.groups(in: "communication").first)
        #expect(board.model.tiles(in: group).map(\.id) == ["com.apple.mail", "com.google.Chrome"])
        #expect(board.model.renaming == group.id)

        // A click in the name keeps editing, and one elsewhere ends it.
        let box = try board.frame(.group(group.id))
        try await board.click(CGPoint(x: box.minX + 60, y: box.minY + 17))
        #expect(board.model.renaming == group.id)
        try await board.click(CGPoint(x: box.midX, y: 580))
        #expect(board.model.renaming == nil)
        undo.undo()
        #expect(board.ids("browser").count == 3 && board.model.settings == SorterSettings())
        #expect(!undo.canUndo, "One step")
    }

    @Test func droppingOnAnIconAtOnceOnlyMovesTheApp() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        // The left half of the icon: in front of it.
        let mail = try board.icon("com.apple.mail")
        let to = CGPoint(x: mail.x - 8, y: mail.y)
        try await board.sweep(try board.icon("com.google.Chrome"), to: to)
        try await board.release(to)
        #expect(board.model.settings.groups.isEmpty)
        #expect(board.ids("communication") == ["com.google.Chrome", "com.apple.mail"])
        #expect(board.model.renaming == nil)
    }

    @Test func clickSelectsAndAClickElsewhereDeselects() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        try await board.click(try board.icon("com.google.Chrome"))
        #expect(board.model.selection == ["com.google.Chrome"])
        board.model.select("com.apple.mail", .extend)
        #expect(board.model.selection == ["com.google.Chrome", "company.thebrowser.dia", "com.apple.mail"])
        board.model.select("company.thebrowser.dia", .toggle)
        #expect(board.model.selectedTiles.map(\.id) == ["com.google.Chrome", "com.apple.mail"])
        let card = try board.frame(.card("entertainment"))
        try await board.click(CGPoint(x: card.maxX - 30, y: card.midY))
        #expect(board.model.selection.isEmpty)
    }

    @Test func selectedAppsGoAlongWithTheDraggedOne() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let undo = UndoManager()
        board.model.undoManager = undo
        board.model.select("com.apple.Safari")
        board.model.select("company.thebrowser.dia", .toggle)
        try await Task.sleep(for: .milliseconds(300))
        try board.snapshot("selected")
        // In front of Mail, by the app that came second.
        let mail = try board.frame(.cell("com.apple.mail"))
        let to = CGPoint(x: mail.minX + 8, y: mail.midY)
        try await board.press(try board.icon("company.thebrowser.dia"), dragTo: to)
        try board.snapshot("several")
        #expect(board.ids("communication") == ["company.thebrowser.dia", "com.apple.mail"], "The others wait for the drop")
        try await board.release(to)
        #expect(board.ids("communication") == ["com.apple.Safari", "company.thebrowser.dia", "com.apple.mail"])
        #expect(board.ids("browser") == ["com.google.Chrome"])
        #expect(board.model.settings.assignments["com.apple.Safari"] == "communication")
        #expect(board.model.selection == ["com.apple.Safari", "company.thebrowser.dia"])
        undo.undo()
        #expect(board.ids("browser") == ["com.apple.Safari", "com.google.Chrome", "company.thebrowser.dia"])
        #expect(!undo.canUndo, "One step")
    }

    @Test func draggingAnotherAppLeavesTheSelectedOnesBehind() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        board.model.select("com.apple.Safari")
        let mail = try board.frame(.cell("com.apple.mail"))
        let to = CGPoint(x: mail.minX + 8, y: mail.midY)
        try await board.press(try board.icon("com.google.Chrome"), dragTo: to)
        try await board.release(to)
        #expect(board.ids("browser") == ["com.apple.Safari", "company.thebrowser.dia"])
        #expect(board.model.selection == ["com.google.Chrome"])
    }

    @Test func keysActOnTheSelection() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        func press(_ code: UInt16, _ keys: NSEvent.ModifierFlags = []) throws {
            NSApplication.shared.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: keys, timestamp: 0, windowNumber: board.window.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
            )))
        }
        try press(51)
        #expect(board.ids("browser").count == 3, "Nothing selected, nothing removed")
        try await board.click(try board.icon("com.apple.Safari"))
        try press(124)
        #expect(board.model.selection == ["com.google.Chrome"])
        try press(125)
        #expect(board.model.selection == ["com.apple.mail"], "The category below has one app only")
        try press(126)
        #expect(board.model.selection == ["com.apple.Safari"])
        try press(0, .command)
        #expect(board.model.selection.count == 3, "Its whole category")
        try press(53)
        #expect(board.model.selection.isEmpty)
        try await board.click(try board.icon("com.google.Chrome"))
        try press(51)
        #expect(board.ids("browser") == ["com.apple.Safari", "company.thebrowser.dia"])
    }

    @Test func foldersComeLastOnTheBoard() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        board.model.toggleCollapsed("browser")
        try await Task.sleep(for: .milliseconds(400))
        try board.snapshot("folders")
        #expect(board.model.boardCategories.map(\.id) == ["communication", "entertainment", "browser"])
        #expect(try board.frame(.card("browser")).minY > board.frame(.card("entertainment")).maxY)
        // A folder has no place among the others, so it has no neighbour to trade places with.
        #expect(board.model.neighbour(of: "browser", offset: -1) == nil)
        #expect(board.model.neighbour(of: "communication", offset: 1) == "entertainment")
    }

    @Test func mergeGroupTakesAppsInAndLetsThemOut() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        board.model.createGroup(with: "com.apple.Safari")
        board.model.endRenaming()
        try await Task.sleep(for: .milliseconds(400))
        let group = try #require(board.model.groups(in: "browser").first)
        let safari = try board.frame(.cell("com.apple.Safari"))
        let to = CGPoint(x: safari.minX + 8, y: safari.midY)
        try await board.press(try board.icon("com.google.Chrome"), dragTo: to)
        try board.snapshot("into-group")
        try await board.release(to)
        #expect(board.model.tiles(in: group).map(\.id) == ["com.google.Chrome", "com.apple.Safari"])

        let dia = try board.frame(.cell("company.thebrowser.dia"))
        let out = CGPoint(x: dia.minX + 5, y: dia.midY)
        try await board.press(try board.icon("com.apple.Safari"), dragTo: out)
        try await board.release(out)
        #expect(board.model.looseTiles(in: "browser").map(\.id) == ["com.apple.Safari", "company.thebrowser.dia"])
        #expect(board.model.tiles(in: group).map(\.id) == ["com.google.Chrome"])
    }

    @Test func mergeGroupGoesBetweenApps() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let model = board.model
        model.createGroup(with: "company.thebrowser.dia")
        model.endRenaming()
        try await Task.sleep(for: .milliseconds(400))
        let group = try #require(model.groups(in: "browser").first)
        #expect(model.items(in: "browser").map(\.id) == ["com.apple.Safari", "com.google.Chrome", group.id])
        // Up to the left half of the second app: between the two.
        let chrome = try board.frame(.cell("com.google.Chrome"))
        let between = CGPoint(x: chrome.minX + 6, y: chrome.midY)
        try await board.press(try board.frame(.group(group.id)).title, dragTo: between)
        try await board.release(between)
        #expect(model.items(in: "browser").map(\.id) == ["com.apple.Safari", group.id, "com.google.Chrome"])
        try await Task.sleep(for: .milliseconds(400))
        try board.snapshot("group-between")
        // An app from after the group to the end of the apps before it: the right side of the last of them.
        let safari = try board.frame(.cell("com.apple.Safari"))
        let after = CGPoint(x: safari.maxX - 6, y: safari.midY)
        try await board.press(try board.icon("com.google.Chrome"), dragTo: after)
        try await board.release(after)
        #expect(model.items(in: "browser").map(\.id) == ["com.apple.Safari", "com.google.Chrome", group.id])
        // And the group to the very front.
        let front = CGPoint(x: safari.minX + 4, y: safari.midY)
        try await Task.sleep(for: .milliseconds(400))
        try await board.press(try board.frame(.group(group.id)).title, dragTo: front)
        try await board.release(front)
        #expect(model.items(in: "browser").map(\.id) == [group.id, "com.apple.Safari", "com.google.Chrome"])
    }

    @Test func mergeGroupMovesAsAWhole() async throws {
        let board = try await Board(apps)
        defer { board.tearDown() }
        let model = board.model
        model.createGroup(with: "com.apple.Safari")
        model.createGroup(with: "com.google.Chrome")
        model.endRenaming()
        try await Task.sleep(for: .milliseconds(400))
        let groups = model.groups(in: "browser")
        #expect(groups.map(\.name) == ["子群組", "子群組 2"])
        // Past the middle of the other group, which is beside it.
        let second = try board.frame(.group(groups[1].id))
        let past = CGPoint(x: second.maxX - 20, y: second.maxY - 10)
        try await board.press(try board.frame(.group(groups[0].id)).title, dragTo: past)
        try board.snapshot("group")
        try await board.release(past)
        #expect(model.groups(in: "browser").map(\.id) == [groups[1].id, groups[0].id])
        // To another category, then to an empty one.
        let to = try board.frame(.card("communication")).center
        try await board.press(try board.frame(.group(groups[0].id)).title, dragTo: to)
        try await board.release(to)
        // Before or after the app there, depending on where the pointer came from.
        #expect(Set(model.tiles(in: "communication").map(\.id)) == ["com.apple.mail", "com.apple.Safari"])
        #expect(model.settings.assignments["com.apple.Safari"] == "communication")
        var chip = try board.frame(.chip("ai")).center
        try await board.press(try board.frame(.group(groups[1].id)).title, dragTo: chip)
        // A category on the way grows to hold the group, which moves what is below it. Follow it, as the eye does.
        chip = try board.frame(.chip("ai")).center
        for _ in 0..<3 { try await board.send(.leftMouseDragged, chip) }
        try await board.release(chip)
        #expect(model.groups(in: "ai").map(\.name) == ["子群組 2"])
        #expect(board.ids("ai") == ["com.google.Chrome"])
    }

    @Test func gapsBetweenCardsKeepTheLastPosition() {
        let slots = (0..<4).map { CGRect(x: Double($0 % 2) * 110, y: Double($0 / 2) * 110, width: 100, height: 100) }
        #expect(WorkspaceDrag.slot(at: CGPoint(x: 120, y: 10), in: slots) == 1)
        #expect(WorkspaceDrag.slot(at: CGPoint(x: 105, y: 10), in: slots) == nil)
        #expect(WorkspaceDrag.slot(at: CGPoint(x: 150, y: 400), in: slots) == 3)
    }
}
