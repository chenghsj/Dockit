import AppKit

/// The app's own icon with another background, for the Dock and the app switcher.
/// It lasts while the app runs. The icon of the file itself is part of the signed app and stays.
@MainActor
enum AppIcon {
    static let backgroundKey = "iconBackground"
    /// About the colour the app's own icon has.
    static let standardBackground = NSColor(srgbRed: 0.13, green: 0.16, blue: 0.28, alpha: 1)

    /// Six hexadecimal digits, or nil for the icon the app comes with.
    static var background: String? {
        get { UserDefaults.standard.string(forKey: backgroundKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: backgroundKey)
            apply()
        }
    }

    static func apply() {
        NSApp.applicationIconImage = background.flatMap { NSColor(hex: $0) }.map(image)
    }

    /// Same drawing as `script/make_icon.swift`.
    static func image(background: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 512, height: 512), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: bounds.width / 1024, y: bounds.height / 1024)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
            }
            let color = background.usingColorSpace(.sRGB) ?? background
            let top = color.blended(withFraction: 0.12, of: .white) ?? color
            let bottom = color.blended(withFraction: 0.3, of: .black) ?? color
            NSGradient(starting: top, ending: bottom)?.draw(in: box(100, 100, 824, 824, 186), angle: -90)
            // The line at the edge and the plate have to show on a light background as well as on a dark one.
            let isLight = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent > 0.6
            (isLight ? NSColor.black.withAlphaComponent(0.18) : NSColor.white.withAlphaComponent(0.28)).setStroke()
            let edge = box(104, 104, 816, 816, 182)
            edge.lineWidth = 8
            edge.stroke()
            (isLight ? NSColor.black.withAlphaComponent(0.16) : NSColor.white.withAlphaComponent(0.14)).setFill()
            box(148, 362, 728, 300, 84).fill()
            for (tile, x) in zip([NSColor.systemBlue, .systemOrange, .systemPink], [208, 424, 640] as [CGFloat]) {
                tile.setFill()
                box(x, 446, 176, 176, 46).fill()
                box(x, 402, 176, 22, 11).fill()
            }
            return true
        }
    }
}
