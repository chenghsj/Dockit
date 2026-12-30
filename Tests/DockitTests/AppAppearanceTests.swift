import AppKit
import Testing
@testable import Dockit

@MainActor
struct AppAppearanceTests {
    @Test func theSystemsAppearanceIsFollowed() {
        let app = NSApplication.shared
        let before = app.appearance
        defer { app.appearance = before }

        app.appearance = NSAppearance(named: .aqua)
        let system = SystemAppearance()
        #expect(system.colorScheme == .light)

        app.appearance = NSAppearance(named: .darkAqua)
        #expect(system.colorScheme == .dark)

        app.appearance = NSAppearance(named: .aqua)
        #expect(system.colorScheme == .light)
    }
}
