import AppKit

/// The app's own icon with another background, for the Dock and the app switcher.
/// It lasts while the app runs. The icon of the file itself is part of the signed app and stays.
@MainActor
enum AppIcon {
    static let backgroundKey = "iconBackground"
    /// About the colour the app's own icon has.
    static let standardBackground = NSColor(srgbRed: 0.18, green: 0.15, blue: 0.43, alpha: 1)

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
            let square = box(100, 100, 824, 824, 186)
            NSGradient(starting: top, ending: bottom)?.draw(in: square, angle: -90)
            // The plates have to show on a light background as well as on a dark one.
            let isLight = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent > 0.6
            let glass = isLight ? NSColor.black : NSColor.white
            NSGraphicsContext.saveGraphicsState()
            square.addClip()
            for plate in [box(-100, 380, 667, 264, 88), box(657, 380, 467, 264, 88)] {
                glass.withAlphaComponent(isLight ? 0.14 : 0.26).setFill()
                plate.fill()
                glass.withAlphaComponent(isLight ? 0.20 : 0.34).setStroke()
                plate.lineWidth = 5
                plate.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
            let tiles: [(NSColor, NSColor, CGFloat)] = [
                (NSColor(red: 0.16, green: 0.84, blue: 0.95, alpha: 1), NSColor(red: 0.08, green: 0.68, blue: 0.90, alpha: 1), 151),
                (NSColor(red: 1.00, green: 0.82, blue: 0.18, alpha: 1), NSColor(red: 0.97, green: 0.64, blue: 0.07, alpha: 1), 355),
                (NSColor(red: 0.99, green: 0.36, blue: 0.84, alpha: 1), NSColor(red: 0.90, green: 0.18, blue: 0.70, alpha: 1), 710),
            ]
            for (top, bottom, x) in tiles {
                NSGradient(starting: top, ending: bottom)?.draw(in: box(x, 430, 163, 163, 38), angle: -90)
            }
            return true
        }
    }
}
