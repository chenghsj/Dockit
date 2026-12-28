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
        switch side {
        case .bottom: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: thickness)
        case .left: CGRect(x: screen.minX, y: screen.minY, width: thickness, height: screen.height)
        case .right: CGRect(x: screen.maxX - thickness, y: screen.minY, width: thickness, height: screen.height)
        }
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
        let gap = margin + nameRoom
        let area = screen.insetBy(dx: margin, dy: margin)
        var origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.midY - size.height / 2)
        switch side {
        case .bottom: origin.y = anchor.maxY + gap
        case .left: origin.x = anchor.maxX + gap
        case .right: origin.x = anchor.minX - gap - size.width
        }
        origin.x = max(min(origin.x, area.maxX - size.width), area.minX)
        origin.y = max(min(origin.y, area.maxY - size.height), area.minY)
        return CGRect(origin: origin, size: size)
    }
}
