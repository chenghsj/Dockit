import AppKit
import CoreMedia
import DockPopup
import ScreenCaptureKit
import os

extension DockGeometry {
    /// A picture that goes over one corner of the Dock's bar, and where on the screen.
    struct EndFill {
        let image: CGImage
        let frame: CGRect
        /// What the picture is made of, to tell one from another.
        let bytes: [UInt8]
    }

    /// A picture of the screen at `rect`: four bytes to a pixel with the alpha last, and the top row first.
    struct ScreenPicture {
        let bytes: UnsafePointer<UInt8>
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let rect: CGRect
        let space: CGColorSpace
        /// How a picture made of such bytes is to be read.
        let bitmapInfo: UInt32
    }

    /// The bar's edge has a rim about this wide, which is to go around a new corner as it is.
    private static let rim: CGFloat = 3
    /// How far a corner is filled where no icon is: all of the Dock's own corner, the rim and a little more.
    private static func fullReach(ownRadius: CGFloat) -> CGFloat { ownRadius + rim + 3 }

    private var alongBar: (start: CGFloat, end: CGFloat) { side == .bottom ? (bar.minX, bar.maxX) : (bar.minY, bar.maxY) }
    private var acrossBar: (start: CGFloat, end: CGFloat) { side == .bottom ? (bar.minY, bar.maxY) : (bar.minX, bar.maxX) }

    /// The place on the screen that is `along` from an end of the bar and `across` from one of its long sides.
    private func point(along: CGFloat, across: CGFloat, atEnd: Bool, atFarSide: Bool) -> CGPoint {
        let a = atEnd ? alongBar.end - along : alongBar.start + along
        let d = atFarSide ? acrossBar.end - across : acrossBar.start + across
        return side == .bottom ? CGPoint(x: a, y: d) : CGPoint(x: d, y: a)
    }

    /// How far from the bar's end a corner with `radius` begins, `across` from the bar's long side.
    private static func arc(_ radius: CGFloat, at across: CGFloat) -> CGFloat {
        guard across < radius else { return 0 }
        return radius - (radius * radius - (radius - across) * (radius - across)).squareRoot()
    }

    /// Where the look of a place in a less round corner comes from: how far from the bar's end, in the same row,
    /// for a place `along` from that end and `across` from the bar's long side. Nil where nothing is to change.
    ///
    /// Each row of the bar is drawn out towards the new corner: its rim goes to where the new corner begins,
    /// and what follows the rim is stretched over the rest, up to where the row is left as it is.
    static func endSource(along: CGFloat, across: CGFloat, radius: CGFloat, ownRadius: CGFloat) -> CGFloat? {
        guard radius < ownRadius, across >= 0, across < ownRadius else { return nil }
        let own = arc(ownRadius, at: across)
        let new = arc(radius, at: across)
        // Icons are 10 points from the bar's long sides, and the first is 8 from its end. Beside them
        // there is only that much room.
        let reach = across < 9 ? fullReach(ownRadius: ownRadius) : max(8, own + rim + 1)
        // The edge itself is a pixel that has some of what is behind the bar, and comes along.
        let from = along - new
        guard from >= -1, along < reach else { return nil }
        // A row in the rim of the bar's long side is rim all along. What is behind the Dock shows clearly
        // through a rim, and the rim of the Dock's own corner is far from the new one in these rows:
        // drawn there, it would show things where they are not.
        let kept = across < rim ? 0 : rim
        guard from > kept || kept == 0 else { return own + from }
        return own + rim + (from - kept) * (reach - own - rim) / (reach - new - kept)
    }

