import AppKit
import CoreMedia
import DockPopup
import ScreenCaptureKit
import os

extension DockGeometry {
    private var runsDown: Bool { side != .bottom }

    private func span(_ rect: CGRect) -> (start: CGFloat, end: CGFloat) {
        runsDown ? (rect.minY, rect.maxY) : (rect.minX, rect.maxX)
    }

    /// `rect`, but from `start` to `end` along the Dock.
    private func placed(_ rect: CGRect, from start: CGFloat, to end: CGFloat) -> CGRect {
        runsDown ? CGRect(x: rect.minX, y: start, width: rect.width, height: end - start)
            : CGRect(x: start, y: rect.minY, width: end - start, height: rect.height)
    }

    /// How far a block reaches beyond its items, when that is `share` of a small gap.
    /// The same at every gap and whatever its width, so that all blocks have as much room at their ends.
    func inset(taking share: CGFloat) -> CGFloat {
        // An item is this much shorter than the bar is thick, and a small gap is half as long as an item.
        let small = ((side == .bottom ? bar.height : bar.width) - 16) / 2
        return max(small * share, 0)
    }

    /// Where the Dock is cut into blocks: its gaps, less the room that the blocks on both sides take
    /// beyond their items. A gap with nothing left of it is no cut.
    func cuts(inset: CGFloat) -> [CGRect] {
        spaces.compactMap { space in
            let (start, end) = span(space)
            return end - start - 2 * inset >= 4 ? placed(space, from: start + inset, to: end - inset) : nil
        }
        .sorted { span($0).start < span($1).start }
    }

    /// From the screen's edge to `margin` beyond the bar, where its shadow is, from `start` to `end` along the Dock.
    private func band(from start: CGFloat, to end: CGFloat, margin: CGFloat) -> CGRect {
        // The bar is this far from the screen's edge.
        let edge: CGFloat = 5
        var band = placed(bar, from: start, to: end)
        switch side {
        case .bottom:
            band.origin.y -= edge
            band.size.height += edge + margin
        case .left:
            band.origin.x -= edge
            band.size.width += edge + margin
        case .right:
            band.origin.x -= margin
            band.size.width += edge + margin
        }
        return band
    }

    /// Everything that is not a block: the cuts themselves and what the round corners of the blocks leave free,
    /// from the screen's edge to `margin` beyond the bar. With `roundsEnds` also at the two ends of the Dock,
    /// whose own corners are then under the cover. That can only make them rounder than they are.
    func cover(inset: CGFloat, radius: CGFloat, margin: CGFloat, roundsEnds: Bool = false) -> CGPath {
        let cuts = cuts(inset: inset)
        // Where each block begins and ends along the Dock.
        let ends = [span(bar).start] + cuts.flatMap { [span($0).start, span($0).end] } + [span(bar).end]
        let blocks = stride(from: 0, to: ends.count, by: 2).map { index -> CGPath in
            let rect = placed(bar, from: ends[index], to: ends[index + 1])
            let corner = max(min(radius, rect.width / 2, rect.height / 2), 0)
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        /// What the block leaves free of the band between `start` and `end`.
        func free(from start: CGFloat, to end: CGFloat, of block: Int) -> CGPath {
            CGPath(rect: band(from: start, to: end, margin: margin), transform: nil).subtracting(blocks[block])
        }
        var cover: CGPath = CGMutablePath()
        for (index, cut) in cuts.enumerated() {
            let (start, end) = span(cut)
            // No further than the blocks on both sides reach: beyond them is another cut.
            cover = cover.union(CGPath(rect: band(from: start, to: end, margin: margin), transform: nil))
                .union(free(from: max(start - radius, ends[2 * index]), to: start, of: index))
                .union(free(from: end, to: min(end + radius, ends[2 * index + 3]), of: index + 1))
        }
        if roundsEnds, let last = ends.last {
            // The bar's shadow goes around its ends too.
            cover = cover.union(free(from: ends[0] - margin, to: min(ends[0] + radius, ends[1]), of: 0))
                .union(free(from: max(last - radius, ends[ends.count - 2]), to: last + margin, of: blocks.count - 1))
        }
        return cover
    }

    /// The part of `screen` that the Dock is in when it has come up, across the whole screen and `margin` beyond the bar.
    func strip(of screen: CGRect, margin: CGFloat) -> CGRect {
        switch side {
        case .bottom: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: bar.maxY - screen.minY + margin)
        case .left: CGRect(x: screen.minX, y: screen.minY, width: bar.maxX - screen.minX + margin, height: screen.height)
        case .right:
            CGRect(x: bar.minX - margin, y: screen.minY, width: screen.maxX - bar.minX + margin, height: screen.height)
        }
    }
}

