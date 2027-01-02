import CoreGraphics
import DockPopup
import DockitCore
import Foundation
import Testing
@testable import Dockit

private func app(_ id: String) -> [String: Any] {
    DockItem.app(at: URL(filePath: "/Applications/\(id).app", directoryHint: .isDirectory), name: id, identifier: id).raw
}

private var gap: [String: Any] { DockItem.gaps(halves: 2)[0].raw }

private func measure(start: CGFloat = 300) -> DockMeasure {
    DockMeasure(start: start, length: 200, thickness: 60, places: [
        DockMeasure.Place(kind: .item(URL(filePath: "/Applications/a.app")), start: start + 8, length: 48),
    ])
}

/// Stands in for the system, with a Dock at the bottom that hides itself. Writes down what it is asked.
@MainActor
final class Standin: DockSystem {
    enum Question { case pointer, contents, places, shown, apps }

    // Places of the pointer: at the very edge, at the Dock and not at the edge, and elsewhere.
    static let atEdge = CGPoint(x: 500, y: 1), atDock = CGPoint(x: 500, y: 40), away = CGPoint(x: 500, y: 500)

    var asked: [Question] = []
    /// Something that happens just as this is asked, before the answer.
    var happens: [Question: () -> Void] = [:]
    var apps = [app("a")]
    var hides = true
    var delay = 0.0
    var showsRecents = false
    var answer = DockAnswer.places(measure())
    var open: [String?] = []
    var hasMinimizedWindows: Bool? = false
    var isOnScreen = true

    var now: TimeInterval = 100
    var place = Standin.away
    var pressedButtons = 0
    var isCommandDown = false
    var screen: CGRect? = CGRect(x: 0, y: 0, width: 1000, height: 800)
    var edge = DockEdge(side: .bottom, thickness: 89)
    var isMagnified = false
    var tileSize = 64.0
    var minimizesIntoApps = false
    var mayReadDock = true

    func count(_ question: Question) -> Int { asked.count { $0 == question } }

    private func ask(_ question: Question) {
        asked.append(question)
        happens[question]?()
    }

    var pointer: CGPoint {
        ask(.pointer)
        return place
    }
    func hasScreen(where isSo: (CGRect) -> Bool) -> Bool { screen.map(isSo) ?? false }
    var contents: DockContents? {
        ask(.contents)
        return DockContents(apps: apps, timing: DockTiming(hides: hides, delay: delay, duration: 0.2), showsRecents: showsRecents)
    }
    func places(side: DockEdge.Side, screen: CGRect) -> DockAnswer {
        ask(.places)
        return answer
    }
    var isShown: Bool {
        ask(.shown)
        return isOnScreen
    }
    var runningApps: [String?] {
        ask(.apps)
        return open
    }
}

/// When the watcher asks the system about the Dock, in which order, and what it makes of having no answer.
@MainActor @Suite struct DockWatcherTests {
    /// The Dock starts again now and then, and is looked up anew once the one that was known has ended.
    @Test func tellsWhetherAProcessIsStillThere() throws {
        #expect(DockWatcher.isRunning(ProcessInfo.processInfo.processIdentifier))
        #expect(DockWatcher.isRunning(1), "Another user's")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        #expect(!DockWatcher.isRunning(process.processIdentifier))
    }

    private let system = Standin()
    private let watcher: DockWatcher
    private let lines = DockNeeds(hasLines: true)

    init() { watcher = DockWatcher(system: system) }

    private func pace(_ scene: DockScene) -> DockPace { .after(scene, lines, covers: false, isAppActive: false) }
    private let always = DockPace(wait: 1 / 60, isFast: true)
    private let seldom = DockPace(wait: 1, isFast: false)

    /// Has the Dock come and rest at its place, with the pointer at the edge.
    private func arrive() {
        system.place = Standin.atEdge
        for _ in 0..<10 {
            _ = watcher.look(for: lines)
            system.now += 0.05
        }
    }

    // MARK: Before the Dock comes