    /// What makes the four corners of the bar less round than the Dock has them: pictures of the bar going on
    /// to where a corner with `radius` would be. The Dock gives no way to draw its bar, so the pictures are made
    /// from `picture`, which shows the screen with the Dock in it and without these pictures: see `endSource`.
    func endFills(from picture: ScreenPicture, radius: CGFloat, ownRadius: CGFloat) -> [EndFill] {
        let rect = picture.rect
        guard radius < ownRadius, rect.width > 0, picture.width > 0, picture.height > 0 else { return [] }
        let scale = CGFloat(picture.width) / rect.width
        /// The colour at a place between pixels, which is some of each of those around it.
        func colour(atX x: CGFloat, y: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
            let (left, top) = ((x - 0.5).rounded(.down), (y - 0.5).rounded(.down))
            let (tx, ty) = (x - 0.5 - left, y - 0.5 - top)
            func pixel(_ column: CGFloat, _ row: CGFloat) -> UnsafePointer<UInt8> {
                let column = min(max(Int(column), 0), picture.width - 1)
                let row = min(max(Int(row), 0), picture.height - 1)
                return picture.bytes + row * picture.bytesPerRow + column * 4
            }
            let (a, b, c, d) = (pixel(left, top), pixel(left + 1, top), pixel(left, top + 1), pixel(left + 1, top + 1))
            func mixed(_ channel: Int) -> CGFloat {
                let upper = CGFloat(a[channel]) * (1 - tx) + CGFloat(b[channel]) * tx
                let lower = CGFloat(c[channel]) * (1 - tx) + CGFloat(d[channel]) * tx
                return upper * (1 - ty) + lower * ty
            }
            return (mixed(0), mixed(1), mixed(2))
        }
        var fills: [EndFill] = []
        for (atEnd, atFarSide) in [(false, false), (false, true), (true, false), (true, true)] {
            let outer = point(along: -1, across: 0, atEnd: atEnd, atFarSide: atFarSide)
            let inner = point(along: Self.fullReach(ownRadius: ownRadius), across: ownRadius, atEnd: atEnd, atFarSide: atFarSide)
            // Whole pixels, the same ones as in the picture.
            let minX = (min(outer.x, inner.x) * scale).rounded(.down) / scale
            let maxY = (max(outer.y, inner.y) * scale).rounded(.up) / scale
            let columns = Int(((max(outer.x, inner.x) - minX) * scale).rounded(.up))
            let rows = Int(((maxY - min(outer.y, inner.y)) * scale).rounded(.up))
            guard columns > 0, rows > 0 else { continue }
            var buffer = [UInt8](repeating: 0, count: columns * rows * 4)
            for row in 0..<rows {
                for column in 0..<columns {
                    let x = minX + (CGFloat(column) + 0.5) / scale
                    let y = maxY - (CGFloat(row) + 0.5) / scale
                    let (v, w) = side == .bottom ? (x, y) : (y, x)
                    let along = atEnd ? alongBar.end - v : v - alongBar.start
                    let across = atFarSide ? acrossBar.end - w : w - acrossBar.start
                    guard let from = Self.endSource(along: along, across: across, radius: radius, ownRadius: ownRadius)
                    else { continue }
                    let source = point(along: from, across: across, atEnd: atEnd, atFarSide: atFarSide)
                    let colour = colour(atX: (source.x - rect.minX) * scale, y: (rect.maxY - source.y) * scale)
                    let to = (row * columns + column) * 4
                    buffer[to] = UInt8(colour.0.rounded())
                    buffer[to + 1] = UInt8(colour.1.rounded())
                    buffer[to + 2] = UInt8(colour.2.rounded())
                    buffer[to + 3] = 255
                }
            }
            let image = buffer.withUnsafeMutableBytes { bytes in
                CGContext(data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                          space: picture.space, bitmapInfo: picture.bitmapInfo)?.makeImage()
            }
            guard let image else { continue }
            let frame = CGRect(x: minX, y: maxY - CGFloat(rows) / scale, width: CGFloat(columns) / scale, height: CGFloat(rows) / scale)
            fills.append(EndFill(image: image, frame: frame, bytes: buffer))
        }
        return fills
    }
}

/// Makes the two ends of the Dock less round than the Dock has them, down to square. The cover can only hide
/// parts of the bar, which makes corners rounder. For less round ones there has to be more bar, and that is
/// drawn here from a recording of the screen with the Dock in it: see `DockGeometry.endFills`.
///
/// The recording runs while the Dock is there or about to come. Only a Dock at rest is where its places say,
/// so the pictures are made then. While it slides in, the last ones go with it, and when it leaves they go at once.
@MainActor
final class DockEnds: NSObject {
    private struct Wanted: Equatable {
        let geometry: DockGeometry
        let radius: CGFloat
        let ownRadius: CGFloat
    }

    private static let log = Logger(subsystem: "local.docksorter.app", category: "ends")
    private let window: NSWindow
    private let frames = DispatchQueue(label: "local.docksorter.app.ends", qos: .userInteractive)

