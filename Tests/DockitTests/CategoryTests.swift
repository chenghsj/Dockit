import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.google.Chrome", "Chrome")]
private let music = DockCategory(id: "music", name: "Music", symbol: "music.note", color: .red)

@MainActor @Suite struct CategoryTests {
    @Test func findsAnotherCategoryWithTheSameName() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        #expect(model.category(named: " music ", besides: "ai")?.id == "music")
        #expect(model.category(named: "Music", besides: "music") == nil, "Not the one that has the name")
        #expect(model.category(named: "Musics", besides: "ai") == nil && model.category(named: " ", besides: "ai") == nil)
    }

    @Test func renamingOnTheCardSaysThatTheNameIsTaken() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        func rename(to name: String) throws {
            try model.startRenaming(#require(model.categories.first { $0.id == "browser" }))
            model.newName = name
            model.endRenaming()
        }
        try rename(to: "Music")
        #expect(model.categories.first { $0.id == "browser" }?.name == "Music", "It is allowed")
        #expect(model.status == .notice(String(localized: "另一個類別也叫「\("Music")」。", bundle: .shown)))
        try rename(to: "Web")
        #expect(model.status == nil)
    }

    @Test func knowsWhetherSortingAnewSplitsGroups() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        #expect(!model.resettingSplitsGroups)
        model.group(tileIDs: ["com.apple.Safari", "com.google.Chrome"])
        #expect(!model.resettingSplitsGroups, "The rules have both of them there")
        let group = try #require(model.settings.groups.first)
        model.move(group, to: "finance")
        #expect(model.resettingSplitsGroups)
        model.resetAssignments()
        #expect(model.settings.groups.isEmpty)
    }

    @Test func tellsWhichAppsGoBackAndWhere() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        #expect(model.returns.isEmpty)
        model.move(tileID: "com.google.Chrome", to: "music")
        model.move(tileID: "com.apple.mail", to: "browser")
        #expect(model.returns.map { "\($0.tile.label): \($0.from.id) > \($0.to.id)" }
            == ["Mail: browser > communication", "Chrome: music > browser"])
        let places = Dictionary(uniqueKeysWithValues: model.returns.map { ($0.id, $0.to.id) })
        model.resetAssignments()
        #expect(places.allSatisfy { model.placement[$0.key] == $0.value } && model.returns.isEmpty)
        #expect(model.categories.contains(music), "It is only empty")

        // Moved away and back: still a choice made by hand, but nothing would move.
        model.move(tileID: "com.apple.mail", to: "music")
        model.move(tileID: "com.apple.mail", to: "communication")
        #expect(!model.settings.assignments.isEmpty && model.returns.isEmpty)
    }

    @Test func bringsBackABuiltInCategoryWithItsApps() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        #expect(model.deletedDefaults.isEmpty)
        model.saveCategory(DockCategory(id: "browser", name: "Web", symbol: "star", color: .red))
        model.deleteCategory("browser")
        #expect(model.deletedDefaults.map(\.id) == ["browser"])
        #expect(model.placement["com.apple.Safari"] == "other")

        let browsers = try #require(model.deletedDefaults.first)
        model.restoreDefault(browsers)
        #expect(model.deletedDefaults.isEmpty)
        #expect(model.categories.first { $0.id == "browser" } == browsers, "As it was at first")
        #expect(model.categories.last?.id == "other")
        #expect(model.tiles(in: "browser").map(\.label) == ["Safari", "Chrome"])
        #expect(model.settings.assignments.isEmpty, "That is where the rules have them")
        #expect(model.status == .success(String(localized: "「\(browsers.name)」已加回，移入 \(2) 個 app。", bundle: .shown)))

        let categories = model.categories
        model.restoreDefault(browsers)
        #expect(model.categories == categories, "Not twice")
    }

    @Test func bringingBackACategoryLeavesWhatWasPlacedByHand() throws {
        let fixture = try Fixture(apps + [("company.thebrowser.browser", "Arc"), ("company.thebrowser.dia", "Dia")])
        defer { fixture.tearDown() }
        let model = fixture.model
        model.saveCategory(music)
        model.deleteCategory("browser")
        model.move(tileID: "com.apple.Safari", to: "music")
        model.group(tileIDs: ["com.google.Chrome", "company.thebrowser.browser"])
        let group = try #require(model.settings.groups.first)
        #expect(group.category == "other")

        try model.restoreDefault(#require(model.deletedDefaults.first))
        func check(_ model: DockModel) {
            #expect(model.placement["com.apple.Safari"] == "music")
            #expect(model.tiles(in: "browser").map(\.label) == ["Dia"])
            #expect(model.tiles(in: group).map(\.label) == ["Chrome", "Arc"])
        }
        check(model)
        // The rules are asked again at the next start.
        check(DockModel(preferences: fixture.preferences, storage: Storage(directory: fixture.directory), appFolders: [], wait: Fixture.noWait))
    }

    @Test func bringingBackACategoryIsOneStepToUndo() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.deleteCategory("browser")
        let undo = UndoManager()
        model.undoManager = undo
        let before = model.arrangement
        try model.restoreDefault(#require(model.deletedDefaults.first))
        let after = model.arrangement
        undo.undo()
        #expect(model.arrangement == before && model.deletedDefaults.count == 1)
        undo.redo()
        #expect(model.arrangement == after)
    }

    @Test func saysWhenTheCategoryThatIsBackSharesItsName() throws {
        let fixture = try Fixture(apps)
        defer { fixture.tearDown() }
        let model = fixture.model
        model.deleteCategory("finance")
        let finance = try #require(model.deletedDefaults.first)
        model.saveCategory(DockCategory(id: "own", name: finance.name, symbol: "star", color: .red))
        model.restoreDefault(finance)
        #expect(model.categories.count { $0.name == finance.name } == 2)
        #expect(model.status == .notice(
            String(localized: "「\(finance.name)」已加回。", bundle: .shown) + " "
                + String(localized: "另一個類別也叫「\(finance.name)」。", bundle: .shown)
        ))
    }
}
