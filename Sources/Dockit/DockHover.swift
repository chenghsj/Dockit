import AppKit
import DockPopup
import Observation
import os

/// Opens groups in the Dock while the pointer is over them. The Dock tells nobody about the pointer,
/// so this compares it with where the items are.
@MainActor @Observable
final class DockHover {
    private static let enabledKey = "opensGroupsOnHover"
    private static let delayKey = "hoverDelay"
    private static let holdKey = "keepsDockWhileOpen"
    private static let standardDelay = 0.1

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            update()
        }
    }
    var delay: Double {
        didSet {
            UserDefaults.standard.set(delay, forKey: Self.delayKey)
            tracker.delay = delay
        }
    }

    /// Whether the Dock stays while a group is open, although it is set to hide.
    var keepsDock: Bool {
        didSet {
            UserDefaults.standard.set(keepsDock, forKey: Self.holdKey)
            // Turned on, it counts from the next moment on.
            if !keepsDock { hold.update() }
        }
    }

    /// Whether groups open as they do to begin with.
    var isStandard: Bool { isEnabled && keepsDock && abs(delay - Self.standardDelay) < 0.001 }

    func reset() {
        if !isEnabled { isEnabled = true }
        if delay != Self.standardDelay { delay = Self.standardDelay }
        if !keepsDock { keepsDock = true }
    }

    @ObservationIgnored private let watcher: DockWatcher
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let presenter = PopupPresenter()
    /// Keeps the Dock while a group is open, and the names of groups away.
    @ObservationIgnored private lazy var hold = DockHold { [unowned self] in facts }
    @ObservationIgnored private var tracker = HoverTracker()
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ownTimer: Timer?
    @ObservationIgnored private var activeObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var didLogEvent = false

    /// `folder` is where the groups are kept.
    init(folder: URL, watcher: DockWatcher) {
        self.watcher = watcher
        self.folder = folder.standardizedFileURL
        let defaults = UserDefaults.standard
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        delay = defaults.object(forKey: Self.delayKey) as? Double ?? Self.standardDelay
        keepsDock = defaults.object(forKey: Self.holdKey) as? Bool ?? true
        tracker.delay = delay
        presenter.didClose = { [weak self] in
            self?.tracker.reset()
            self?.hold.update()
        }
        watcher.isHeld = { [weak self] in self?.hold.isHolding ?? false }
        HelperApps.refreshGroupPrograms(in: self.folder)
        ShownPopups.listen { [weak self] groups in
            guard let self else { return }
            self.watcher.refresh(maxAge: self.watcher.followingAge)
            self.hold.hear(openByClick: groups)
        }
        // The system asks once by itself. Its list in System Settings is only opened by the button.
        Permissions.shared.look(at: .tellingDock)
        if keepsDock, !Permissions.shared.mayTellDock { Permissions.shared.request(.tellingDock) }
        DockWatcher.afterLaunch { [weak self] in self?.update() }
    }

    /// The pointer is also watched with hover turned off, to keep the names of groups away.
    private var watchesPointer: Bool { isEnabled || Permissions.shared.mayTellDock }

    private func update() {
        if watchesPointer, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                let isClick = event.type != .mouseMoved
                MainActor.assumeIsolated { self?.pointerMoved(isClick: isClick) }
            }
        } else if !watchesPointer, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if !isEnabled { stop() }
        watcher.refresh(maxAge: watcher.followingAge)
        hold.update()
        watchWhileInFront()
    }

    /// The monitor above only hears of the pointer while another app is in front. While this app is,
    /// right after applying for example, the pointer is looked at a few times a second instead.
    private func watchWhileInFront() {
        if activeObservers.isEmpty {
            activeObservers = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.watchWhileInFront() }
                }
            }
        }
        ownTimer?.invalidate()
        ownTimer = nil
        guard watchesPointer, NSApp?.isActive == true else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(isClick: false) }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        ownTimer = timer
    }

    // MARK: Pointer

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func pointerMoved(isClick: Bool) {
        guard isEnabled else {
            if watcher.isPointerNearDock {
                watcher.refresh(maxAge: watcher.followingAge)
                hold.update()
            }
            return
        }
        if isClick, presenter.frame != nil, target() == nil, !isOverPopup { presenter.close() }
        if !didLogEvent {
            didLogEvent = true
            Logger(subsystem: "local.docksorter.app", category: "hover").notice("pointer events arrive")
        }
        // Most movement is nowhere near the Dock and ends here.
        guard timer == nil, watcher.isPointerNearDock else { return }
        watcher.refresh(maxAge: 0)
        hold.update()
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let target = target()
        switch tracker.update(target: target, isOverPopup: isOverPopup, now: now) {
        case .show(let target):
            // A click on the group has opened it already.
            guard !ShownPopups.isShownByAnotherApp else {
                tracker.reset()
                break
            }
            let file = target.url.appending(path: "Contents/Resources/\(GroupContents.fileName)")
            guard let data = try? Data(contentsOf: file),
                  let contents = try? PropertyListDecoder().decode(GroupContents.self, from: data) else { break }
            if keepsDock, !Permissions.shared.mayTellDock { Permissions.shared.look(at: .tellingDock) }
            // With its name kept away, the popup is right above the group. Otherwise it leaves room for the name.
            presenter.show(contents, anchor: target.frame, edge: watcher.edge, leavesNameRoom: !hold.hidesNames)
            Logger(subsystem: "local.docksorter.app", category: "hover").notice("shows \(contents.name, privacy: .public)")
        case .close: presenter.close()
        case nil: break
        }
        // After the popup has come or gone, so that the Dock is kept from the same moment.
        hold.tick()
        if presenter.frame == nil, !watcher.isPointerNearDock { stop() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        presenter.close()
        tracker.reset()
    }

    /// What the Dock is kept by, going by the places as last read.
    private var facts: DockHold.Facts {
        let geometry = watcher.geometry
        return DockHold.Facts(
            keepsDock: keepsDock, opensOnHover: isEnabled, isOpenHere: presenter.frame != nil,
            isAllowed: Permissions.shared.mayTellDock, dock: DockWatcher.dockPID, hides: watcher.isHiding,
            isMagnified: watcher.isMagnified, bar: geometry.map { $0.reachingEdge($0.bar) }, place: watcher.restingPlace,
            isPointerNear: { [watcher] in watcher.isPointerNearDock },
            groups: { [folder = folder.path] in geometry?.items.filter { Self.isGroup($0.path, in: folder) }.map(\.frame) ?? [] }
        )
    }

    /// Includes the way from the group to the popup, past the Dock's name for the group.
    private var isOverPopup: Bool {
        presenter.reaches(NSEvent.mouseLocation, margin: 10)
    }

    private func target() -> HoverTracker.Target? {
        guard watcher.isPointerNearDock else { return nil }
        watcher.refresh(maxAge: watcher.followingAge)
        let pointer = NSEvent.mouseLocation
        let folder = folder.path
        return watcher.settledGeometry()?.items.first { Self.isGroup($0.path, in: folder) && $0.frame.contains(pointer) }
            .map { HoverTracker.Target(url: $0.url, frame: $0.frame) }
    }

    /// Whether the Dock item at `path` is an app made for a group, and not a folder: those are each in a folder
    /// of their own in `folder`. Both as `DockGeometry.Item.path` has them. Asked for every item, many times a second.
    nonisolated static func isGroup(_ path: String, in folder: String) -> Bool {
        guard path.hasSuffix(".app"), path.hasPrefix(folder + "/") else { return false }
        return path.dropFirst(folder.count + 1).split(separator: "/").count == 2
    }
}
