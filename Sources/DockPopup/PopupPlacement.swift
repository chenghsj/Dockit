import AppKit

/// Which side of the screen the Dock is on, and how far it reaches in.
public struct DockEdge: Equatable, Sendable {
    public enum Side: Sendable { case left, right, bottom }

    public var side = Side.bottom
    public var thickness: CGFloat = 80

    public init(side: Side = .bottom, thickness: CGFloat = 80) {
        self.side = side
        self.thickness = thickness
    }

    /// Reads the Dock's settings, because the visible frame of the screen leaves out a Dock that hides itself.
    public static var current: DockEdge {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString) }
        let size = value("tilesize") as? Double ?? 64
        let isMagnified = value("magnification") as? Bool ?? false
        let largest = isMagnified ? max(size, value("largesize") as? Double ?? size) : size
        let side: Side = switch value("orientation") as? String {
        case "left": .left
        case "right": .right
        default: .bottom
        }
        return DockEdge(side: side, thickness: largest + 25)
    }

    /// The part of the screen under the Dock.
    public func band(of screen: CGRect) -> CGRect {
        let axes = DockAxes(side: side, screen: screen)
        var band = axes.atDock(screen)
        band.depth = thickness
        return axes.onScreen(band)
    }

    /// The room the Dock's own name for an item takes beside it, on the side away from the screen's edge.
    /// The Dock shows that name for as long as the pointer is on the item, and nothing can turn it off.
    public func nameRoom(for name: String) -> CGFloat {
        switch side {
        case .bottom: 38
        case .left, .right:
            ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width) + 40
        }
    }

    /// Beside the Dock and centered on `anchor`, but always on the screen. `nameRoom` is left free between
    /// the two, so that the popup and the Dock's name for the item never lie over each other.
    func popupFrame(size: CGSize, anchor: CGRect, screen: CGRect, nameRoom: CGFloat = 0) -> CGRect {
        let margin = 6.0
        let axes = DockAxes(side: side, screen: screen)
        let centered = CGPoint(x: anchor.midX - size.width / 2, y: anchor.midY - size.height / 2)
        var popup = axes.atDock(CGRect(origin: centered, size: size))
        popup.near = axes.atDock(anchor).far + margin + nameRoom
        let place = axes.onScreen(popup)
        let area = screen.insetBy(dx: margin, dy: margin)
        return CGRect(
            x: max(min(place.minX, area.maxX - size.width), area.minX),
            y: max(min(place.minY, area.maxY - size.height), area.minY), width: size.width, height: size.height
        )
    }
}
