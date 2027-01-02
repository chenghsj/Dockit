import AppKit
import CoreMedia
import ScreenCaptureKit
import os

/// A recording of one strip of the screen, with some windows left out of it. Whoever has it says what is to be
/// recorded and when: `keep` changes the recording there is where that can be done, and starts one where not.
/// What becomes of the pictures, and how often a recording that failed is tried again, is for its owner.
@MainActor
final class StripRecording: NSObject {
    enum Event {
        /// A new picture of the strip.
        case picture(CVPixelBuffer)
        /// The pictures so far are of another part of the screen, and of no use.
        case outdated
        /// The recording could not be started or changed. There is none now.
        case failed
        /// The recording was stopped from outside: by the user, in the system's menu, or by the system. It is
        /// started again when it is next asked for.
        case stopped(byUser: Bool)
    }

    /// Told on the main thread.
    var onEvent: (Event) -> Void = { _ in }

    /// What is recorded, in the coordinates of `NSScreen`. Kept when there is no recording any more, to begin
    /// again with.
    private(set) var strip: CGRect?
    /// The windows that were last asked to be left out.
    private(set) var leftOut: Set<CGWindowID> = []
    /// Whether the owner's window is left out. With it in the recording, the owner would record what it shows.
    private(set) var leavesOutOwn = false
    /// Whether a recording is being started or changed, which takes a moment. Nothing else is begun meanwhile.
    private(set) var isChanging = false
    var isOn: Bool { stream != nil }

    private var stream: SCStream?
    /// What the last recording was made with, or the next will be. Asking the system for all windows and displays
    /// takes longer than anything else about starting one, and is not needed where the same windows are to be left out.
    private var prepared: Prepared?
    private struct Prepared {
        let filter: SCContentFilter
        let leftOut: Set<CGWindowID>
        let leavesOutOwn: Bool
        let screen: CGRect
    }
    /// How many pictures a second there are at most.
    private(set) var rate: Int32 = 0
    private let own: NSWindow
    private let frames: DispatchQueue
    private let log: Logger

    /// `own` is the window that shows what is made of the recording, and so has to be left out of it.
    init(leavingOut own: NSWindow, label: String, log: Logger) {
        self.own = own
        frames = DispatchQueue(label: label, qos: .userInteractive)
        self.log = log
        super.init()
    }

    /// Has `strip` of `screen` recorded without the windows `ids`, with `rate` pictures a second at most.
    /// Nothing happens while that is what is recorded, or while an earlier change is still under way.
    func keep(_ strip: CGRect, on screen: NSScreen, leavingOut ids: Set<CGWindowID>, upTo rate: Int32) {
        guard !isChanging, stream == nil || strip != self.strip || ids != leftOut || rate != self.rate else { return }
        isChanging = true
        Task {
            do {
                try await record(strip, on: screen, leavingOut: ids, upTo: rate)
            } catch {
                log.error("recording failed: \(error.localizedDescription, privacy: .public)")
                // One that could not be changed still records what it did before.
                stop()
                onEvent(.failed)
            }
            isChanging = false
        }
    }

    /// Whether a recording could begin right away.
    var isPrepared: Bool { prepared?.leavesOutOwn == true }

    /// Gets ready for a recording without the windows `ids`, without starting one.
    func prepare(on screen: NSScreen, leavingOut ids: Set<CGWindowID>) {
        guard !isChanging, !isOn else { return }
        isChanging = true
        Task {
            do { prepared = try await made(on: screen, leavingOut: ids) } catch {
                log.error("preparing failed: \(error.localizedDescription, privacy: .public)")
            }
            isChanging = false
        }
    }

    /// Ends the recording. False when there was none, and nothing is forgotten then.
    @discardableResult
    func stop() -> Bool {
        guard let stream else { return false }
        self.stream = nil
        Task { try? await stream.stopCapture() }
        return true
    }

