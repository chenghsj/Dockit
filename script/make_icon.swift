// Draws Resources/AppIcon.icns. Usage: swift script/make_icon.swift <output.icns> [dev]
// With "dev", the icon of a copy built for development: the same with an orange corner.
import AppKit

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    let square = box(100, 100, 824, 824, 186)
    // Indigo, darker towards the bottom. One hue: a blend of a warm and a cool colour turned dull in the middle.
    NSGradient(starting: NSColor(red: 0.24, green: 0.20, blue: 0.58, alpha: 1),
               ending: NSColor(red: 0.11, green: 0.09, blue: 0.28, alpha: 1))!
        .draw(in: square, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    square.addClip()
    // The Dock split in two: each plate runs off its own side of the square.
    for plate in [box(-100, 380, 667, 264, 88), box(657, 380, 467, 264, 88)] {
        NSColor.white.withAlphaComponent(0.16).setFill()
        plate.fill()
        NSColor.white.withAlphaComponent(0.26).setStroke()
        plate.lineWidth = 5
        plate.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    // Three apps. More would not be readable at the size of the Dock.
    let tiles: [(NSColor, NSColor, CGFloat)] = [
        (NSColor(red: 0.16, green: 0.84, blue: 0.95, alpha: 1), NSColor(red: 0.08, green: 0.68, blue: 0.90, alpha: 1), 151),
        (NSColor(red: 1.00, green: 0.82, blue: 0.18, alpha: 1), NSColor(red: 0.97, green: 0.64, blue: 0.07, alpha: 1), 355),
        (NSColor(red: 0.99, green: 0.36, blue: 0.84, alpha: 1), NSColor(red: 0.90, green: 0.18, blue: 0.70, alpha: 1), 710),
    ]
    for (top, bottom, x) in tiles {
        NSGradient(starting: top, ending: bottom)!.draw(in: box(x, 430, 163, 163, 38), angle: -90)
    }
    if CommandLine.arguments.dropFirst(2).first == "dev" {
        square.addClip()
        let corner = NSBezierPath()
        corner.move(to: NSPoint(x: 924, y: 100))
        corner.line(to: NSPoint(x: 924, y: 400))
        corner.line(to: NSPoint(x: 624, y: 100))
        corner.close()
        NSColor.systemOrange.setFill()
        corner.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let process = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                              arguments: ["-c", "icns", iconset.path, "-o", output.path])
process.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
exit(process.terminationStatus)
