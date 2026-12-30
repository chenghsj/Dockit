import AppKit
import DockPopup
import DockitCore

/// Knows where the Dock's items are and whether the Dock is on the screen. Needs no permission.
@MainActor
final class DockWatcher {
    private let preferences = DockPreferences()
    private(set) var geometry: DockGeometry?
    private(set) var edge = DockEdge.current
    private var hides = false
    /// The Dock's setting for how long it takes to slide in or out.
    private(set) var slideTime = DockTiming.systemDuration
    private var readAt: TimeInterval = -1
    /// Whether the places were left out when the settings were last read, as the Dock was away.
    private var lacksPlaces = false
    /// Whether the Dock is on the screen, going by what was seen of it so far.
    private var presence = DockPresence()
    /// The Dock's setting for how long the pointer waits at the screen's edge before the Dock comes.
    private var callTime = DockTiming.systemDelay
    /// When the pointer was last found at the edge of a screen where it calls the Dock.
    private var calledAt = -Double.infinity
    /// Set while the Dock is kept on the screen with the pointer elsewhere, for an open group.
    var isHeld = false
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

    init() {
        let center = NSWorkspace.shared.notificationCenter
        appObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
            center.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.extras = nil }
            }
        }
        Self.afterLaunch { [weak self] in self?.watchPresses() }
    }

    private func watchPresses() {
        pressMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                // What was dragged may have changed the Dock's size, which is in its settings from now.
                if self.pressBeganAtDock { self.readAt = -1 }
                self.pressBeganAtDock = event.type == .leftMouseDown && self.isPointerNearDock
            }
        }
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

    private static var dock: NSRunningApplication?
    private static var dockSoughtAt: TimeInterval = -1

    /// The Dock's process. Looked up again only once it has ended, as when the Dock starts again.
    static var dockPID: pid_t? {
        if let dock, !dock.isTerminated { return dock.processIdentifier }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - dockSoughtAt > 0.25 else { return nil }
        dockSoughtAt = now
        dock = NSRunningApplication.runningApplications(withBundleIdentifier: DockPreferences.systemDomain).first
        return dock?.processIdentifier
    }

    /// Whether the places of a Dock like this can be worked out from its settings, which is only close:
    /// a plain Dock at the bottom. Any other only says them itself, with the permission under Accessibility.
    private static func isWorkedOut(side: DockEdge.Side, isMagnified: Bool) -> Bool {
        side == .bottom && !isMagnified
            && CFPreferencesCopyAppValue("show-recents" as CFString, DockPreferences.systemDomain as CFString) as? Bool == false
    }

    /// Whether nothing can be drawn at the Dock as it is now, for want of the permission under Accessibility.
    static var lacksPermission: Bool {
        guard !AXIsProcessTrusted() else { return false }
        let isMagnified = CFPreferencesCopyAppValue("magnification" as CFString, DockPreferences.systemDomain as CFString) as? Bool == true
        return !isWorkedOut(side: DockEdge.current.side, isMagnified: isMagnified)
    }

    /// Shows the system's request for it. The answer only counts after the app has been opened again.
    static func askForPermission() {
        // Puts the app in the list. The system's own request often does not show, so the list is opened as well.
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) { DockHover.openAccessibilitySettings() }
    }

    /// How old the places may be: they change with every move of the pointer over a Dock that magnifies.
    /// Not while it is away: nothing grows under a pointer that only rests near the screen's edge.
    var followingAge: TimeInterval { isMagnified && isPointerNearDock && isAbout ? 0.04 : 1 }

    /// Whether the Dock is on the screen or may be coming: it does not hide, it is there or kept there,
    /// or the pointer has called it at the screen's edge and it has not had the time to come yet.
    var isAbout: Bool { !hides || presence.isThere || isCalled }

    /// Whether an open group keeps the Dock on the screen, or the pointer has called it at the screen's edge
    /// and it has not had the time to come yet.
    private var isCalled: Bool { isHeld || now - calledAt < callTime + 1 }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var isPointerNearDock: Bool {
        var edge = edge
        // Items that grow under the pointer reach further than the Dock says.
        if let reach { edge.thickness = isMagnified ? max(edge.thickness, reach) : reach }
        let pointer = NSEvent.mouseLocation
        // The Dock stays until the pointer is a little beyond it.
        return NSScreen.screens.contains { edge.band(of: $0.frame).insetBy(dx: -3, dy: -3).contains(pointer) }
    }

    /// Whether the pointer keeps the Dock on the screen: it is at the Dock, or its button went down there and
    /// is still down. The Dock stays for as long, wherever the pointer goes. Dragging the Dock's own line
    /// to make it larger takes the pointer far beyond the Dock.
    var isPointerAtDock: Bool {
        isPointerNearDock || pressBeganAtDock && NSEvent.pressedMouseButtons & 1 != 0
    }

    /// Whether the pointer is at the very edge of the screen that the Dock comes from, which is what calls it.
    var isPointerAtEdge: Bool {
        guard let screen = NSScreen.screens.first?.frame else { return false }
        return isAtEdge(NSEvent.mouseLocation, of: screen)
    }

    private func isAtEdge(_ pointer: CGPoint, of screen: CGRect) -> Bool {
        switch edge.side {
        case .bottom: pointer.y <= screen.minY + 2
        case .left: pointer.x <= screen.minX + 2
        case .right: pointer.x >= screen.maxX - 2
        }
    }

    /// Takes note of a pointer that is at the edge where it calls the Dock, on any screen: the Dock goes
    /// to the screen it is called on. To be told of every place the pointer is found at while it is near the Dock.
    func notePointer(at pointer: CGPoint = NSEvent.mouseLocation) {
        let isCalling = NSScreen.screens.contains {
            $0.frame.insetBy(dx: -1, dy: -1).contains(pointer) && isAtEdge(pointer, of: $0.frame)
        }
        if isCalling { calledAt = now }
    }

    /// Has the Dock followed for the next moments, to be asked for as long as it may be about to slide or is sliding.
    /// Only a Dock that has said how large it is can be followed, which takes the permission under Accessibility.
    func follow() {
        guard hides, let reach, let dock = Self.dockPID, let screen = NSScreen.screens.first?.frame else { return }
        follower.attend(DockFollower.Way(
            dock: dock, side: edge.side, thickness: reach - DockGeometry.barMargin, screen: screen.size, isMagnified: isMagnified
        ))
    }

    /// How far the Dock is from its place, in points, by its own word: 0 once it has arrived. `ahead` is for
    /// what is seen that much later than the Dock. Nil while it is not followed, when only the time tells.
    func followedAway(ahead: TimeInterval = 0) -> CGFloat? {
        hides ? follower.away(ahead: ahead) : nil
    }

    /// Whether items are growing under the pointer now, and the places of all of them change as it moves.
    /// Not while the Dock is away: nothing grows under a pointer that only rests near the screen's edge.
    var isGrowing: Bool { isMagnified && isPointerNearDock && isAbout }

    /// Whether the Dock has moved the item under the pointer since its places were last read.
    var hasGrowthMoved: Bool {
        guard let screen = NSScreen.screens.first?.frame else { return false }
        let pointer = NSEvent.mouseLocation
        return DockMeasure.hasMoved(at: edge.side == .bottom ? pointer.x : pointer.y, side: edge.side, screen: screen)
    }

    /// Only the places again, for a Dock whose items grow under the pointer: they are other ones with every
    /// move of it. The Dock gives them in under a thousandth of a second, which is far less than reading all
    /// the rest takes, so this can be asked as often as the screen is drawn.
    func remeasure() {
        guard geometry != nil, let screen = NSScreen.screens.first?.frame,
              let measure = DockMeasure.read(side: edge.side, screen: screen) else { return }
        reach = measure.barReach
        geometry = DockGeometry(measure: measure, side: edge.side, endsWithGap: endsWithGap, screen: screen, folderShare: folderShare)
    }

    /// Reads the Dock's items again, unless that was just done.
    func refresh(maxAge: TimeInterval = 1) {
        // Places that were left out are read as soon as the pointer comes to the Dock. Its settings are not
        // read for that any more often: while this app is in front, this is asked many times a second.
        guard readAt < 0 || now - readAt > maxAge || lacksPlaces && (isPointerAtDock || isHeld) else { return }
        readAt = now
        lacksPlaces = false
        edge = .current
        geometry = nil
        func value(_ key: String) -> Any? {
            CFPreferencesCopyAppValue(key as CFString, DockPreferences.systemDomain as CFString)
        }
        guard let contents = try? preferences.read(), let screen = NSScreen.screens.first?.frame else { return }
        arrangement = DockLayout.signature(contents.apps)
        showsRecents = contents.showsRecents
        hides = contents.timing?.hides ?? false
        slideTime = contents.timing?.duration ?? DockTiming.systemDuration
        callTime = contents.timing?.delay ?? DockTiming.systemDelay
        isMagnified = value("magnification") as? Bool == true
        // A Dock that is away needs no places.
        guard !hides || isPointerAtDock || isHeld else {
            lacksPlaces = true
            return
        }
        // The Dock's own word is right at any size and on any side, also while items grow under the pointer.
        endsWithGap = contents.entries.last?.isGap == true && extras(contents) > 0
        folderShares = Self.folderShares(of: contents.others, known: folderShares)
        if let measure = DockMeasure.read(side: edge.side, screen: screen) {
            reach = measure.barReach
            geometry = DockGeometry(measure: measure, side: edge.side, endsWithGap: endsWithGap, screen: screen, folderShare: folderShare)
            return
        }
        // With the permission, the Dock gives no answer while it starts or while something is dragged in it.
        // Its places are then not known, and asked for again right away: a guess would put lines where
        // nothing is.
        guard !AXIsProcessTrusted() else {
            readAt = -1
            return
        }
        reach = nil
        // Without it the places are worked out, which is only close, and only done for a plain Dock at the bottom.
        // Recent apps add items that are not in the settings. Clicking still works there.
        guard Self.isWorkedOut(side: edge.side, isMagnified: isMagnified) else { return }
        geometry = DockGeometry(contents: contents, extras: extras(contents), tileSize: value("tilesize") as? Double ?? 64, screen: screen)
    }

    private func folderShare(_ url: URL) -> CGFloat? { folderShares[url.standardizedFileURL.path] }

    /// The shares of the folders among `others`, which is what the Dock has after its apps. A folder that is
    /// shown as a pile of what is in it has no picture of its own. `known` has those worked out before: an
    /// icon is drawn to tell, which is not for every time the Dock is read.
    static func folderShares(of others: [[String: Any]], known: [String: CGFloat] = [:]) -> [String: CGFloat] {
        var shares: [String: CGFloat] = [:]
        for other in others {
            guard other["tile-type"] as? String == "directory-tile", let data = other["tile-data"] as? [String: Any],
                  data["displayas"] as? Int == 1,
                  let string = (data["file-data"] as? [String: Any])?["_CFURLString"] as? String,
                  let path = URL(string: string)?.standardizedFileURL.path else { continue }
            shares[path] = known[path] ?? DockGeometry.pictureShare(of: NSWorkspace.shared.icon(forFile: path))
        }
        return shares
    }

    private func extras(_ contents: DockContents) -> Int {
        let identifiers = contents.bundleIdentifiers
        // An app can also leave the Dock or come to it while it runs, which nothing tells. So not kept for long.
        if let extras, extras.kept == identifiers, now - extras.at < 5 { return extras.count }
        let kept = Set(identifiers + ["com.apple.finder"])
        let count = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && !kept.contains($0.bundleIdentifier ?? "")
        }.count
        extras = (count, identifiers, now)
        return count
    }

    /// The Dock only has windows on the screen while the Dock is on the screen.
    private var isShown: Bool {
        guard let dock = Self.dockPID,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return windows.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == dock
                && $0[kCGWindowLayer as String] as? Int ?? 0 > 0
        }
    }

    /// What is known of the Dock now, for `presence`. Takes note of the pointer first, as whether the Dock
    /// has been called is part of it.
    private func sight() -> DockPresence.Sight {
        notePointer()
        let isKept = isPointerAtDock || isHeld
        return DockPresence.Sight(
            time: now, hides: hides, isKept: isKept, isCalled: isCalled, geometry: geometry, slideTime: slideTime
        ) { [self] in
            (isShown, now)
        }
    }

    /// One look at the Dock, which began at `start`: whether it is on the screen, and how much of it.
    /// While nothing is drawn at it, `isNeeded` is false, and the Dock is not asked.
    func look(at start: TimeInterval, isNeeded: Bool) -> DockPresence.Look {
        presence.look(
            at: start, sight(),
            // What is drawn here is seen a little later than the Dock at the place it gives.
            followed: { followedAway(ahead: 0.015) },
            pointer: NSEvent.mouseLocation, isPointerAtEdge: isPointerAtEdge, isNeeded: isNeeded
        )
    }

    /// Where things are, once the Dock has finished sliding in. Nil while it is away or moving.
    func settledGeometry() -> DockGeometry? {
        presence.settled(sight())
    }

    var isHiding: Bool { hides }

    /// A place at the Dock's edge of the screen without an item under it, in the coordinates of `CGEvent`.
    var restingPlace: CGPoint? {
        guard let bar = geometry?.bar, let screen = NSScreen.screens.first?.frame else { return nil }
        let place = switch edge.side {
        case .bottom: CGPoint(x: bar.minX + 2, y: screen.minY + 1)
        // The top end, in front of the Finder.
        case .left: CGPoint(x: screen.minX + 1, y: bar.maxY - 1.5)
        case .right: CGPoint(x: screen.maxX - 1, y: bar.maxY - 1.5)
        }
        return CGPoint(x: place.x, y: screen.maxY - place.y)
    }
}