    private var stream: SCStream?
    /// What the stream records, in the coordinates of `NSScreen`.
    private var recorded: CGRect?
    private var isChanging = false
    private var triedAt = -Double.infinity
    private var neededAt = -Double.infinity
    /// The newest picture of what is recorded.
    private var newest: CVPixelBuffer?
    /// What corners are to be made, while the Dock is at rest.
    private var wanted: Wanted?
    /// The newest fills, and what they were made for.
    private var made: (bar: CGRect, radius: CGFloat, fills: [DockGeometry.EndFill])?
    private var shownBytes: [[UInt8]] = []

    init(window: NSWindow) {
        self.window = window
        super.init()
        window.contentView?.wantsLayer = true
    }

    /// `geometry` is where things are while the Dock is on the screen, and `away` how much of it is still
    /// beyond the screen's edge, from 0 to 1. `edge` is where the Dock comes from, to record there before its
    /// places are known, and `isNear` whether the Dock is there or about to come. `corner` is how round the
    /// corners are to be and `ownCorner` how round the Dock has them, both as a share of its thickness.
    func update(
        _ geometry: DockGeometry?, edge: DockEdge, away: Double, isOn: Bool, isNear: Bool, corner: CGFloat, ownCorner: CGFloat
    ) {
        guard isOn, corner < ownCorner, let screen = NSScreen.screens.first else {
            made = nil
            return stop()
        }
        let now = ProcessInfo.processInfo.systemUptime
        if isNear || geometry != nil { neededAt = now }
        // A recording takes a moment to start, so it is kept for a while after the Dock has gone.
        if now - neededAt < 5 {
            let strip = geometry?.strip(of: screen.frame, margin: DockCover.margin) ?? recorded
                ?? DockCover.strip(of: screen.frame, at: edge)
            keepRecording(strip, on: screen)
        } else {
            stopRecording()
        }
        guard let geometry else {
            wanted = nil
            return hide()
        }
        let thickness = geometry.side == .bottom ? geometry.bar.height : geometry.bar.width
        let (radius, ownRadius) = (thickness * corner, thickness * ownCorner)
        if away == 0 {
            let new = Wanted(geometry: geometry, radius: radius, ownRadius: ownRadius)
            if new != wanted {
                wanted = new
                fill()
            }
        } else {
            wanted = nil
        }
        // Fills for another place or another corner would be wrong ones.
        if let made, made.bar == geometry.bar, made.radius == radius {
            show(made.fills, in: geometry, away: away)
        } else {
            hide()
        }
    }

