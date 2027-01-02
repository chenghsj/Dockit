import AppKit
import DockPopup
import DockitCore

/// What the system says of the Dock and the pointer, for `DockWatcher`: the system itself, or a stand-in for it
/// in tests. Each is asked by itself, as most of them take their time and few are needed at once. When to ask,
/// in which order, and how old an answer may be is for the watcher to know.
@MainActor
protocol DockSystem {
    /// The seconds since the system started.
    var now: TimeInterval { get }

    /// Where the pointer is now, in the coordinates of the screen, and which of its buttons are down, one bit for each.
    var pointer: CGPoint { get }
    var pressedButtons: Int { get }
    var isCommandDown: Bool { get }
    /// The screen that the coordinates begin at.
    var screen: CGRect? { get }
    /// Whether this is so for any of the screens.
    func hasScreen(where isSo: (CGRect) -> Bool) -> Bool

    /// The Dock's settings. Those below `contents` are as of when that was last read.
    var edge: DockEdge { get }
    var contents: DockContents? { get }
    var isMagnified: Bool { get }
    var tileSize: Double { get }
    /// Whether windows are minimized into their app's icon, where nothing tells of them.
    var minimizesIntoApps: Bool { get }

    /// Whether the permission under Accessibility is there, without which the Dock says nothing of itself.
    var mayReadDock: Bool { get }
    /// Where the Dock says its items are.
    func places(side: DockEdge.Side, screen: CGRect) -> DockAnswer
    /// Whether the Dock is on the screen. Takes a thousandth of a second or two.
    var isShown: Bool { get }
    /// The apps that are open and show in the Dock, by identifier: nil for one that has none. Takes long.
    var runningApps: [String?] { get }
    /// Whether the Dock has minimized windows. Nil where it does not say. Takes long.
    var hasMinimizedWindows: Bool? { get }
}

/// What comes of asking the Dock where its items are.
enum DockAnswer {
    case places(DockMeasure)
    /// It may be asked and does not answer, as while it starts.
    case silent
    /// The permission under Accessibility is missing.
    case notAllowed
}

/// The real Dock.
struct RealDock: DockSystem {
    private let preferences = DockPreferences()

    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var pointer: CGPoint { NSEvent.mouseLocation }
    var pressedButtons: Int { NSEvent.pressedMouseButtons }
    var isCommandDown: Bool { NSEvent.modifierFlags.contains(.command) }
    var screen: CGRect? { NSScreen.screens.first?.frame }
    func hasScreen(where isSo: (CGRect) -> Bool) -> Bool { NSScreen.screens.contains { isSo($0.frame) } }

    var edge: DockEdge { .current }
    var contents: DockContents? { try? preferences.read() }
    var isMagnified: Bool { preferences.isMagnified }
    var tileSize: Double { preferences.tileSize }
    var minimizesIntoApps: Bool { preferences.minimizesIntoApps }

    var mayReadDock: Bool { Permissions.shared.mayReadDock }

    func places(side: DockEdge.Side, screen: CGRect) -> DockAnswer {
        if let measure = DockMeasure.read(side: side, screen: screen) { return .places(measure) }
        // Only asked once there is no answer: the places are wanted for every picture while items grow.
        return mayReadDock ? .silent : .notAllowed
    }

    /// The Dock only has windows on the screen while the Dock is on the screen.
    var isShown: Bool {
        guard let dock = DockWatcher.dockPID,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return windows.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == dock
                && $0[kCGWindowLayer as String] as? Int ?? 0 > 0
        }
    }

    var runningApps: [String?] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .map(\.bundleIdentifier)
    }

    var hasMinimizedWindows: Bool? { DockMeasure.hasMinimizedWindows() }
}