    /// Set not to wait, it comes as soon as the pointer is at the edge, which is too late to get anything ready.
    @Test func aDockThatDoesNotWaitIsReadyForWhileThePointerIsOnItsWay() {
        system.isOnScreen = false
        system.place = CGPoint(x: 500, y: 200)
        // What it is set to is only known from the first look on.
        _ = watcher.look(for: lines)
        let coming = watcher.look(for: lines)
        #expect(watcher.isPointerComing && !watcher.isPointerNearDock)
        #expect(coming.slide.awaited != nil && !coming.isKept && coming.slide.shown == nil)
        system.place = Standin.away
        #expect(watcher.look(for: lines).slide.carried == nil && !watcher.isPointerComing)
        // One that waits is got ready for once the pointer is near it.
        system.delay = 0.2
        system.now += 1.1
        system.place = CGPoint(x: 500, y: 200)
        #expect(watcher.look(for: lines).slide.awaited == nil && !watcher.isPointerComing)
        system.place = Standin.atDock
        #expect(watcher.look(for: lines).slide.awaited != nil)
    }

    // MARK: Reading

    @Test func theFirstEdgeIsAsTheSystemSays() {
        let system = Standin()
        system.edge = DockEdge(side: .left, thickness: 50)
        #expect(DockWatcher(system: system).edge == system.edge && system.asked.isEmpty)
    }

    @Test func aDockWithoutAnAnswerIsAskedAgainRightAway() {
        system.hides = false
        system.answer = .silent
        watcher.refresh()
        #expect(watcher.geometry == nil && system.count(.places) == 1)
        watcher.refresh()
        #expect(watcher.geometry == nil && system.count(.places) == 2)
        system.answer = .places(measure())
        watcher.refresh()
        #expect(watcher.geometry?.items.count == 1)
        watcher.refresh()
        #expect(system.count(.places) == 3, "Once it has answered, not before the time has come")
        // As when it is started again.
        system.answer = .silent
        system.now += 1.1
        watcher.refresh()
        #expect(watcher.geometry == nil, "Where things were says nothing about where they will be")
    }

    @Test func withoutThePermissionOnlyAPlainDockIsWorkedOut() {
        system.hides = false
        system.answer = .notAllowed
        watcher.refresh()
        #expect(watcher.geometry?.items.map(\.url.path) == ["/Applications/a.app"])
        watcher.refresh()
        #expect(system.count(.places) == 1, "Not asked again before its time")
        let changes: [(Standin) -> Void] = [{ $0.edge.side = .left }, { $0.isMagnified = true }, { $0.showsRecents = true }]
        for change in changes {
            let system = Standin()
            (system.hides, system.answer) = (false, .notAllowed)
            change(system)
            let watcher = DockWatcher(system: system)
            watcher.refresh()
            watcher.refresh()
            #expect(watcher.geometry == nil && system.count(.places) == 1)
        }
    }

    @Test func aDockThatIsAwayIsAskedForItsPlacesAsThePointerComes() {
        watcher.refresh()
        watcher.refresh()
        #expect(watcher.geometry == nil && watcher.isHiding && watcher.arrangement == ["app:a"])
        #expect(system.count(.contents) == 1 && system.count(.places) == 0)
        system.place = Standin.atDock
        for _ in 0..<5 { watcher.refresh() }
        #expect(watcher.geometry != nil && system.count(.contents) == 2 && system.count(.places) == 1)
        // While what was read is new enough, not even the pointer is looked at.
        system.asked = []
        watcher.refresh()
        #expect(system.asked.isEmpty)
    }

    @Test func aGroupThatHoldsTheDockHasItsPlacesRead() {
        watcher.refresh()
        watcher.isHeld = { true }
        let scene = watcher.look(for: lines)
        #expect(watcher.geometry != nil && scene.slide.shown != nil && scene.isKept && scene.isAbout)
        watcher.isHeld = { false }
        system.now += 0.02
        let next = watcher.look(for: lines)
        #expect(!next.isKept && next.slide.shown == nil && next.slide.isLeaving)
    }