    private func configuration(_ strip: CGRect, on screen: NSScreen, upTo rate: Int32) -> SCStreamConfiguration {
        let scale = screen.backingScaleFactor
        let configuration = SCStreamConfiguration()
        // From the top left of the display.
        configuration.sourceRect = CGRect(
            x: strip.minX - screen.frame.minX, y: screen.frame.maxY - strip.maxY, width: strip.width, height: strip.height
        )
        configuration.width = Int((strip.width * scale).rounded())
        configuration.height = Int((strip.height * scale).rounded())
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: rate)
        configuration.queueDepth = 5
        // The pointer is often at the Dock, and is no part of its bar.
        configuration.showsCursor = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.scalesToFit = false
        configuration.captureResolution = .best
        // What is made of the pictures has to have the colours of what is around it.
        if let name = screen.colorSpace?.cgColorSpace?.name { configuration.colorSpaceName = name }
        return configuration
    }

    private func made(on screen: NSScreen, leavingOut ids: Set<CGWindowID>) async throws -> Prepared? {
        let ownID = CGWindowID(own.windowNumber)
        var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        // A window that was never on the screen may not be among those that can be left out.
        // Nothing is in it yet, so it is not seen.
        if !content.displays.isEmpty, !content.windows.contains(where: { $0.windowID == ownID }) {
            own.orderFrontRegardless()
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        // No display while the screen is locked or off.
        guard let display = content.displays.first(where: { $0.displayID == number }) ?? content.displays.first else { return nil }
        let windows = content.windows.filter { ids.contains($0.windowID) }
        return Prepared(
            filter: SCContentFilter(display: display, excludingWindows: windows), leftOut: ids,
            leavesOutOwn: windows.contains { $0.windowID == ownID }, screen: screen.frame
        )
    }

    private func record(_ strip: CGRect, on screen: NSScreen, leavingOut ids: Set<CGWindowID>, upTo rate: Int32) async throws {
        // To leave out a window more than is asked for does no harm where a recording begins, as it is gone by now.
        if stream == nil, let prepared, prepared.leavesOutOwn, prepared.screen == screen.frame, ids.isSubset(of: prepared.leftOut) {
            try await start(strip, on: screen, with: prepared, upTo: rate)
        } else if stream == nil || ids != leftOut {
            guard let new = try await made(on: screen, leavingOut: ids) else { return }
            prepared = new
            if let stream, strip == self.strip {
                leavesOutOwn = new.leavesOutOwn
                try await stream.updateContentFilter(new.filter)
                leftOut = ids
            } else {
                if let old = stream {
                    stream = nil
                    try? await old.stopCapture()
                }
                try await start(strip, on: screen, with: new, upTo: rate)
            }
        }
        if let stream, strip != self.strip || rate != self.rate {
            if strip != self.strip { onEvent(.outdated) }
            try await stream.updateConfiguration(configuration(strip, on: screen, upTo: rate))
            (self.strip, self.rate) = (strip, rate)
        }
    }

    private func start(_ strip: CGRect, on screen: NSScreen, with prepared: Prepared, upTo rate: Int32) async throws {
        // A picture of another part of the screen is of no use.
        onEvent(.outdated)
        (leavesOutOwn, leftOut) = (prepared.leavesOutOwn, prepared.leftOut)
        let new = SCStream(filter: prepared.filter, configuration: configuration(strip, on: screen, upTo: rate), delegate: self)
        try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
        try await new.startCapture()
        (stream, self.strip, self.rate) = (new, strip, rate)
    }

    private func received(_ picture: CVPixelBuffer, from stream: ObjectIdentifier) {
        // One that was still on its way from a recording that has ended.
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        onEvent(.picture(picture))
    }

    private func stopped(_ stream: ObjectIdentifier, _ reason: String, byUser: Bool) {
        log.error("recording stopped: \(reason, privacy: .public)")
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        self.stream = nil
        onEvent(.stopped(byUser: byUser))
    }
}

extension StripRecording: SCStreamOutput, SCStreamDelegate {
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
        let byUser = (error as? SCStreamError)?.code == .userStopped
        DispatchQueue.main.async { MainActor.assumeIsolated { self.stopped(id, reason, byUser: byUser) } }
    }
}
