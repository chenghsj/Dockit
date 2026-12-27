import AppKit
import DockPopup
import DockSorterCore

/// Knows where the Dock's items are and whether the Dock is on the screen. Needs no permission.
@MainActor
final class DockWatcher {
    private let preferences = DockPreferences()
    private(set) var geometry: DockGeometry?
    private(set) var edge = DockEdge.current
    private var hides = false
    private var slideTime = DockTiming.systemDuration
    private var readAt: TimeInterval = -1
    private var shownSince: TimeInterval?

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var isPointerNearDock: Bool {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.contains { edge.band(of: $0.frame).insetBy(dx: -1, dy: -1).contains(pointer) }
    }

    /// Reads the Dock's items again, unless that was just done.
    func refresh(maxAge: TimeInterval = 1) {
        guard readAt < 0 || now - readAt > maxAge else { return }
        readAt = now
        edge = .current
        geometry = nil
        func value(_ key: String) -> Any? {
            CFPreferencesCopyAppValue(key as CFString, DockPreferences.systemDomain as CFString)
        }
        guard let contents = try? preferences.read(), let screen = NSScreen.screens.first?.frame else { return }
        hides = contents.timing?.hides ?? false
        slideTime = contents.timing?.duration ?? DockTiming.systemDuration
        // Elsewhere, or with these, the places are not known well enough. Clicking still works there.
        guard edge.side == .bottom, value("magnification") as? Bool != true, value("show-recents") as? Bool == false else { return }
        geometry = DockGeometry(
            contents: contents, extras: Self.extras(contents), tileSize: value("tilesize") as? Double ?? 64, screen: screen
        )
    }

    private static func extras(_ contents: DockContents) -> Int {
        let kept = Set(contents.bundleIdentifiers + ["com.apple.finder"])
        return NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && !kept.contains($0.bundleIdentifier ?? "")
        }.count
    }

    /// The Dock only has windows on the screen while the Dock is on the screen.
    private var isShown: Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: DockPreferences.systemDomain).first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        return windows.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == dock.processIdentifier
                && $0[kCGWindowLayer as String] as? Int ?? 0 > 0
        }
    }

    /// Where things are, once the Dock has finished sliding in. Nil while it is away or moving.
    func settledGeometry() -> DockGeometry? {
        guard isShown else {
            shownSince = nil
            return nil
        }
        if shownSince == nil { shownSince = now }
        guard let geometry, let shownSince else { return nil }
        guard hides else { return geometry }
        // Measured: sliding in takes about half of the Dock's setting.
        // It slides away as soon as the pointer leaves, and gives no sign of that.
        return now - shownSince >= slideTime * 0.5 && isPointerNearDock ? geometry : nil
    }

    var isHiding: Bool { hides }

    /// A place at the Dock's edge of the screen without an item under it, in the coordinates of `CGEvent`.
    var restingPlace: CGPoint? {
        guard let bar = geometry?.bar, let screen = NSScreen.screens.first?.frame else { return nil }
        let place = switch edge.side {
        case .bottom: CGPoint(x: bar.minX + 2, y: screen.minY + 1)
        case .left: CGPoint(x: screen.minX + 1, y: bar.minY + 2)
        case .right: CGPoint(x: screen.maxX - 1, y: bar.minY + 2)
        }
        return CGPoint(x: place.x, y: screen.maxY - place.y)
    }
}
