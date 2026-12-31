import AppKit
import DockPopup
import DockitCore
import SwiftUI

/// Builds the small apps and folders that this app puts in the Dock.
/// Does nothing for those that already exist, since they never change.
@MainActor
enum HelperApps {
    static func create(_ divider: DockDivider) throws {
        try create(at: divider.url) { draft in
            try makeApp(at: draft, name: localized("分隔線"), identifier: divider.bundleIdentifier, icon: dividerIcon(divider.style, before: divider.category, isAcross: divider.isAcross))
        }
    }

    static func create(_ group: DockGroup, icon: NSImage) throws {
        let apps = group.tiles.map {
            GroupContents.App(name: $0.label, path: $0.url?.path ?? "", bundleIdentifier: $0.bundleIdentifier)
        }
        try refreshProgram("DockGroup", of: group.url, identifier: group.bundleIdentifier)
        try create(at: group.url.deletingLastPathComponent()) { draft in
            try makeApp(
                at: draft.appending(path: group.url.lastPathComponent, directoryHint: .isDirectory), name: group.name,
                identifier: group.bundleIdentifier, icon: icon, program: "DockGroup",
                resource: (GroupContents.fileName, PropertyListEncoder().encode(GroupContents(name: group.name, apps: apps)))
            )
            try PropertyListSerialization.data(fromPropertyList: group.tiles.map(\.raw), format: .binary, options: 0)
                .write(to: draft.appending(path: group.recordURL.lastPathComponent))
        }
    }

