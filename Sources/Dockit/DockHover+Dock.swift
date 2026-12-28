import AppKit
import DockPopup

// What the Dock is told about the pointer, so that an open group is not disturbed by the Dock's own habits:
// it would slide away as the pointer goes to the popup, and show the group's name where the popup is.
// All of it needs the permission under Accessibility.
extension DockHover {
    static var dock: pid_t? { DockWatcher.dockPID }

    /// Whether a group shows its apps now, opened from here or by a click on it.
    private var isOpen: Bool { presenter.frame != nil || isOpenByClick }

    /// Brings what the Dock hears of the pointer in line with where the groups are and whether one is open.
    func updateShield() {
        let canHide = shieldNames()
        holdPointer()
        // The groups' own apps read this, to know whether their popup has to leave room for the name.
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: PopupController.namesKey) != canHide { defaults.set(canHide, forKey: PopupController.namesKey) }
    }

    /// Keeps the Dock from showing the names of groups while they would be in the way.
    /// The answer is whether it can, also while it does not.
    ///
    /// With groups opening under the pointer, that is always: the name would show for a moment each time
    /// the pointer comes to a group, right where the popup comes. With groups opening on a click, the name
    /// shows as for any other item, until the click opens the group.
    private func shieldNames() -> Bool {
        let groups = watcher.geometry?.items.filter { Self.isGroup($0.url, in: folder) }.map(\.frame) ?? []
        // Without a place for each group there is nothing to go by, as with a Dock that magnifies
        // while the permission is missing.
        // A Dock that magnifies takes the place it is told for the pointer, and would grow at its end instead.
        guard mayKeepDock, !watcher.isMagnified, !groups.isEmpty, let dock = Self.dock, let place = watcher.restingPlace,
              shield.isReady(for: dock) else {
            shield.uncover()
            return false
        }
        if isEnabled || isOpenByClick {
            shield.cover(groups, restingAt: place, dock: dock)
        } else {
            shield.uncover()
        }
        return true
    }

    /// While a group is open, a Dock that hides itself does not hear that the pointer has left it.
    /// Told so, it would start to slide away before it could be told otherwise.
    private func holdPointer() {
        guard keepsDock, mayKeepDock, watcher.isHiding, isOpen, let dock = Self.dock, let place = watcher.restingPlace,
              let bar = watcher.geometry?.bar, let screen = NSScreen.screens.first?.frame else {
            shield.letGo()
            watcher.isHeld = false
            return
        }
        // The bar itself, out to the screen's edge. The Dock counts the pointer as gone right beside it.
        let inside = switch watcher.edge.side {
        case .bottom: CGRect(x: bar.minX, y: screen.minY, width: bar.width, height: bar.maxY - screen.minY)
        case .left: CGRect(x: screen.minX, y: bar.minY, width: bar.maxX - screen.minX, height: bar.height)
        case .right: CGRect(x: bar.minX, y: bar.minY, width: screen.maxX - bar.minX, height: bar.height)
        }
        shield.hold(in: inside, restingAt: place, dock: dock)
        // From now, and not only once the pointer has left: the lines in the Dock would go for a moment.
        watcher.isHeld = true
    }

    /// The Dock is also told, again and again, that the pointer is still at its edge, until the popup closes.
    /// Only while the pointer is really away from the Dock.
    func holdDock() {
        guard keepsDock, mayKeepDock, isOpen, watcher.isHiding, !watcher.isPointerNearDock,
              let dock = Self.dock, let place = watcher.restingPlace else { return }
        isHoldingDock = true
        Self.tellDock(dock, thePointerIsAt: place)
    }

    func releaseDock() {
        guard isHoldingDock else { return }
        isHoldingDock = false
        watcher.isHeld = false
        shield.letGo()
        // With the pointer really in the Dock, the Dock sees it leave by itself.
        guard !watcher.isPointerNearDock, let dock = Self.dock else { return }
        NSEvent.enterExitEvent(
            with: .mouseExited, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        )?.cgEvent?.postToPid(dock)
    }

    /// A group's own app has opened its popup or closed it, after a click on the group.
    func groupChanged(_ group: String, isOpen: Bool) {
        if isOpen { openGroups.insert(group) } else { openGroups.remove(group) }
        let isOpen = isOpenByClick
        watcher.refresh(maxAge: watcher.followingAge)
        updateShield()
        // The group's own app may not tell the Dock anything, so the Dock is kept from here.
        clickTimer?.invalidate()
        clickTimer = nil
        guard isOpen else { return releaseDock() }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.holdDock() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clickTimer = timer
        // The pointer is at rest on the group, with the name showing. The Dock only takes the name away
        // when it hears of the pointer again.
        guard shield.isActive, let dock = Self.dock, let place = watcher.restingPlace else { return }
        for delay in [0, 0.08, 0.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard self?.isOpenByClick == true else { return }
                Self.tellDock(dock, thePointerIsAt: place)
            }
        }
    }

    private static func tellDock(_ dock: pid_t, thePointerIsAt place: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: place, mouseButton: .left)?.postToPid(dock)
    }
}
