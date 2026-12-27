// Draws Resources/AppIcon.icns. Usage: swift script/make_icon.swift <output.icns>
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
    NSGradient(starting: NSColor(red: 0.16, green: 0.20, blue: 0.33, alpha: 1),
               ending: NSColor(red: 0.07, green: 0.09, blue: 0.17, alpha: 1))!
        .draw(in: box(100, 100, 824, 824, 186), angle: -90)
    NSColor.white.withAlphaComponent(0.14).setFill()
    box(168, 384, 688, 256, 72).fill()
    // Two, one and two apps: three groups with gaps between them.
    let groups: [(NSColor, [CGFloat])] = [(.systemBlue, [208, 322]), (.systemOrange, [464]), (.systemPink, [606, 720])]
    for (color, positions) in groups {
        color.setFill()
        for x in positions { box(x, 476, 96, 96, 26).fill() }
        box(positions[0], 424, positions.last! + 96 - positions[0], 18, 9).fill()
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
