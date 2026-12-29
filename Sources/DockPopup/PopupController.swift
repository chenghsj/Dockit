import AppKit

/// Runs a group's app: a click on it in the Dock shows its apps, and another click hides them.
/// Does nothing while Dockit already shows them, the pointer being over the group.
@MainActor
public final class PopupController: NSObject, NSApplicationDelegate {
    nonisolated public static let sorterIdentifier = "local.docksorter.app"
    /// Set in Dockit's preferences while it can keep the Dock from showing the name of an open group.
    nonisolated public static let namesKey = "hidesGroupNames"
    /// Sent to every app as a group's own app shows its popup, and again as the popup closes.
    /// The object is the bundle identifier of the group's app.
    nonisolated public static let didOpen = Notification.Name("local.docksorter.popup.opened")
    nonisolated public static let didClose = Notification.Name("local.docksorter.popup.closed")

    /// Whether Dockit is running and takes the group's name away as its popup opens, so that the popup needs no room for it.
    /// A copy built for development has an identity and preferences of its own.
    public static var namesAreHidden: Bool {
        [sorterIdentifier, sorterIdentifier + ".dev"].contains { identifier in
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else { return false }
            CFPreferencesAppSynchronize(identifier as CFString)
            return CFPreferencesCopyAppValue(namesKey as CFString, identifier as CFString) as? Bool == true
        }
    }

    private let contents: GroupContents
    private let presenter = PopupPresenter()
    private var monitors: [Any] = []
    private var shownAt = Date.distantPast
    private var closedAt = Date.distantPast
    private var quitTimer: Timer?

    public init(contents: GroupContents) {
        self.contents = contents
        super.init()
        presenter.didClose = { [weak self] in self?.didClose() }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didActivate), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
    }

    public func applicationDidFinishLaunching(_ notification: Notification) { clicked() }

    /// Sent for every click in the Dock after the first one.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        clicked()
        return false
    }

    private func clicked() {
        if presenter.frame != nil {
            presenter.close()
        } else if PopupPresenter.isShownBySorter {
            // Dockit has opened it already, as the pointer came here.
            // Gives the keyboard back to the app used before.
            NSApp.hide(nil)
            quitLater()
        } else if Date().timeIntervalSince(closedAt) > 0.4 {
            // Otherwise the same click has already closed the popup, being outside of it.
            // Another group's popup may still be open: its own app closes it on this same click,
            // and which of the two hears of the click first is not certain.
            show()
        }
    }

    private func show() {
        quitTimer?.invalidate()
        shownAt = Date()
        let edge = DockEdge.current
        let click = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(click, $0.frame, false) }?.frame ?? .zero
        // The exact place in the Dock is unknown here, but the click was on it.
        let band = edge.band(of: screen)
        let anchor = edge.side == .bottom ? CGRect(x: click.x, y: band.minY, width: 0, height: band.height)
            : CGRect(x: band.minX, y: click.y, width: band.width, height: 0)
        presenter.show(contents, anchor: anchor, edge: edge, takesFocus: true, leavesNameRoom: !Self.namesAreHidden)
        DistributedNotificationCenter.default().postNotificationName(Self.didOpen, object: Bundle.main.bundleIdentifier, userInfo: nil, deliverImmediately: true)
        let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.presenter.close() }
        }
        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated {
                self?.presenter.close()
                NSApp.hide(nil)
            }
            return nil
        }
        monitors = [clicks, keys].compactMap { $0 }
    }

    private func didClose() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        closedAt = Date()
        DistributedNotificationCenter.default().postNotificationName(Self.didClose, object: Bundle.main.bundleIdentifier, userInfo: nil, deliverImmediately: true)
        quitLater()
    }

    /// Staying for a while makes the next click quick.
    private func quitLater() {
        quitTimer?.invalidate()
        quitTimer = .scheduledTimer(withTimeInterval: 600, repeats: false) { _ in
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    @objc private func didActivate(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        // Other apps can still be reported as active while the popup is opening.
        if app != .current, Date().timeIntervalSince(shownAt) > 0.5 { presenter.close() }
    }
}