    @Test func aSizeThatIsDraggedIsReadCloselyUntilTheButtonIsLetGo() {
        system.hides = false
        system.place = Standin.atDock
        watcher.refresh()
        (system.pressedButtons, system.asked) = (1, [])
        watcher.pressed(isDown: true)
        // The Dock's own line takes the pointer far beyond the Dock.
        system.place = Standin.away
        for _ in 0..<3 {
            system.now += 0.06
            #expect(watcher.look(for: lines).isKept)
        }
        #expect(system.count(.places) == 3)
        system.pressedButtons = 0
        watcher.pressed(isDown: false)
        #expect(!watcher.isPointerAtDock)
        watcher.refresh()
        #expect(system.count(.places) == 4, "The new size is in its settings from now")
    }

    @Test func aButtonThatIsDownElsewhereIsNoneOfTheDocks() {
        system.hides = false
        watcher.refresh()
        (system.pressedButtons, system.asked) = (1, [])
        watcher.pressed(isDown: true)
        system.now += 0.06
        #expect(!watcher.look(for: lines).isKept)
        watcher.pressed(isDown: false)
        watcher.refresh()
        #expect(system.count(.contents) == 0)
    }

    @Test func placesThatCannotBeReadAgainStayWhileItemsGrow() {
        (system.hides, system.isMagnified, system.place) = (false, true, Standin.atDock)
        watcher.refresh()
        let before = watcher.geometry
        for answer in [DockAnswer.silent, .notAllowed] {
            system.answer = answer
            system.now += 0.01
            #expect(watcher.look(for: lines).isGrowing && watcher.geometry == before && before != nil)
        }
        system.answer = .places(measure(start: 310))
        #expect(watcher.look(for: lines).slide.shown?.bar.minX == 310)
        #expect(system.count(.contents) == 1 && system.count(.places) == 4, "Only the places are read again")
    }

    // MARK: Apps without a place

    @Test func openAppsAreCountedAgainWhenTheyMayBeOthers() {
        (system.hides, system.answer, system.apps) = (false, .notAllowed, [app("a"), gap])
        func width(after time: TimeInterval) -> CGFloat {
            system.now += time
            watcher.refresh()
            return watcher.geometry?.bar.width ?? 0
        }
        let none = width(after: 0)
        // The Finder and an app that is kept in the Dock have places. Two of the same count as two, and one that
        // has no identity counts as well.
        system.open = ["a", "com.apple.finder", "b", "b", nil]
        #expect(width(after: 1.1) == none && system.count(.apps) == 1, "Kept for a while")
        #expect(width(after: 4) == none + 3 * 68 && system.count(.apps) == 2)
        system.open = ["b"]
        watcher.appsChanged()
        #expect(width(after: 1.1) == none + 68 && system.count(.apps) == 3)
        system.apps = [app("b"), gap]
        #expect(width(after: 1.1) == none && system.count(.apps) == 4)
    }

    // MARK: Looking

    @Test func oneLookAsksInOrder() {
        system.place = Standin.atEdge
        _ = watcher.look(for: lines)
        // The pointer is asked for each time it counts, as it moves while the Dock is read.
        #expect(system.asked == [.pointer, .contents, .pointer, .places, .pointer, .pointer, .pointer, .pointer, .shown])
    }

    @Test func withNothingToDrawTheDockIsLeftAlone() {
        system.place = Standin.atEdge
        let scene = watcher.look(for: DockNeeds())
        #expect(scene.slide.places == nil && !system.asked.contains { $0 != .pointer })
    }

    @Test func aLookGoesByPlacesThatAreNewInIt() {
        system.hides = false
        #expect(watcher.look(for: lines).slide.shown?.bar.minX == 300)
        system.answer = .places(measure(start: 340))
        system.now += 1.1
        #expect(watcher.look(for: lines).slide.shown?.bar.minX == 340)
    }

    @Test func aDockThatIsCalledIsLookedForInTheSameLook() {
        (system.place, system.isOnScreen) = (Standin.atDock, false)
        func looks() -> Int {
            system.now += 0.02
            system.asked = []
            _ = watcher.look(for: lines)
            return system.count(.shown)
        }
        #expect(looks() == 1 && looks() == 0 && looks() == 0, "A pointer that only rests near the edge has not called it")
        system.place = Standin.atEdge
        #expect(looks() == 1)
    }

