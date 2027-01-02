import AppKit
import DockPopup
import DockitCore
import os

/// Knows where the Dock's items are and whether the Dock is on the screen. Needs no permission.
@MainActor
final class DockWatcher {
    private let system: any DockSystem
    private(set) var geometry: DockGeometry?
    private(set) var edge: DockEdge
    private var hides = false
    /// The Dock's setting for how long it takes to slide in or out.
    private(set) var slideTime = DockTiming.systemDuration
    private var readAt: TimeInterval = -1
    /// The same for `refreshArrangement`.
    private var arrangementReadAt: TimeInterval = -1
    /// Whether the places were left out when the settings were last read, as the Dock was away.
    private var lacksPlaces = false
    /// Whether the Dock is on the screen, going by what was seen of it so far.
    private var presence = DockPresence()
    /// The Dock's setting for how long the pointer waits at the screen's edge before the Dock comes.
    private var callTime = DockTiming.systemDelay
    /// When the pointer was last found at the edge of a screen where it calls the Dock.
    private var calledAt = -Double.infinity
    /// Whether the Dock is kept on the screen with the pointer elsewhere, for an open group. Asked of whoever keeps it.
    var isHeld: () -> Bool = { false }
    /// Whether the Dock is out with nobody keeping it, as while all windows are shown side by side.
    private var alone = DockAlone()
    /// When something last happened that may be followed by the Dock coming out by itself.
    private var stirredAt = -Double.infinity
    /// Whether items grow under the pointer, so that their places change as it moves.
    private(set) var isMagnified = false
    /// Whether a gap sets running apps apart at the end of the Dock, as last read.
    private var endsWithGap = false
    /// Whether the Dock shows suggested and recent apps, which it has a line of its own in front of.
    private(set) var showsRecents = false
    /// How much of its place each folder's picture takes along the Dock, by the folder's path: for those the
    /// Dock shows as a folder, with the folder's own icon. See `DockGeometry.bulges`.
    private var folderShares: [String: CGFloat] = [:]

    /// What is in the Dock and in which order, as last read. Changes when its user moves something in it.
    private(set) var arrangement: [String] = []
    /// Running apps that have no place of their own in the Dock. Asking about every running app takes long,
    /// so the answer is kept until apps come or go.
    private var extras: (count: Int, kept: [String], at: TimeInterval)?
    private var appObservers: [any NSObjectProtocol] = []
    /// Whether the button that is down went down at the Dock.
    private var pressBeganAtDock = false
    private var pressMonitor: Any?
    /// How far the Dock reaches in from the screen's edge, by its own word. Its settings only get a new size
    /// once the button is let go, and keep a size that a full Dock cannot grow to.
    private var reach: CGFloat?
    /// Tells where the Dock is while it slides, by the Dock's own word.
    let follower = DockFollower()
    /// How far the Dock is from its place by its own word, for what is seen so much later. Nil while it is not followed.
    private let away: (_ ahead: TimeInterval) -> CGFloat?
    /// Whether items were growing under the pointer at the last look, and when that was: see `hasNews`.
    private var growth: (isOn: Bool, lookedAt: TimeInterval) = (false, -Double.infinity)
    /// How often the items were found moved since `since`, for the log.
    private var moves: (since: TimeInterval, count: Int) = (0, 0)
    private static let log = Logger(subsystem: "local.docksorter.app", category: "lines")

    /// `away` stands in for the follower in tests.
    init(system: any DockSystem, away: ((_ ahead: TimeInterval) -> CGFloat?)? = nil) {
        self.system = system
        self.away = away ?? { [follower] in follower.away(ahead: $0) }
        edge = system.edge
    }