    /// Makes the fills from the newest picture, and shows them.
    private func fill() {
        guard let wanted, let newest, let recorded else { return }
        CVPixelBufferLockBaseAddress(newest, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(newest, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(newest) else { return }
        let picture = DockGeometry.ScreenPicture(
            bytes: base.assumingMemoryBound(to: UInt8.self), width: CVPixelBufferGetWidth(newest),
            height: CVPixelBufferGetHeight(newest), bytesPerRow: CVPixelBufferGetBytesPerRow(newest), rect: recorded,
            space: Self.space(of: newest),
            // Blue, green, red and alpha.
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        let fills = wanted.geometry.endFills(from: picture, radius: wanted.radius, ownRadius: wanted.ownRadius)
        made = (wanted.geometry.bar, wanted.radius, fills)
        show(fills, in: wanted.geometry, away: 0)
    }

    /// The fills have to have the colours of the bar they go on from.
    private static func space(of buffer: CVPixelBuffer) -> CGColorSpace {
        if let attached = CVBufferCopyAttachment(buffer, kCVImageBufferCGColorSpaceKey, nil),
           CFGetTypeID(attached) == CGColorSpace.typeID {
            let space = unsafeDowncast(attached, to: CGColorSpace.self)
            if space.supportsOutput { return space }
        }
        if let space = NSScreen.screens.first?.colorSpace?.cgColorSpace, space.supportsOutput { return space }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    private func show(_ fills: [DockGeometry.EndFill], in geometry: DockGeometry, away: Double) {
        guard !fills.isEmpty, let layer = window.contentView?.layer else { return hide() }
        let bar = geometry.bar
        // Towards the screen's edge that the Dock comes from, like the lines.
        let distance = (away * ((geometry.side == .bottom ? bar.height : bar.width) + 5)).rounded()
        let bounds = fills.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        let frame = switch geometry.side {
        case .bottom: bounds.offsetBy(dx: 0, dy: -distance)
        case .left: bounds.offsetBy(dx: -distance, dy: 0)
        case .right: bounds.offsetBy(dx: distance, dy: 0)
        }
        if window.frame != frame { window.setFrame(frame, display: false) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var pictures = layer.sublayers ?? []
        while pictures.count > fills.count { pictures.removeLast().removeFromSuperlayer() }
        while pictures.count < fills.count {
            let picture = CALayer()
            picture.contentsGravity = .resize
            picture.magnificationFilter = .nearest
            layer.addSublayer(picture)
            pictures.append(picture)
            shownBytes = []
        }
        let bytes = fills.map(\.bytes)
        for (picture, fill) in zip(pictures, fills) {
            let place = fill.frame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            if picture.frame != place { picture.frame = place }
            if bytes != shownBytes { picture.contents = fill.image }
        }
        shownBytes = bytes
        CATransaction.commit()
        if !window.isVisible { window.orderFrontRegardless() }
    }

    private func hide() {
        if window.isVisible { window.orderOut(nil) }
    }

    private func stop() {
        hide()
        wanted = nil
        stopRecording()
    }

    // MARK: Recording

    private func stopRecording() {
        guard let stream else { return }
        (self.stream, recorded, newest) = (nil, nil, nil)
        Task { try? await stream.stopCapture() }
    }

    private func keepRecording(_ strip: CGRect, on screen: NSScreen) {
        guard !isChanging, stream == nil || strip != recorded else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A recording that could not start, as with the screen locked, is tried again now and then.
        guard stream != nil || now - triedAt > 2 else { return }
        triedAt = now
        isChanging = true
        Task {
            do {
                try await record(strip, on: screen)
            } catch {
                Self.log.error("recording failed: \(error.localizedDescription, privacy: .public)")
                (stream, recorded, newest) = (nil, nil, nil)
            }
            isChanging = false
        }
    }

    private func record(_ strip: CGRect, on screen: NSScreen) async throws {
        if let old = stream {
            // A picture of another part of the screen is of no use.
            (stream, recorded, newest) = (nil, nil, nil)
            try? await old.stopCapture()
        }
        let ownID = CGWindowID(window.windowNumber)
        var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        // A window that was never on the screen may not be among those that can be left out.
        // Nothing is in it yet, so it is not seen.
        if !content.displays.isEmpty, !content.windows.contains(where: { $0.windowID == ownID }) {
            window.orderFrontRegardless()
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        // No display while the screen is locked or off. And with the fills in the recording, fills would be
        // made from fills.
        guard let display = content.displays.first(where: { $0.displayID == number }) ?? content.displays.first,
              let own = content.windows.first(where: { $0.windowID == ownID }) else { return }
        let scale = screen.backingScaleFactor
        let configuration = SCStreamConfiguration()
        // From the top left of the display.
        configuration.sourceRect = CGRect(
            x: strip.minX - screen.frame.minX, y: screen.frame.maxY - strip.maxY, width: strip.width, height: strip.height
        )
        configuration.width = Int((strip.width * scale).rounded())
        configuration.height = Int((strip.height * scale).rounded())
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.queueDepth = 5
        // The pointer is often at the Dock, and is no part of its bar.
        configuration.showsCursor = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.scalesToFit = false
        configuration.captureResolution = .best
        if let name = screen.colorSpace?.cgColorSpace?.name { configuration.colorSpaceName = name }
        let new = SCStream(filter: SCContentFilter(display: display, excludingWindows: [own]), configuration: configuration,
                           delegate: self)
        try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
        try await new.startCapture()
        (stream, recorded) = (new, strip)
    }

    private func received(_ picture: CVPixelBuffer, from stream: ObjectIdentifier) {
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        newest = picture
        fill()
    }

    private func stopped(_ stream: ObjectIdentifier, _ reason: String) {
        Self.log.error("recording stopped: \(reason, privacy: .public)")
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        // Started again when it is next needed.
        (self.stream, recorded, newest) = (nil, nil, nil)
    }
}

extension DockEnds: SCStreamOutput, SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Only pictures in which something has changed carry one.
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: status) == .complete,
              let buffer = sampleBuffer.imageBuffer else { return }
        nonisolated(unsafe) let picture = buffer
        let id = ObjectIdentifier(stream)
        DispatchQueue.main.async { MainActor.assumeIsolated { self.received(picture, from: id) } }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let id = ObjectIdentifier(stream)
        let reason = error.localizedDescription
        DispatchQueue.main.async { MainActor.assumeIsolated { self.stopped(id, reason) } }
    }
}