    /// The pointer is somewhere else by the time that its move is heard of.
    @Test func aMoveCountsWhereItWas() {
        (system.isMagnified, system.place) = (true, Standin.atDock)
        watcher.refresh()
        system.asked = []
        watcher.notePointer(at: Standin.away)
        #expect(system.asked.isEmpty && watcher.followingAge == 1)
        watcher.notePointer(at: Standin.atEdge)
        #expect(watcher.followingAge < 1, "The Dock was called, and its items may grow")

        let other = DockWatcher(system: system)
        other.refresh()
        system.place = Standin.atEdge
        other.notePointer(at: Standin.away)
        #expect(other.followingAge == 1)
        other.notePointer()
        #expect(other.followingAge < 1, "Without a place, where it is now")
    }

    // MARK: A Dock that comes by itself

    /// As while all windows are shown side by side, with the pointer far from the Dock all the time.
    @Test func aDockThatComesByItselfIsDrawnAtUntilItLeaves() {
        var away: CGFloat? = 70
        let watcher = DockWatcher(system: system, away: { _ in away })
        func look(_ place: CGFloat?) -> DockScene {
            away = place
            system.now += 1 / 60
            return watcher.look(for: lines)
        }
        system.isOnScreen = false
        #expect(pace(look(nil)) == seldom && system.count(.places) == 0)
        watcher.frontChanged()
        let stirred = look(70)
        #expect(pace(stirred) == always && stirred.slide.places == nil && !stirred.isKept)
        #expect(system.count(.places) == 1, "It is only followed once it has said how large it is")
        _ = look(70)
        system.isOnScreen = true
        let coming = look(40)
        #expect(coming.isKept && coming.slide.shown != nil && coming.slide.away > 0)
        for _ in 0..<60 { _ = look(0) }
        let resting = look(0)
        #expect(resting.isKept && resting.slide.shown != nil && resting.slide.away == 0)
        let leaving = look(20)
        #expect(!leaving.isKept && leaving.slide.shown == nil && leaving.slide.isLeaving && pace(leaving) == always)
        for _ in 0..<30 { _ = look(70) }
        let gone = look(nil)
        #expect(gone.slide.places == nil && pace(gone) == seldom)
    }

    /// The first time the Dock has to be asked how large it is, and may have arrived by the time that is known.
    @Test func aDockThatCameWhileItWasReadIsFoundAllTheSame() {
        let watcher = DockWatcher(system: system, away: { _ in 0 })
        _ = watcher.look(for: lines)
        system.happens[.places] = { [unowned system] in system.now += 0.5 }
        watcher.frontChanged()
        for _ in 0..<12 {
            #expect(pace(watcher.look(for: lines)) == always)
            system.happens = [:]
            system.now += 1 / 60
        }
        // Long after the change of the app in front, as nothing else tells of it.
        let scene = watcher.look(for: lines)
        #expect(scene.isKept && scene.slide.shown != nil)
    }

    @Test func anotherAppInFrontDoesNotBringTheDock() {
        let watcher = DockWatcher(system: system, away: { _ in 70 })
        _ = watcher.look(for: lines)
        for _ in 0..<3 {
            watcher.frontChanged()
            for _ in 0..<30 {
                system.now += 1 / 60
                #expect(watcher.look(for: lines).slide.places == nil)
            }
        }
        #expect(system.count(.places) == 1 && system.count(.shown) == 0, "Nothing is asked again for each")
        #expect(pace(watcher.look(for: lines)) == seldom)
    }

    // MARK: A pointer that moves during a look

    @Test func aPointerThatLeavesOnceTheLookHasItKeepsTheDockForThatLook() {
        arrive()
        // The window list is only asked for now and then once the Dock has arrived.
        system.now += 0.2
        system.happens[.shown] = { [unowned system] in system.place = Standin.away }
        let scene = watcher.look(for: lines)
        #expect(system.place == Standin.away && scene.slide.shown != nil && scene.isKept)
        #expect(pace(scene) == always, "Or nobody would see it go")
        system.now += 0.02
        let next = watcher.look(for: lines)
        #expect(!next.isKept && next.slide.isLeaving && pace(next) == always)
    }