    /// Goes by the real Dock, and hears of apps that come and go and of the pointer's button.
    convenience init() {
        self.init(system: RealDock())
        let center = NSWorkspace.shared.notificationCenter
        appObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
            center.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.appsChanged() }
            }
        }
        Self.afterLaunch { [weak self] in self?.watchPresses() }
    }

    private func watchPresses() {
        pressMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            let isDown = event.type == .leftMouseDown
            MainActor.assumeIsolated { self?.pressed(isDown: isDown) }
        }
    }

    /// Apps have come or gone.
    func appsChanged() { extras = nil }

    /// The pointer's button went down or was let go, wherever the pointer is.
    func pressed(isDown: Bool) {
        // What was dragged may have changed the Dock's size, which is in its settings from now.
        if pressBeganAtDock { readAt = -1 }
        pressBeganAtDock = isDown && isPointerNearDock
    }

    /// Runs `start` once the app has started. Everything that watches the pointer has to wait for that: from before,
    /// it keeps the app from hearing that it comes to the front or leaves it, and its window stays behind others.
    static func afterLaunch(_ start: @escaping @MainActor () -> Void) {
        guard !NSRunningApplication.current.isFinishedLaunching else { return start() }
        // Comes once, so there is no need to stop listening.
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { start() }
        }
    }

    private static var dock: pid_t?
    private static var dockSoughtAt: TimeInterval = -1

    /// The Dock's process. Looked up again only once it has ended, as when the Dock starts again.
    static var dockPID: pid_t? {
        if let dock, isRunning(dock) { return dock }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - dockSoughtAt > 0.25 else { return nil }
        dockSoughtAt = now
        dock = NSRunningApplication.runningApplications(withBundleIdentifier: DockPreferences.systemDomain)
            .first { !$0.isTerminated }?.processIdentifier
        return dock
    }

    /// Whether a process is there, asked of the system's core. `NSRunningApplication.isTerminated` reads all that
    /// is known of the app each time, and this is asked several times for each look at the Dock.
    nonisolated static func isRunning(_ process: pid_t) -> Bool { kill(process, 0) == 0 || errno == EPERM }

    /// Whether the places of a Dock like this can be worked out from its settings, which is only close:
    /// a plain Dock at the bottom. Any other only says them itself, with the permission under Accessibility.
    private static func isWorkedOut(side: DockEdge.Side, isMagnified: Bool, showsRecents: Bool) -> Bool {
        side == .bottom && !isMagnified && !showsRecents
    }

    /// What cannot be drawn at the Dock for want of the permission under Accessibility.
    enum Lack {
        /// Anything: where the items are is not known.
        case places
        /// What is to be seen when the Dock comes by itself, as while all windows are shown side by side. Only the
        /// Dock tells that it does. Once the pointer calls it, all is there.
        case alone
    }

    static func lack(isAllowed: Bool, side: DockEdge.Side, isMagnified: Bool, showsRecents: Bool, hides: Bool) -> Lack? {
        if isAllowed { return nil }
        guard isWorkedOut(side: side, isMagnified: isMagnified, showsRecents: showsRecents) else { return .places }
        return hides ? .alone : nil
    }

    /// The same for the Dock as it is now.
    static var lack: Lack? {
        let preferences = DockPreferences()
        return lack(
            isAllowed: Permissions.shared.mayReadDock, side: DockEdge.current.side, isMagnified: preferences.isMagnified,
            showsRecents: preferences.showsRecents, hides: preferences.hides
        )
    }

    /// How old the places may be: they change with every move of the pointer over a Dock that magnifies.
    /// Not while it is away: nothing grows under a pointer that only rests near the screen's edge.
    var followingAge: TimeInterval { isMagnified && isPointerNearDock && isAbout ? 0.04 : 1 }

    /// Whether the Dock is on the screen or may be coming: it does not hide, it is there or kept there,
    /// or the pointer has called it at the screen's edge and it has not had the time to come yet.
    private var isAbout: Bool { !hides || presence.isThere || isCalled }

    /// Whether an open group keeps the Dock on the screen, it came by itself, or the pointer has called it at
    /// the screen's edge and it has not had the time to come yet.
    private var isCalled: Bool { isHeld() || alone.isOut || now - calledAt < callTime + 1 }

    /// Whether the Dock may be about to come out by itself or to leave again, or is on the screen and it has
    /// yet to be seen why.
    private var isStirred: Bool { hides && (now - stirredAt < 0.3 || alone.isUnexplained) }

    /// Another app has come to the front, or what shows all windows side by side, which brings the Dock.
    func frontChanged() { stirredAt = now }

    /// Whether anything keeps the Dock on the screen: the pointer, an open group or the system itself.
    private var isKept: Bool { isPointerAtDock || isHeld() || alone.isOut }

    /// Whether nobody is at the Dock or about to be, as of now and not of the last look.
    var isLeftAlone: Bool { !isKept && !isStirred && system.pressedButtons == 0 }

    var now: TimeInterval { system.now }

    var isPointerNearDock: Bool { isPointerNearDock(within: 3) }

    /// Whether the pointer may be at the edge before it is next heard of, of a Dock that comes as soon as it is
    /// there. This app hears of the pointer some twenty times a second, in which it can go this far, and what
    /// slides with the Dock has to be ready by then. A Dock that waits leaves the time for it.
    var isPointerComing: Bool { hides && callTime < 0.1 && isPointerNearDock(within: 150) }

    private func isPointerNearDock(within distance: CGFloat) -> Bool {
        var edge = edge
        // Items that grow under the pointer reach further than the Dock says.
        if let reach { edge.thickness = isMagnified ? max(edge.thickness, reach) : reach }
        let pointer = system.pointer
        // The Dock stays until the pointer is a little beyond it.
        return system.hasScreen { edge.band(of: $0).insetBy(dx: -distance, dy: -distance).contains(pointer) }
    }

    /// Whether the pointer keeps the Dock on the screen: it is at the Dock, or its button went down there and
    /// is still down. The Dock stays for as long, wherever the pointer goes. Dragging the Dock's own line
    /// to make it larger takes the pointer far beyond the Dock.
    var isPointerAtDock: Bool {
        isPointerNearDock || pressBeganAtDock && system.pressedButtons & 1 != 0
    }

    /// Whether the pointer is at the very edge of the screen that the Dock comes from, which is what calls it.
    var isPointerAtEdge: Bool {
        guard let screen = system.screen else { return false }
        return isAtEdge(system.pointer, of: screen)
    }

    private func isAtEdge(_ pointer: CGPoint, of screen: CGRect) -> Bool {
        DockAxes(side: edge.side, screen: screen).inwards(pointer) <= 2
    }

    /// Takes note of a pointer that is at the edge where it calls the Dock, on any screen: the Dock goes
    /// to the screen it is called on. To be told of every place the pointer is found at while it is near the Dock.
    /// Without a place, it is looked where the pointer is now.
    func notePointer(at pointer: CGPoint? = nil) {
        let pointer = pointer ?? system.pointer
        let isCalling = system.hasScreen { $0.insetBy(dx: -1, dy: -1).contains(pointer) && isAtEdge(pointer, of: $0) }
        if isCalling { calledAt = now }
    }

    /// Has the Dock followed for the next moments, if it may be about to slide or is sliding in this scene.
    /// Only a Dock that has said how large it is can be followed, which takes the permission under Accessibility.
    func follow(_ scene: DockScene) {
        guard scene.slide.isToFollow || alone.isOut || isStirred, hides, let reach, let dock = Self.dockPID,
              let screen = system.screen else { return }
        follower.attend(DockFollower.Way(
            dock: dock, side: edge.side, thickness: reach - DockGeometry.barMargin, screen: screen.size, isMagnified: isMagnified
        ))
    }

    /// How far the Dock is from its place, in points, by its own word: 0 once it has arrived. `ahead` is for
    /// what is seen that much later than the Dock. Nil while it is not followed, when only the time tells.
    private func followedAway(ahead: TimeInterval = 0) -> CGFloat? {
        hides ? away(ahead) : nil
    }

    /// Takes note of whether the Dock is out by itself, which only a Dock that has said how large it is can tell.
    private func noteAlone() {
        guard hides, let reach else { return alone = DockAlone() }
        let length = DockFollower.Way.length(thickness: reach - DockGeometry.barMargin)
        alone.note(away: followedAway(), length: length, isKept: isPointerAtDock || isHeld(), at: now)
    }

    /// Whether items are growing under the pointer now, and the places of all of them change as it moves.
    /// Not while the Dock is away: nothing grows under a pointer that only rests near the screen's edge.
    private var isGrowing: Bool { isMagnified && isPointerNearDock && isAbout }

    /// Whether a look would tell anything new.
    ///
    /// It does not while items grow under the pointer and the Dock has not moved them since. The Dock moves them
    /// some sixty to eighty times a second. It is asked twice as often as the screen is drawn whether the one
    /// under the pointer has moved, which is a single question, and everything is read and drawn only when it
    /// has. The pointer's own moves are no help: this app hears of about twenty of them a second. Asked a thousand
    /// times a second, what is drawn here was still a frame behind the Dock for one frame in five or so, which
    /// is why nothing is drawn right next to an item that has grown: see `DockGeometry.cover`.
    var hasNews: Bool {
        guard growth.isOn else { return true }
        let now = now
        let hasMoved = hasGrowthMoved
        if hasMoved { moves.count += 1 }
        if now - moves.since > 1 {
            if moves.count > 0 { Self.log.info("growth moved=\(self.moves.count)") }
            moves = (now, 0)
        }
        // Now and then all the same, for the pointer leaving and the like.
        return hasMoved || now - growth.lookedAt > 1 / 30
    }

    /// Whether the Dock has moved the item under the pointer since its places were last read.
    private var hasGrowthMoved: Bool {
        guard let screen = system.screen else { return false }
        let along = DockAxes(side: edge.side, screen: screen).along(system.pointer)
        return DockMeasure.hasMoved(at: along, side: edge.side, screen: screen)
    }

    /// Only the places again, for a Dock whose items grow under the pointer: they are other ones with every
    /// move of it. The Dock gives them in under a thousandth of a second, which is far less than reading all
    /// the rest takes, so this can be asked as often as the screen is drawn.
    private func remeasure() {
        guard geometry != nil, let screen = system.screen,
              case .places(let measure) = system.places(side: edge.side, screen: screen) else { return }
        reach = measure.barReach
        geometry = DockGeometry(measure: measure, side: edge.side, endsWithGap: endsWithGap, screen: screen, folderShare: folderShare)
    }

    /// Reads the Dock's items again, unless that was just done.
    func refresh(maxAge: TimeInterval = 1) {
        // Places that were left out are read as soon as the pointer comes to the Dock. Its settings are not
        // read for that any more often: while this app is in front, this is asked many times a second.
        guard readAt < 0 || now - readAt > maxAge || lacksPlaces && needsPlaces else { return }
        readAt = now
        lacksPlaces = false
        edge = system.edge
        geometry = nil
        guard let contents = system.contents, let screen = system.screen else { return }
        arrangement = DockLayout.signature(contents.apps)
        showsRecents = contents.showsRecents
        hides = contents.timing?.hides ?? false
        slideTime = contents.timing?.duration ?? DockTiming.systemDuration
        callTime = contents.timing?.delay ?? DockTiming.systemDelay
        isMagnified = system.isMagnified
        // A Dock that is away needs no places.
        guard !hides || needsPlaces else {
            lacksPlaces = true
            return
        }
        // The Dock's own word is right at any size and on any side, also while items grow under the pointer.
        endsWithGap = contents.entries.last?.isGap == true && extras(contents) > 0
        folderShares = Self.folderShares(of: contents.others, known: folderShares)
        switch system.places(side: edge.side, screen: screen) {
        case .places(let measure):
            reach = measure.barReach
            geometry = DockGeometry(measure: measure, side: edge.side, endsWithGap: endsWithGap, screen: screen, folderShare: folderShare)
            return
        case .silent:
            // With the permission, the Dock gives no answer while it starts or while something is dragged in it.
            // Its places are then not known, and asked for again right away: a guess would put lines where
            // nothing is.
            readAt = -1
            return
        case .notAllowed: reach = nil
        }
        // Without it the places are worked out, which is only close, and only done for a plain Dock at the bottom.
        // Recent apps add items that are not in the settings. Clicking still works there.
        guard Self.isWorkedOut(side: edge.side, isMagnified: isMagnified, showsRecents: showsRecents) else { return }
        geometry = DockGeometry(contents: contents, extras: extras(contents), tileSize: system.tileSize, screen: screen)
    }

    /// Reads only what the Dock is made of, for while nothing is drawn at it and `look` reads nothing.
    func refreshArrangement() {
        guard now - max(readAt, arrangementReadAt) > 1 else { return }
        arrangementReadAt = now
        if let contents = system.contents { arrangement = DockLayout.signature(contents.apps) }
    }

    /// Whether the places of a Dock that hides are wanted now. Also before it first comes by itself: it can only
    /// be followed once it has said how large it is.
    private var needsPlaces: Bool { isKept || isPointerComing || reach == nil && isStirred }

    private func folderShare(_ url: URL) -> CGFloat? { folderShares[url.standardizedFileURL.path] }

    /// The shares of the folders among `others`, which is what the Dock has after its apps. A folder that is
    /// shown as a pile of what is in it has no picture of its own. `known` has those worked out before: an
    /// icon is drawn to tell, which is not for every time the Dock is read.
    static func folderShares(of others: [[String: Any]], known: [String: CGFloat] = [:]) -> [String: CGFloat] {
        var shares: [String: CGFloat] = [:]
        for other in others {
            let item = DockItem(other)
            guard item.kind == .folder, let path = item.address?.standardizedFileURL.path else { continue }
            shares[path] = known[path] ?? DockGeometry.pictureShare(of: NSWorkspace.shared.icon(forFile: path))
        }
        return shares
    }

    /// Whether apps are open that have no place of their own in the Dock, also while that is away. `isFresh` asks
    /// again about everything, for right before the Dock is changed. Nil while the Dock cannot be read.
    func hasExtras(isFresh: Bool = false) -> Bool? {
        if isFresh { extras = nil }
        if let extras, now - extras.at < 5 { return extras.count > 0 }
        return system.contents.map { extras($0) > 0 }
    }

    /// The apps that are open and show in the Dock, by identifier.
    var openApps: [String?] { system.runningApps }

    /// Whether the Dock can start again without harm, for when nobody asked for it: that brings all minimized windows
    /// back onto the screen.
    var mayStartAgain: Bool { system.hasMinimizedWindows == false }

    /// Whether the gap after the last app may come and go by itself, each time with a start of the Dock. Windows
    /// that are minimized into their app's icon are nowhere to be seen in the Dock, so not where they are.
    var mayTidyEnd: Bool { system.mayReadDock && !system.minimizesIntoApps }

    var mayReadDock: Bool { system.mayReadDock }
    var isCommandDown: Bool { system.isCommandDown }
    /// Whether the Dock is on the screen, whatever brought it there, asked of the system itself.
    var isOnScreen: Bool { system.isShown }

    private func extras(_ contents: DockContents) -> Int {
        let identifiers = contents.bundleIdentifiers
        // An app can also leave the Dock or come to it while it runs, which nothing tells. So not kept for long.
        if let extras, extras.kept == identifiers, now - extras.at < 5 { return extras.count }
        let count = contents.extras(among: system.runningApps)
        extras = (count, identifiers, now)
        return count
    }

    /// What is known of the Dock now, for `presence`. Takes note of the pointer first, as whether the Dock
    /// has been called is part of it.
    private func sight() -> DockPresence.Sight {
        notePointer()
        // Once for both that go by it: the pointer may have moved on by the second time.
        let isKept = isKept
        return DockPresence.Sight(
            time: now, hides: hides, isKept: isKept, isCalled: isCalled, isExpected: isKept || isPointerComing, geometry: geometry,
            slideTime: slideTime
        ) { [self] in
            (system.isShown, now)
        }
    }

    /// One look at the Dock, for all that is drawn at it. It is only asked for what is needed.
    ///
    /// The order matters. The pointer comes first: whether it has called the Dock is part of all that follows.
    /// Whether the Dock is on the screen comes last, so that it goes by the newest places.
    func look(for needs: DockNeeds) -> DockScene {
        let start = now
        var isGrowing = false
        if needs.any {
            notePointer()
            noteAlone()
            isGrowing = self.isGrowing
            let wasStirred = isStirred
            // Closely while a button is down at the Dock: its size may be changing under the pointer.
            let isDragging = system.pressedButtons != 0 && isPointerAtDock
            refresh(maxAge: isDragging || needs.followsItems ? 0.05 : 1)
            // The first time, reading it can take longer than the Dock takes to come. It is looked for from here on then.
            if wasStirred, now - start > 0.05 { stirredAt = now }
            // Items that grow under the pointer are somewhere else with every move of it.
            if isGrowing { remeasure() }
        }
        growth = (isGrowing, start)
        let slide = presence.look(
            at: start, sight(),
            // What is drawn here is seen a little later than the Dock at the place it gives.
            followed: { followedAway(ahead: 0.015) },
            pointer: system.pointer, isPointerAtEdge: isPointerAtEdge, isNeeded: needs.any
        )
        return DockScene(
            time: start, edge: edge, slide: slide, hides: hides, isMagnified: isMagnified, isGrowing: isGrowing,
            showsRecents: showsRecents, arrangement: arrangement, isAbout: isAbout,
            isStirred: isStirred, isAlone: alone.isOut, isUnexplained: alone.isUnexplained, isCalled: isCalled
        )
    }

    /// Where things are, once the Dock has finished sliding in. Nil while it is away or moving.
    func settledGeometry() -> DockGeometry? {
        presence.settled(sight())
    }

    var isHiding: Bool { hides }

    /// A place at the Dock's edge of the screen without an item under it, in the coordinates of `CGEvent`.
    var restingPlace: CGPoint? {
        guard let place = geometry?.restingPlace, let screen = system.screen else { return nil }
        return CGPoint(x: place.x, y: screen.maxY - place.y)
    }
}
