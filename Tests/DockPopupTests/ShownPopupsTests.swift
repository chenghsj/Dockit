import CoreGraphics
import Foundation
import Testing
@testable import DockPopup

/// What Dockit and the groups' own apps find out about each other's popups.
@Suite struct ShownPopupsTests {
    /// The programs that run, by process.
    private let programs: [pid_t: String] = [
        1: "local.docksorter.app", 2: "local.docksorter.app.dev", 3: "local.docksorter.group.a",
        4: "local.docksorter.group.b", 5: "com.example.menu",
    ]

    /// A window as the system lists it. One without an `alpha` does not say how opaque it is.
    private func window(
        of process: pid_t, alpha: Double? = 1, level: Int = Int(CGWindowLevelForKey(.popUpMenuWindow))
    ) -> [CFString: Any] {
        var window: [CFString: Any] = [kCGWindowOwnerPID: process, kCGWindowLayer: level]
        if let alpha { window[kCGWindowAlpha] = alpha }
        return window
    }

    private func isShown(to asker: ShownPopups.Asker, by windows: [CFString: Any]..., own: pid_t) -> Bool {
        ShownPopups.isShown(to: asker, in: windows, own: own) { programs[$0] }
    }

    @Test func aClickLeavesTheGroupToEitherCopyOfDockit() {
        #expect(isShown(to: .group, by: window(of: 1), own: 3))
        #expect(isShown(to: .group, by: window(of: 2), own: 3), "The copy built for development")
        // Another group's popup is closed by its own app, on the same click.
        #expect(!isShown(to: .group, by: window(of: 4), window(of: 5), own: 3))
        #expect(!isShown(to: .group, own: 3))
    }

    @Test func dockitOpensNothingOverAPopupOfAnyOtherProgramOfItsOwn() {
        for other in [2, 3, 4] as [pid_t] { #expect(isShown(to: .dockit, by: window(of: 5), window(of: other), own: 1)) }
        #expect(isShown(to: .dockit, by: window(of: 1), own: 2))
        #expect(!isShown(to: .dockit, by: window(of: 1), window(of: 5), own: 1), "Its own does not count")
        #expect(!isShown(to: .dockit, by: window(of: 99), own: 1), "Nobody knows whose it is")
    }

    @Test func onlyAnOpenPopupCounts() {
        func isOpen(_ window: [CFString: Any]) -> Bool { isShown(to: .group, by: window, own: 3) }
        #expect(!isOpen(window(of: 1, level: 0)) && !isOpen(window(of: 1, level: 25)))
        #expect(isOpen(window(of: 1, alpha: nil)))
        // It is read back with less precision than it was set with.
        #expect(!isOpen(window(of: 1, alpha: Double(Float(ShownPopups.closingAlpha)))))
        #expect(!isOpen(window(of: 1, alpha: 0.95)) && isOpen(window(of: 1, alpha: 0.951)))
    }

    /// Finding out whose a window is takes a question to the system.
    @Test func onlyTheOwnersOfPopupsAreLookedUp() {
        var asked: [pid_t] = []
        let windows = [window(of: 1, level: 0), window(of: 3), window(of: 5), window(of: 4, alpha: 0.9), window(of: 2), window(of: 1)]
        let isShown = ShownPopups.isShown(to: .group, in: windows, own: 3) {
            asked.append($0)
            return programs[$0]
        }
        #expect(isShown && asked == [5, 2])
    }

    @Test func aPopupNeedsNoRoomForANameThatEitherCopyKeepsAway() {
        for copy in ShownPopups.dockit { #expect(!ShownPopups.leavesNameRoom { $0 == copy }) }
        #expect(ShownPopups.leavesNameRoom { _ in false })
    }

    @Test func groupsAreOpenUntilTheyCloseOrTheirAppsEnd() {
        var groups = ShownPopups.OpenGroups()
        func hears(_ word: ShownPopups.OpenGroups.Word, _ app: String) -> Bool { groups.hear(word, from: app) }
        #expect(hears(.opened, "a") && groups.all == ["a"])
        // From one group to the next, whichever of the two is heard of first.
        #expect(hears(.opened, "b") && hears(.closed, "a") && groups.all == ["b"])
        #expect(hears(.closed, "b") && hears(.opened, "a") && groups.all == ["a"])
        #expect(!hears(.ended, "com.example.menu") && groups.all == ["a"])
        #expect(hears(.ended, "a") && groups.all.isEmpty)
        #expect(!hears(.ended, "a"), "It has said that it closed, and ends later")
    }
}
