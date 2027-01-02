import Foundation
import Testing
@testable import DockitCore

/// What the Dock is written with, by what it will be and by what is open. No Dock and no window.
@Suite final class AppliedDockTests {
    private let storage = Storage(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    private let bare = ["app:a", "spacer:small-spacer-tile", "app:b"]
    private let gap = "spacer:small-spacer-tile"
    private let settings: SorterSettings = {
        var settings = SorterSettings()
        settings.look.spacer = .small
        settings.look.running = .overall
        for (id, category) in [("a", "browser"), ("b", "communication")] {
            settings.assignments[DockTile.tiles(from: [dockApp(id)])[0].key] = category
        }
        return settings
    }()

    init() throws { try FileManager.default.createDirectory(at: storage.directory, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: storage.directory) }

    /// A Dock that was arranged with these settings, and has the gap after the last app or not.
    private func applied(hides: Bool, hasGap: Bool = true, showsRecents: Bool = false, mayTidyEnd: Bool = true) -> AppliedDock {
        let small = DockItem.gaps(halves: 1).map(\.raw)
        let apps = [dockApp("a")] + small + [dockApp("b")] + (hasGap ? small : [])
        storage.saveArranged(DockLayout.signature(apps))
        var applied = AppliedDock(storage: storage, chosen: settings, mayTidyEnd: mayTidyEnd)
        applied.see(
            DockContents(apps: apps, timing: DockTiming(hides: hides), showsRecents: showsRecents), isOwn: true, written: settings
        )
        #expect(applied.isAsApplied == (!showsRecents && (hasGap || hides && mayTidyEnd)))
        return applied
    }

    private static let open: [[String?]?] = [nil, [], ["com.apple.finder", "a"], ["a", "c"], [nil]]

    @Test(arguments: [true, false], [true, false]) func theGapAtTheEndGoesByTheDockAsItWillBe(hides: Bool, willHide: Bool) {
        let applied = applied(hides: hides)
        let whole = bare + [gap]
        for open in Self.open {
            // Only a Dock that will hide can do without it, and only where no app is open that it would set apart.
            let isNeeded = open.map { $0.contains("c") || $0.contains(nil) }
            let expected = willHide && isNeeded == false ? bare : whole
            let timing = DockTiming(hides: willHide)
            #expect(applied.plan(for: applied.arrangement, timing: timing, openApps: open).signature == expected, "\(String(describing: open))")
            // A backup comes to the same as an arrangement.
            let apps = applied.plan(for: applied.arrangement, timing: timing, openApps: nil).apps
            let back = applied.apps(apps, arrangedWith: settings, timing: timing, openApps: open)
            #expect(DockLayout.signature(back) == expected, "\(String(describing: open))")
            // One of a Dock that was not arranged here is put back as it was.
            #expect(DockLayout.signature(applied.apps(apps, arrangedWith: nil, timing: timing, openApps: open)) == whole)
        }
    }

    @Test func aBackupThatDoesNotSayWhetherTheDockHidGoesByTheDockAsItIs() {
        for hides in [true, false] {
            let applied = applied(hides: hides)
            let apps = applied.plan(for: applied.arrangement, timing: applied.timing, openApps: nil).apps
            let back = DockLayout.signature(applied.apps(apps, arrangedWith: settings, timing: nil, openApps: []))
            #expect(back == bare + (hides ? [] : [gap]))
        }
    }

    @Test func aGapThatIsAwayStaysAwayWhereNothingTellsWhatIsOpen() {
        let applied = applied(hides: true, hasGap: false)
        func signature(_ hides: Bool, _ open: [String?]?) -> [String] {
            applied.plan(for: applied.arrangement, timing: DockTiming(hides: hides), openApps: open).signature
        }
        #expect(signature(true, nil) == bare && signature(true, ["c"]) == bare + [gap])
        #expect(signature(false, nil) == bare + [gap] && signature(false, []) == bare + [gap])
        #expect(applied.tidyPlan(hasExtras: nil).signature == bare && applied.tidyPlan(hasExtras: false).signature == bare)
        #expect(applied.tidyPlan(hasExtras: true).signature == bare + [gap])
    }

    @Test func itStaysWhereItCannotComeAndGo() {
        let untold = applied(hides: true, mayTidyEnd: false)
        #expect(untold.plan(for: untold.arrangement, timing: untold.timing, openApps: []).signature == bare + [gap])
        #expect(untold.tidyPlan(hasExtras: false).signature == bare + [gap])
        // With suggested and recent apps the Dock has its own line there, and no gap from here. One in a backup is left.
        let recents = applied(hides: true, showsRecents: true)
        #expect(recents.plan(for: recents.arrangement, timing: recents.timing, openApps: ["c"]).signature == bare)
        let apps = [dockApp("a")] + DockItem.gaps(halves: 1).map(\.raw)
        #expect(DockLayout.signature(recents.apps(apps, arrangedWith: settings, timing: nil, openApps: [])) == ["app:a", gap])
    }
}