/// Makes the Dock look like separate blocks. The Dock's bar is one piece and cannot be cut, so its gaps
/// are covered with what is behind the Dock: a recording of that part of the screen without the Dock in it,
/// shown in a window on top of the Dock and cut to the gaps.
///
/// The cover's window stays where the Dock is when it has come up, and what it shows slides in and out
/// with the Dock: a `DockFollower` puts it where the Dock says it is. A cover that waited at the Dock's place
/// would have the shape of the blocks before the Dock is there, and the Dock would be seen sliding into it.
/// It would also be in front of the name that the Dock shows above an item, which is in the Dock's own window
/// and so not in the recording: the name goes down with the Dock when that leaves, through where the cover was.
/// The cover reaches no further beyond the bar than the name is from it.
@MainActor
final class DockCover: NSObject {
    /// How far the cover reaches beyond the bar, for the bar's shadow.
    static let margin: CGFloat = 6

    private static let log = Logger(subsystem: "local.docksorter.app", category: "cover")
    private let panel: NSWindow
    private let picture = CALayer()
    /// What of the picture is shown: the cuts, and what the corners of the blocks leave free.
    /// In a layer of its own, which is what slides.
    private let shape = CALayer()
    private let parts = CAShapeLayer()
    /// What has the cover slide with the Dock, while it is shown.
    private var follower: DockFollower?
    private let frames = DispatchQueue(label: "local.docksorter.app.cover", qos: .userInteractive)

    private var stream: SCStream?
    /// What the stream records, in the coordinates of `NSScreen`, the windows it leaves out, and how often it looks.
    private var recorded: CGRect?
    private var leftOut: Set<CGWindowID> = []
    private var isQuick = false
    /// Whether the window of the cover itself is left out. A recording with the cover in it would show the cover in the cover.
    private var leavesOutItself = false
    private var isChanging = false
    private var hasPicture = false
    private var checkedAt = -Double.infinity
    /// The Dock's process when its windows were last looked for, and since when it has been that one.
    private var checkedDock: pid_t?
    private var dockSince = -Double.infinity
    private var shownPath: CGPath?
    /// What the cover was last worked out from, and the cover. Working it out takes long for something
    /// that is asked for as often as the screen is drawn, and the Dock is mostly where it was.
    private var worked: (from: Shape, path: CGPath)?

    private struct Shape: Equatable {
        let geometry: DockGeometry
        let inset: CGFloat
        let radius: CGFloat
        let roundsEnds: Bool
    }