    @Test func aPointerThatLeavesWhileTheDockIsReadHasLeft() {
        arrive()
        system.happens[.places] = { [unowned system] in system.place = Standin.away }
        // Looked at as often as ever, until the time comes to read it again.
        var scene = watcher.look(for: lines)
        for _ in 0..<100 where system.place != Standin.away {
            system.now += 0.05
            scene = watcher.look(for: lines)
        }
        #expect(system.place == Standin.away, "The Dock was read again")
        #expect(!scene.isKept && scene.slide.shown == nil && scene.slide.isLeaving && pace(scene) == always)
    }

    @Test func aDockThatWasNeverThereIsNotWaitedForOnceThePointerIsGone() {
        system.place = Standin.atDock
        system.happens[.contents] = { [unowned system] in system.place = Standin.away }
        let scene = watcher.look(for: lines)
        #expect(!scene.isKept && scene.slide.places == nil && system.count(.places) == 0 && pace(scene) == seldom)
    }

    @Test func aPointerThatComesWhileTheDockIsReadIsNotMissed() {
        system.happens[.contents] = { [unowned system] in system.place = Standin.atEdge }
        let scene = watcher.look(for: lines)
        #expect(scene.isKept && scene.isAbout && scene.slide.shown != nil && system.count(.places) == 1)
        #expect(pace(scene) == always)
    }

    @Test func thePlaceAtTheEdgeIsCountedFromTheTopOfTheScreen() {
        system.hides = false
        watcher.refresh()
        #expect(watcher.restingPlace == CGPoint(x: 302, y: 799))
        system.screen = nil
        #expect(watcher.restingPlace == nil)
    }

    @Test func aDockWithMinimizedWindowsIsNotStartedAgain() {
        let watcher = DockWatcher(system: system)
        #expect(watcher.mayStartAgain)
        for answer in [true, nil] {
            system.hasMinimizedWindows = answer
            #expect(!watcher.mayStartAgain)
        }
    }

    @Test func knowsOfAppsWithoutAPlaceWhileTheDockIsAway() {
        let watcher = DockWatcher(system: system)
        (system.apps, system.open) = ([app("a"), gap], ["a", "com.apple.finder"])
        #expect(watcher.hasExtras() == false)
        system.open.append("b")
        #expect(watcher.hasExtras() == false && system.count(.apps) == 1, "Kept until apps come or go")
        watcher.appsChanged()
        #expect(watcher.hasExtras() == true && system.count(.places) == 0)
        // Given a place in the Dock.
        system.apps.append(app("b"))
        #expect(watcher.hasExtras(isFresh: true) == false)
    }
}

/// The settings that say how the Dock looks and are never written.
@Suite struct DockSettingsReadTests {
    @Test func whatWasNeverSetIsAsTheDockHasIt() {
        let domain = "local.docksorter.tests.\(UUID().uuidString)"
        defer {
            // By the system's own tool, or the file comes back a moment later.
            let process = try? Process.run(URL(filePath: "/usr/bin/defaults"), arguments: ["delete", domain])
            process?.waitUntilExit()
            try? FileManager.default.removeItem(at: .libraryDirectory.appending(path: "Preferences/\(domain).plist"))
        }
        let preferences = DockPreferences(domain: domain)
        #expect(!preferences.isMagnified && preferences.tileSize == 64 && preferences.showsRecents)
        CFPreferencesSetAppValue("magnification" as CFString, kCFBooleanTrue, domain as CFString)
        CFPreferencesSetAppValue("tilesize" as CFString, 41.5 as CFNumber, domain as CFString)
        CFPreferencesSetAppValue("show-recents" as CFString, kCFBooleanFalse, domain as CFString)
        #expect(preferences.isMagnified && preferences.tileSize == 41.5 && !preferences.showsRecents)
    }
}