    static func create(
        _ folder: DockFolder, icon: NSImage, appIcon: (DockTile) -> NSImage, groupIcon: (DockFolder.Group) -> NSImage
    ) throws {
        // The Dock gets the inner folder. The record beside it stays out of sight.
        try create(at: folder.url.deletingLastPathComponent()) { draft in
            let contents = draft.appending(path: folder.url.lastPathComponent, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            var count = 0
            @MainActor func addLaunchers(_ tiles: [DockTile], to directory: URL, used: inout Set<String>) throws {
                for tile in tiles {
                    let name = freeName(tile.label, used: &used)
                    count += 1
                    // Aliases would do, but macOS draws an arrow on their icons.
                    try makeApp(
                        at: directory.appending(path: "\(name).app", directoryHint: .isDirectory), name: name,
                        identifier: "local.docksorter.launcher.\(folder.id).\(count)", icon: appIcon(tile),
                        resource: ("target", Data("\(tile.url?.path ?? "")\n\(tile.bundleIdentifier ?? "")\n".utf8))
                    )
                }
            }
            var used: Set<String> = []
            try addLaunchers(folder.tiles, to: contents, used: &used)
            for group in folder.groups {
                let directory = contents.appending(path: freeName(group.name, used: &used), directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var usedInside: Set<String> = []
                try addLaunchers(group.tiles, to: directory, used: &usedInside)
                try setIcon(groupIcon(group), of: directory)
            }
            try setIcon(icon, of: contents)
            try PropertyListSerialization.data(fromPropertyList: folder.allTiles.map(\.raw), format: .binary, options: 0)
                .write(to: draft.appending(path: folder.recordURL.lastPathComponent))
        }
    }

    /// A file name that no other item in the same folder has. Case does not count.
    private static func freeName(_ label: String, used: inout Set<String>) -> String {
        let base = DockFolder.fileName(label)
        var name = base
        var number = 2
        while !used.insert(name.lowercased()).inserted {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }

    /// Assembles everything elsewhere first, so a failure never leaves half of it behind.
    /// Done when Dockit starts, for the groups already in the Dock. `folder` is where the groups are kept.
    static func refreshGroupPrograms(in folder: URL) {
        let files = FileManager.default
        for directory in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            for app in (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where app.pathExtension == "app" {
                guard let identifier = Bundle(url: app)?.bundleIdentifier else { continue }
                try? refreshProgram("DockGroup", of: app, identifier: identifier)
            }
        }
    }

    /// An app made by an earlier version of Dockit gets the current program, so that fixes reach it.
    private static func refreshProgram(_ program: String, of app: URL, identifier: String) throws {
        let files = FileManager.default
        let installed = app.appending(path: "Contents/MacOS/\(program)")
        let current = location(of: program)
        guard files.fileExists(atPath: installed.path), files.fileExists(atPath: current.path),
              !files.contentsEqual(atPath: installed.path, andPath: current.path) else { return }
        let copy = installed.deletingLastPathComponent().appending(path: UUID().uuidString)
        try files.copyItem(at: current, to: copy)
        _ = try files.replaceItemAt(installed, withItemAt: copy)
        // The one still running is the old program.
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).forEach { $0.terminate() }
    }

    private static func create(at url: URL, build: (URL) throws -> Void) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: url.path) else { return }
        let draft = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? files.removeItem(at: draft) }
        try build(draft)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: draft, to: url)
    }

    private static func makeApp(
        at url: URL, name: String, identifier: String, icon: NSImage, program: String = "DockHelper",
        resource: (name: String, data: Data)? = nil
    ) throws {
        let files = FileManager.default
        let contents = url.appending(path: "Contents")
        try files.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        try files.copyItem(at: location(of: program), to: contents.appending(path: "MacOS/\(program)"))
        let info: [String: Any] = [
            "CFBundleExecutable": program,
            "CFBundleIdentifier": identifier,
            "CFBundleName": name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "LSUIElement": true,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        if let resource {
            try files.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
            try resource.data.write(to: contents.appending(path: "Resources/\(resource.name)"))
        }
        try setIcon(icon, of: url)
    }

    /// macOS puts a grey plate behind bundled icons that are not square. Custom icons are left alone.
    private static func setIcon(_ icon: NSImage, of url: URL) throws {
        guard NSWorkspace.shared.setIcon(icon, forFile: url.path) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Next to this app's own program, or in the build folder during tests.
    private static func location(of program: String) -> URL {
        Bundle.main.url(forAuxiliaryExecutable: program)
            ?? Bundle(for: DockModel.self).bundleURL.deletingLastPathComponent().appending(path: program)
    }

    // MARK: Icons

    /// Each with its double, for a screen with twice the pixels. With one of them left out macOS shrinks the next
    /// larger one for it, and writes a fault to its log for every icon, now and then with a diagnostic report.
    static let iconSizes = [32, 64, 128, 256, 512, 1024]

    /// `points` is the width it will have. An icon in the Dock has about 53.
    /// The default is a thin line like the Dock's own, in a grey that shows on both light and dark Docks.
    /// `isAcross` turns the line on its side, for a Dock at the left or right of the screen.
    static func dividerIcon(
        _ style: DividerStyle, before category: DockCategory, points: CGFloat = 53, sizes: [Int] = iconSizes,
        isAcross: Bool = false
    ) -> NSImage {
        let color: NSColor = switch style.tint {
        case .gray: NSColor(white: 0.5, alpha: 1)
        case .white: .white
        case .black: .black
        case .category: NSColor(category.color.color)
        case .custom(let hex): NSColor(hex: hex) ?? .gray
        }
        return image(sizes: sizes) { pixels in
            if isAcross {
                let turn = NSAffineTransform()
                turn.translateX(by: 256, yBy: 256)
                turn.rotate(byDegrees: 90)
                turn.translateX(by: -256, yBy: -256)
                turn.concat()
            }
            color.withAlphaComponent(style.opacity).setFill()
            let point = 512 / points
            let pixel = 512 / CGFloat(pixels)
            // Whole pixels keep thin lines sharp.
            let width = max((style.thickness * point / pixel).rounded(), 1) * pixel
            let x = ((512 - width) / 2 / pixel).rounded(.down) * pixel
            let height = 512 * style.length
            let bottom = (512 - height) / 2

            func bar(y: CGFloat, height: CGFloat) {
                let radius = style.thickness < 2 ? 0 : width / 2
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height),
                             xRadius: radius, yRadius: radius).fill()
            }
            func circle(y: CGFloat, diameter: CGFloat) {
                NSBezierPath(ovalIn: NSRect(x: 256 - diameter / 2, y: y - diameter / 2,
                                            width: diameter, height: diameter)).fill()
            }
            switch style.shape {
            case .solid:
                bar(y: bottom, height: height)
            case .dashed:
                let dash = max(5 * point, width * 1.6)
                let count = max(Int((height + dash * 0.7) / (dash * 1.7)), 2)
                let step = (height - dash) / CGFloat(count - 1)
                for index in 0..<count { bar(y: bottom + CGFloat(index) * step, height: min(dash, step * 0.7)) }
            case .dotted:
                let diameter = max(style.thickness, 1.5) * point
                let count = max(Int((height + diameter) / (diameter * 2.2)), 2)
                let step = (height - diameter) / CGFloat(count - 1)
                for index in 0..<count { circle(y: bottom + diameter / 2 + CGFloat(index) * step, diameter: diameter) }
            case .dot:
                circle(y: 256, diameter: (style.thickness * 2 + 2) * point)
            }
        }
    }

    /// The first apps on a light plate, the size of an app icon.
    /// `background` is a choice from `AppGroup.background`, read as a `GroupShade`. Without one, the plate is light with a touch of `color`.
    static func folderIcon(_ icons: [NSImage], color: CategoryColor, background: String? = nil) -> NSImage {
        image { _ in
            // The same margin and corners as app icons.
            let plate = NSRect(x: 50, y: 50, width: 412, height: 412)
            let shape = NSBezierPath(roundedRect: plate, xRadius: 93, yRadius: 93)
            func shades(_ top: CGFloat, _ bottom: CGFloat) -> (NSColor, NSColor) {
                (NSColor(white: top, alpha: 1), NSColor(white: bottom, alpha: 1))
            }
            func tinted(_ name: CategoryColor, _ top: CGFloat, _ bottom: CGFloat) -> (NSColor, NSColor) {
                let tint = NSColor(name.color).usingColorSpace(.sRGB) ?? .gray
                return (NSColor.white.blended(withFraction: top, of: tint) ?? .white,
                        NSColor(white: 0.9, alpha: 1).blended(withFraction: bottom, of: tint) ?? .white)
            }
            let shade = GroupShade(background)
            let background = shade.name
            let (top, bottom) = switch background {
            case "white": shades(1, 0.92)
            case "gray": shades(0.82, 0.68)
            case "dark": shades(0.34, 0.22)
            case "black": shades(0.14, 0.04)
            case "clear": shades(1, 1)
            case let name?: tinted(CategoryColor(rawValue: name) ?? color, 0.55, 0.85)
            case nil: tinted(color, 0.06, 0.16)
            }
            // "clear" leaves only the apps' own icons.
            if background != "clear", let context = NSGraphicsContext.current?.cgContext {
                // As one layer, so that the edge does not show darker where it lies over the plate.
                context.saveGState()
                context.setAlpha(shade.opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                defer {
                    context.endTransparencyLayer()
                    context.restoreGState()
                }
                NSGradient(starting: bottom, ending: top)?.draw(in: shape, angle: 90)
                NSColor(white: 1, alpha: ["dark", "black"].contains(background) ? 0.18 : 0.7).setStroke()
                let edge = NSBezierPath(roundedRect: plate.insetBy(dx: 3, dy: 3), xRadius: 90, yRadius: 90)
                edge.lineWidth = 6
                edge.stroke()
            }
            for (icon, place) in zip(icons, places(for: icons.count, in: plate)) { icon.draw(in: place) }
        }
    }

    /// Rows from the top left, like a folder on iPhone. Up to four apps get larger icons.
    private static func places(for count: Int, in plate: NSRect) -> [NSRect] {
        if count == 1 { return [plate.insetBy(dx: 56, dy: 56)] }
        let columns = count <= 4 ? 2 : 3
        let grid = plate.insetBy(dx: 24, dy: 24)
        let cell = grid.width / CGFloat(columns)
        return (0..<columns * columns).map {
            NSRect(x: grid.minX + CGFloat($0 % columns) * cell, y: grid.maxY - CGFloat($0 / columns + 1) * cell,
                   width: cell, height: cell)
        }
    }

    /// Draws at each icon size, in a space of 512 by 512.
    private static func image(sizes: [Int] = iconSizes, _ draw: (_ pixels: Int) -> Void) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        let image = NSImage(size: size)
        for pixels in sizes {
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { continue }
            bitmap.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSGraphicsContext.current?.imageInterpolation = .high
            draw(pixels)
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(bitmap)
        }
        return image
    }
}

extension NSColor {
    convenience init?(hex: String) {
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                  blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    var hex: String? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent]
        return parts.map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}