    /// Recording the screen needs the user's permission, under Screen Recording.
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system's request. The answer only counts after the app has been opened again.
    static func ask() {
        // Puts the app in the list. The system's own request only shows once, so the list is opened as well.
        guard !CGRequestScreenCaptureAccess(),
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration) { settings, _ in
            guard let settings else { return }
            Task { @MainActor in
                NSApp.yieldActivation(to: settings)
                settings.activate(from: .current, options: [.activateAllWindows])
            }
        }
    }

    init(window: NSWindow) {
        panel = window
        super.init()
        panel.contentView?.wantsLayer = true
        picture.contentsGravity = .resize
        shape.addSublayer(parts)
        picture.mask = shape
        panel.contentView?.layer?.addSublayer(picture)
    }

    /// `geometry` is where things are while any of the Dock may be on the screen, and nil while it is away.
    /// `edge` is where the Dock comes from, to record there before its places are known: a recording takes a moment
    /// to start, and the Dock would be in one piece for as long. `isNear` is whether the Dock is there or about to come.
    /// `padding` is how far a block reaches beyond its items, as a share of a small gap, and `radius` how round
    /// its corners are. With `roundsEnds` the two ends of the Dock are as round, and not as the Dock has them.
    /// `follower` has the cover slide with the Dock. `away` is how much of the Dock is beyond the screen's edge,
    /// from 0 to 1, as far as the time tells: that is what it goes by while the Dock is not followed.
    func update(
        _ geometry: DockGeometry?, edge: DockEdge, away: Double = 0, follower: DockFollower? = nil, isOn: Bool,
        isNear: Bool, padding: CGFloat, roundsEnds: Bool, radius: (DockGeometry) -> CGFloat
    ) {
        guard isOn, let screen = NSScreen.screens.first else { return stop() }
        let strip = geometry?.strip(of: screen.frame, margin: Self.margin) ?? recorded ?? Self.strip(of: screen.frame, at: edge)
        keepRecording(strip, on: screen, isQuick: isNear)
        guard let geometry, let recorded, hasPicture, leavesOutItself else { return hide() }
        let wanted = Shape(
            geometry: geometry, inset: geometry.inset(taking: padding), radius: radius(geometry), roundsEnds: roundsEnds
        )
        if worked?.from != wanted {
            worked = (wanted, geometry.cover(inset: wanted.inset, radius: wanted.radius, margin: Self.margin, roundsEnds: roundsEnds))
        }
        // Gaps that are too narrow leave nothing to cover.
        guard let worked, !worked.path.isEmpty else { return hide() }
        if panel.frame != recorded { panel.setFrame(recorded, display: false) }
        if worked.path != shownPath {
            shownPath = worked.path
            var toLayer = CGAffineTransform(translationX: -recorded.minX, y: -recorded.minY)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = CGRect(origin: .zero, size: recorded.size)
            shape.frame = picture.frame
            // The position is what slides, so the layer is where its path is.
            parts.bounds = picture.frame
            parts.path = worked.path.copy(using: &toLayer)
            CATransaction.commit()
        }
        // Where it is once the Dock has arrived, and how far from there it is now.
        let home = CGPoint(x: parts.bounds.midX, y: parts.bounds.midY)
        let fallback = (away * Self.distance(of: geometry)).rounded()
        self.follower = follower ?? self.follower ?? DockFollower()
        self.follower?.carry(parts, home: home, side: geometry.side, otherwise: fallback)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// How far the Dock's bar reaches in from the screen's edge, which is how far it has to slide to be gone.
    private static func distance(of geometry: DockGeometry) -> CGFloat {
        (geometry.side == .bottom ? geometry.bar.height : geometry.bar.width) + 5
    }

    /// The Dock's part of the screen going by its settings, which is what its places give for a Dock
    /// whose items do not grow under the pointer.
    static func strip(of screen: CGRect, at edge: DockEdge) -> CGRect {
        var edge = edge
        edge.thickness += margin
        return edge.band(of: screen)
    }

    private func hide() {
        follower?.drop()
        if panel.isVisible { panel.orderOut(nil) }
    }

    private func stop() {
        hide()
        guard let stream else { return }
        (self.stream, recorded, hasPicture, shownPath) = (nil, nil, false, nil)
        picture.contents = nil
        Task { try? await stream.stopCapture() }
    }

    // MARK: Recording

    /// The Dock, and what this app has at the Dock: its lines, the colour behind the Dock and the cover.
    /// None of them is behind the Dock.
    private var windowsToLeaveOut: Set<CGWindowID> {
        guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let dock = DockWatcher.dockPID
        let own = ProcessInfo.processInfo.processIdentifier
        let level = Int(CGWindowLevelForKey(.dockWindow))
        var isOurs: [pid_t: Bool] = [own: true]
        var ids = Set(windows.compactMap { window -> CGWindowID? in
            guard let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let owner = window[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            // The wallpaper may be the Dock's too, far below.
            if owner == dock { return layer > 0 ? id : nil }
            guard (level - 1...level + 1).contains(layer) else { return nil }
            // Another copy of this app may be running, with lines of its own.
            if isOurs[owner] == nil {
                isOurs[owner] = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == Bundle.main.bundleIdentifier
            }
            return isOurs[owner] == true ? id : nil
        })
        ids.insert(CGWindowID(panel.windowNumber))
        return ids
    }

    private func keepRecording(_ strip: CGRect, on screen: NSScreen, isQuick: Bool) {
        guard !isChanging else { return }
        let now = ProcessInfo.processInfo.systemUptime
        var ids = leftOut
        let dock = DockWatcher.dockPID
        if dock != checkedDock { (checkedDock, dockSince) = (dock, now) }
        // The Dock gets a new window when it starts again. Looking for it takes a while, so not every time,
        // and seldom while there is a recording, the Dock is away and has been the same for a while:
        // nothing is covered then. A recording that could not start, as with the screen locked, is tried again
        // as rarely as the windows are looked for.
        let isDue = stream == nil || isQuick || now - dockSince < 10
        if now - checkedAt > (isDue ? 2 : 15) {
            checkedAt = now
            ids = windowsToLeaveOut
        } else if stream == nil {
            return
        }
        guard stream == nil || strip != recorded || ids != leftOut || isQuick != self.isQuick else { return }
        isChanging = true
        Task {
            do {
                try await record(strip, on: screen, leavingOut: ids, isQuick: isQuick)
            } catch {
                Self.log.error("recording failed: \(error.localizedDescription, privacy: .public)")
                stream = nil
            }
            isChanging = false
        }
    }

    private func configuration(_ strip: CGRect, on screen: NSScreen, isQuick: Bool) -> SCStreamConfiguration {
        let scale = screen.backingScaleFactor
        let configuration = SCStreamConfiguration()
        // From the top left of the display.
        configuration.sourceRect = CGRect(
            x: strip.minX - screen.frame.minX, y: screen.frame.maxY - strip.maxY, width: strip.width, height: strip.height
        )
        configuration.width = Int((strip.width * scale).rounded())
        configuration.height = Int((strip.height * scale).rounded())
        // As often as the screen is drawn while the Dock is there. While it is away, only so that the picture
        // is not an old one when the Dock comes.
        configuration.minimumFrameInterval = isQuick ? CMTime(value: 1, timescale: 120) : CMTime(value: 1, timescale: 2)
        configuration.queueDepth = 5
        configuration.showsCursor = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.scalesToFit = false
        configuration.captureResolution = .best
        // The cover has to have the colours of what is around it.
        if let name = screen.colorSpace?.cgColorSpace?.name { configuration.colorSpaceName = name }
        return configuration
    }

    private func record(_ strip: CGRect, on screen: NSScreen, leavingOut ids: Set<CGWindowID>, isQuick: Bool) async throws {
        let ownID = CGWindowID(panel.windowNumber)
        if stream == nil || ids != leftOut {
            var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            // A window that was never on the screen may not be among those that can be left out.
            // Nothing is in it yet, so it is not seen.
            if !content.displays.isEmpty, !content.windows.contains(where: { $0.windowID == ownID }) {
                panel.orderFrontRegardless()
                content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            }
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            // No display while the screen is locked or off.
            guard let display = content.displays.first(where: { $0.displayID == number }) ?? content.displays.first else { return }
            let windows = content.windows.filter { ids.contains($0.windowID) }
            let filter = SCContentFilter(display: display, excludingWindows: windows)
            leavesOutItself = windows.contains { $0.windowID == ownID }
            if let stream, strip == recorded {
                try await stream.updateContentFilter(filter)
            } else {
                if let old = stream {
                    stream = nil
                    try? await old.stopCapture()
                }
                // A picture of another part of the screen is of no use.
                (hasPicture, picture.contents) = (false, nil)
                let new = SCStream(filter: filter, configuration: configuration(strip, on: screen, isQuick: isQuick), delegate: self)
                try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
                try await new.startCapture()
                (stream, recorded, self.isQuick) = (new, strip, isQuick)
            }
            leftOut = ids
        }
        if let stream, strip != recorded || isQuick != self.isQuick {
            if strip != recorded { (hasPicture, picture.contents) = (false, nil) }
            try await stream.updateConfiguration(configuration(strip, on: screen, isQuick: isQuick))
            (recorded, self.isQuick) = (strip, isQuick)
        }
    }

    private func show(_ surface: IOSurfaceRef, from stream: ObjectIdentifier) {
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = surface
        CATransaction.commit()
        hasPicture = true
    }

    private func stopped(_ stream: ObjectIdentifier, _ reason: String) {
        Self.log.error("recording stopped: \(reason, privacy: .public)")
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        // Started again when it is next needed.
        (self.stream, hasPicture) = (nil, false)
        hide()
    }
}

extension DockCover: SCStreamOutput, SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Only pictures in which something has changed carry one.
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: status) == .complete,
              let buffer = sampleBuffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return }
        nonisolated(unsafe) let picture = surface
        let id = ObjectIdentifier(stream)
        DispatchQueue.main.async { MainActor.assumeIsolated { self.show(picture, from: id) } }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let id = ObjectIdentifier(stream)
        let reason = error.localizedDescription
        DispatchQueue.main.async { MainActor.assumeIsolated { self.stopped(id, reason) } }
    }
}
