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
        /// The system has stopped the recording. It is started again when it is next asked for.
        case stopped
    }

    /// Told on the main thread.
    var onEvent: (Event) -> Void = { _ in }

    /// What is recorded, in the coordinates of `NSScreen`. Kept when a recording fails or is stopped by the
    /// system, to begin again with: only `stop` forgets it.
    private(set) var strip: CGRect?
    /// The windows that were last asked to be left out.
    private(set) var leftOut: Set<CGWindowID> = []
    /// Whether the owner's window is left out. With it in the recording, the owner would record what it shows.
    private(set) var leavesOutOwn = false
    /// Whether a recording is being started or changed, which takes a moment. Nothing else is begun meanwhile.
    private(set) var isChanging = false
    var isOn: Bool { stream != nil }

    private var stream: SCStream?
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
                stream = nil
                onEvent(.failed)
            }
            isChanging = false
        }
    }

    /// Ends the recording. False when there was none, and nothing is forgotten then.
    @discardableResult
    func stop() -> Bool {
        guard let stream else { return false }
        (self.stream, strip) = (nil, nil)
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

    private func record(_ strip: CGRect, on screen: NSScreen, leavingOut ids: Set<CGWindowID>, upTo rate: Int32) async throws {
        let ownID = CGWindowID(own.windowNumber)
        if stream == nil || ids != leftOut {
            var content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            // A window that was never on the screen may not be among those that can be left out.
            // Nothing is in it yet, so it is not seen.
            if !content.displays.isEmpty, !content.windows.contains(where: { $0.windowID == ownID }) {
                own.orderFrontRegardless()
                content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            }
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            // No display while the screen is locked or off.
            guard let display = content.displays.first(where: { $0.displayID == number }) ?? content.displays.first else { return }
            let windows = content.windows.filter { ids.contains($0.windowID) }
            let filter = SCContentFilter(display: display, excludingWindows: windows)
            leavesOutOwn = windows.contains { $0.windowID == ownID }
            if let stream, strip == self.strip {
                try await stream.updateContentFilter(filter)
            } else {
                if let old = stream {
                    stream = nil
                    try? await old.stopCapture()
                }
                // A picture of another part of the screen is of no use.
                onEvent(.outdated)
                let new = SCStream(filter: filter, configuration: configuration(strip, on: screen, upTo: rate), delegate: self)
                try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
                try await new.startCapture()
                (stream, self.strip, self.rate) = (new, strip, rate)
            }
            leftOut = ids
        }
        if let stream, strip != self.strip || rate != self.rate {
            if strip != self.strip { onEvent(.outdated) }
            try await stream.updateConfiguration(configuration(strip, on: screen, upTo: rate))
            (self.strip, self.rate) = (strip, rate)
        }
    }

    private func received(_ picture: CVPixelBuffer, from stream: ObjectIdentifier) {
        // One that was still on its way from a recording that has ended.
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        onEvent(.picture(picture))
    }

    private func stopped(_ stream: ObjectIdentifier, _ reason: String) {
        log.error("recording stopped: \(reason, privacy: .public)")
        guard let current = self.stream, ObjectIdentifier(current) == stream else { return }
        self.stream = nil
        onEvent(.stopped)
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
        DispatchQueue.main.async { MainActor.assumeIsolated { self.stopped(id, reason) } }
    }
}
