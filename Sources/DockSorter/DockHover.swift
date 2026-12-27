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
            if !keepsDock { releaseDock() }
        }
    }

    /// Telling the Dock where the pointer is needs the user's permission, under Accessibility.
    private(set) var mayKeepDock = CGPreflightPostEventAccess()

    /// Shows the system's request. The answer only counts after the app has been opened again.
    func askToKeepDock() {
        // Puts the app in the list. The system's own request often does not show, so the list is opened as well.
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        mayKeepDock = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) || CGRequestPostEventAccess()
        guard !mayKeepDock,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        // Brought to the front, or it opens unseen on another desktop.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration) { settings, _ in
            guard let settings else { return }
            Task { @MainActor in
                NSApp.yieldActivation(to: settings)
                settings.activate(from: .current, options: [.activateAllWindows])
            }
        }
    }

    func checkPermission() {
        mayKeepDock = CGPreflightPostEventAccess()
    }

    @ObservationIgnored private var isHoldingDock = false
    @ObservationIgnored private let watcher: DockWatcher
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let presenter = PopupPresenter()
    @ObservationIgnored private var tracker = HoverTracker()
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ownTimer: Timer?
    @ObservationIgnored private var activeObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var didLogEvent = false
    @ObservationIgnored private var launchObserver: (any NSObjectProtocol)?

    /// `folder` is where the groups are kept.
    init(folder: URL, watcher: DockWatcher) {
        self.watcher = watcher
        self.folder = folder.standardizedFileURL
        let defaults = UserDefaults.standard
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        delay = defaults.object(forKey: Self.delayKey) as? Double ?? 0.1
        keepsDock = defaults.object(forKey: Self.holdKey) as? Bool ?? true
        tracker.delay = delay
        presenter.didClose = { [weak self] in
            self?.tracker.reset()
            self?.releaseDock()
        }
        HelperApps.refreshGroupPrograms(in: self.folder)
        // Watching the pointer from before the app has started keeps its window from ever becoming active
        // when the app is opened in the background, as it is at login.
        // The system asks once by itself. Its list in System Settings is only opened by the button.
        if keepsDock, !mayKeepDock {
            let prompt = "AXTrustedCheckOptionPrompt" as CFString
            mayKeepDock = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) || CGRequestPostEventAccess()
        }
        if NSRunningApplication.current.isFinishedLaunching {
            update()
        } else {
            launchObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
    }

    private func update() {
        let isActive = isEnabled
        // The groups' own apps read this, so that a click does not open a second popup.
        UserDefaults.standard.set(isActive, forKey: PopupController.hoverKey)
        if isActive, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                let isClick = event.type != .mouseMoved
                MainActor.assumeIsolated { self?.pointerMoved(isClick: isClick) }
            }
        } else if !isActive, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            stop()
        }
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
        guard isEnabled, NSApp?.isActive == true else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(isClick: false) }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        ownTimer = timer
    }

    // MARK: Keeping the Dock

    /// The Dock goes away as soon as the pointer leaves it for the popup. It has no setting against that,
    /// so it is told that the pointer is still at its edge, until the popup closes.
    private func holdDock() {
        guard keepsDock, mayKeepDock, presenter.frame != nil, watcher.isHiding, !watcher.isPointerNearDock,
              let dock = Self.dock, let place = watcher.restingPlace else { return }
        isHoldingDock = true
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: place, mouseButton: .left)?.postToPid(dock)
    }

    private func releaseDock() {
        guard isHoldingDock else { return }
        isHoldingDock = false
        // With the pointer really in the Dock, the Dock sees it leave by itself.
        guard !watcher.isPointerNearDock, let dock = Self.dock else { return }
        NSEvent.enterExitEvent(
            with: .mouseExited, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        )?.cgEvent?.postToPid(dock)
    }

    private static var dock: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
    }

    // MARK: Pointer

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func pointerMoved(isClick: Bool) {
        if isClick, presenter.frame != nil, target() == nil, !isOverPopup { presenter.close() }
        if !didLogEvent {
            didLogEvent = true
            Logger(subsystem: "local.docksorter.app", category: "hover").notice("pointer events arrive")
        }
        // Most movement is nowhere near the Dock and ends here.
        guard timer == nil, watcher.isPointerNearDock else { return }
        watcher.refresh(maxAge: 0)
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        switch tracker.update(target: target(), isOverPopup: isOverPopup, now: now) {
        case .show(let target):
            // A click on the group has opened it already.
            guard !PopupPresenter.isShownByAnotherApp else {
                tracker.reset()
                break
            }
            let file = target.url.appending(path: "Contents/Resources/\(GroupContents.fileName)")
            guard let data = try? Data(contentsOf: file),
                  let contents = try? PropertyListDecoder().decode(GroupContents.self, from: data) else { break }
            if keepsDock, !mayKeepDock { checkPermission() }
            presenter.show(contents, anchor: target.frame, edge: watcher.edge)
            Logger(subsystem: "local.docksorter.app", category: "hover").notice("shows \(contents.name, privacy: .public)")
        case .close: presenter.close()
        case nil: break
        }
        holdDock()
        if presenter.frame == nil, !watcher.isPointerNearDock { stop() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        presenter.close()
        tracker.reset()
    }

    /// Includes the gap between the popup and the Dock.
    private var isOverPopup: Bool {
        presenter.frame?.insetBy(dx: -10, dy: -10).contains(NSEvent.mouseLocation) ?? false
    }

    private func target() -> HoverTracker.Target? {
        guard watcher.isPointerNearDock else { return nil }
        watcher.refresh()
        let pointer = NSEvent.mouseLocation
        return watcher.settledGeometry()?.items.first { Self.isGroup($0.url, in: folder) && $0.frame.contains(pointer) }
            .map { HoverTracker.Target(url: $0.url, frame: $0.frame) }
    }

    /// Whether a Dock item is an app made for a group, and not a folder.
    nonisolated static func isGroup(_ url: URL, in folder: URL) -> Bool {
        url.pathExtension == "app"
            && url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
    }
}
