import AppKit

/// The app's icon as the menu bar shows it: three apps on the Dock's plate, each with the line of its category.
/// The menu bar gives it its colour, so the plate is only fainter than the apps.
@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 22, height: 16), flipped: false) { _ in
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
            }
            NSColor.black.withAlphaComponent(0.3).setFill()
            box(0.5, 2, 21, 12, 3.6).fill()
            NSColor.black.setFill()
            // On half points, which are whole pixels on the screens most Macs have.
            for x in [3, 9, 15] as [CGFloat] {
                box(x, 7, 4.5, 4.5, 1.2).fill()
                box(x, 4.5, 4.5, 1.5, 0.75).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}
