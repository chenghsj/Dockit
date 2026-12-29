import Testing
@testable import Dockit

@MainActor
struct WindowStateTests {
    @Test func settingsOpenOnThePageThatWasOpenLast() {
        let state = WindowState()
        #expect(!state.showsSettings)

        state.showsSettings = true
        #expect(state.page == .separators)

        state.page = .groups
        state.showsSettings = false
        #expect(state.page == .arrange)
        #expect(state.settingsPage == .groups)

        state.showsSettings = true
        #expect(state.page == .groups)
    }

    @Test func showingAnAppBringsTheBoardBack() {
        let state = WindowState()
        state.page = .dock
        state.show("com.example.app")
        #expect(state.page == .arrange)
        #expect(state.settingsPage == .dock)
    }

    @Test func aNewCategoryBringsTheBoardBack() {
        let state = WindowState()
        state.page = .general
        state.newCategory()
        #expect(state.page == .arrange)
        #expect(state.editing != nil)
    }
}
