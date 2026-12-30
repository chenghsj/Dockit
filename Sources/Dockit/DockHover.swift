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
            if !keepsDock { releaseDock() }
        }
    }

    /// Whether groups open as they do to begin with.
    var isStandard: Bool { isEnabled && keepsDock && abs(delay - Self.standardDelay) < 0.001 }

    func reset() {
        if !isEnabled { isEnabled = true }
        if delay != Self.standardDelay { delay = Self.standardDelay }
        if !keepsDock { keepsDock = true }
    }

    /// Telling the Dock where the pointer is needs the user's permission, under Accessibility.
    private(set) var mayKeepDock = CGPreflightPostEventAccess()

    /// Shows the system's request. The answer only counts after the app has been opened again.
    func askToKeepDock() {
        // Puts the app in the list. The system's own request often does not show, so the list is opened as well.
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        mayKeepDock = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) || CGRequestPostEventAccess()
        if !mayKeepDock { Self.openAccessibilitySettings() }
    }

    /// The list under Accessibility, where the app is put by hand when the system's own request does not show.
    static func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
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

    // Not private: `DockHover+Dock.swift` has the part that tells the Dock about the pointer.
    @ObservationIgnored var isHoldingDock = false
    /// The groups whose own apps show their popups now, by bundle identifier. From one group to the next
    /// there are two for a moment, and which of them is heard of first is not certain.
    @ObservationIgnored var openGroups: Set<String> = []
    var isOpenByClick: Bool { !openGroups.isEmpty }
    @ObservationIgnored private var groupObservers: [any NSObjectProtocol] = []
    @ObservationIgnored var clickTimer: Timer?
    @ObservationIgnored let watcher: DockWatcher
    @ObservationIgnored let folder: URL
    @ObservationIgnored let presenter = PopupPresenter()
    @ObservationIgnored let shield = DockShield()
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
            self?.updateShield()
            self?.tracker.reset()
            self?.releaseDock()
        }
        HelperApps.refreshGroupPrograms(in: self.folder)
        groupObservers = [(PopupController.didOpen, true), (PopupController.didClose, false)].map { name, isOpen in
            DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let group = note.object as? String ?? ""
                MainActor.assumeIsolated { self?.groupChanged(group, isOpen: isOpen) }
            }
        }
        // A group's app that ends without a word, as when it crashes, no longer shows anything.
        groupObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let group = app?.bundleIdentifier else { return }
            MainActor.assumeIsolated {
                guard self?.openGroups.contains(group) == true else { return }
                self?.groupChanged(group, isOpen: false)
            }
        })
        // The system asks once by itself. Its list in System Settings is only opened by the button.
        if keepsDock, !mayKeepDock {
            let prompt = "AXTrustedCheckOptionPrompt" as CFString
            mayKeepDock = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) || CGRequestPostEventAccess()
        }
        DockWatcher.afterLaunch { [weak self] in self?.update() }
    }

    /// The pointer is also watched with hover turned off, to keep the names of groups away.
    private var watchesPointer: Bool { isEnabled || mayKeepDock }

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
        updateShield()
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
                updateShield()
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
        updateShield()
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
            guard !PopupPresenter.isShownByAnotherApp else {
                tracker.reset()
                break
            }
            let file = target.url.appending(path: "Contents/Resources/\(GroupContents.fileName)")
            guard let data = try? Data(contentsOf: file),
                  let contents = try? PropertyListDecoder().decode(GroupContents.self, from: data) else { break }
            if keepsDock, !mayKeepDock { checkPermission() }
            // With its name kept away, the popup is right above the group. Otherwise it leaves room for the name.
            presenter.show(contents, anchor: target.frame, edge: watcher.edge, leavesNameRoom: !shield.isActive)
            Logger(subsystem: "local.docksorter.app", category: "hover").notice("shows \(contents.name, privacy: .public)")
        case .close: presenter.close()
        case nil: break
        }
        // After the popup has come or gone, so that the Dock is kept from the same moment.
        updateShield()
        holdDock()
        if presenter.frame == nil, !watcher.isPointerNearDock { stop() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        presenter.close()
        tracker.reset()
    }

    /// Includes the way from the group to the popup, past the Dock's name for the group.
    private var isOverPopup: Bool {
        presenter.reaches(NSEvent.mouseLocation, margin: 10)
    }

    private func target() -> HoverTracker.Target? {
        guard watcher.isPointerNearDock else { return nil }
        watcher.refresh(maxAge: watcher.followingAge)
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
