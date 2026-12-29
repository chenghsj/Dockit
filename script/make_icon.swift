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
    NSGradient(starting: NSColor(red: 0.16, green: 0.20, blue: 0.33, alpha: 1),
               ending: NSColor(red: 0.07, green: 0.09, blue: 0.17, alpha: 1))!
        .draw(in: box(100, 100, 824, 824, 186), angle: -90)
    // A light line just inside the edge, so that the square shows on a dark Dock.
    NSColor.white.withAlphaComponent(0.28).setStroke()
    let edge = box(104, 104, 816, 816, 182)
    edge.lineWidth = 8
    edge.stroke()
    NSColor.white.withAlphaComponent(0.14).setFill()
    box(148, 362, 728, 300, 84).fill()
    // Three apps, each with the line of its category. More would not be readable at the size of the Dock.
    for (color, x) in zip([NSColor.systemBlue, .systemOrange, .systemPink], [208, 424, 640] as [CGFloat]) {
        color.setFill()
        box(x, 446, 176, 176, 46).fill()
        box(x, 402, 176, 22, 11).fill()
    }
    if CommandLine.arguments.dropFirst(2).first == "dev" {
        box(100, 100, 824, 824, 186).addClip()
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
