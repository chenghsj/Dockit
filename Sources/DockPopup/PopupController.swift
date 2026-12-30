import AppKit

/// Runs a group's app: a click on it in the Dock shows its apps, and another click hides them.
/// Does nothing while Dockit already shows them, the pointer being over the group.
@MainActor
public final class PopupController: NSObject, NSApplicationDelegate {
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
        } else if ShownPopups.isShownByDockit {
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
        let axes = DockAxes(side: edge.side, screen: screen)
        let place = axes.along(click)
        let anchor = axes.onScreen(axes.atDock(edge.band(of: screen)).along(from: place, to: place))
        presenter.show(contents, anchor: anchor, edge: edge, takesFocus: true, leavesNameRoom: ShownPopups.leavesNameRoom)
        ShownPopups.opened()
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
        ShownPopups.closed()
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
