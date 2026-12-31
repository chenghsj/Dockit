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
}
