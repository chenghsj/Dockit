import AppKit
import DockPopup
import Testing
@testable import Dockit

/// What is on a sheet and where, with a window that is never brought to the front.
@MainActor @Suite struct DockSheetTests {
    private let window: NSWindow
    private let sheet: DockSheet

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSView()
        sheet = DockSheet(window: window, follower: DockFollower())
    }

    /// A bar 60 thick, so that the Dock reaches 65 in from the screen's edge.
    private func dock(at side: DockEdge.Side, thickness: CGFloat = 60) -> DockGeometry {
        DockGeometry(measure: DockMeasure(start: 262, length: 400, thickness: thickness, places: []), side: side, endsWithGap: false,
                     screen: CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    private func lay(_ frames: [CGRect], at side: DockEdge.Side = .bottom, thickness: CGFloat = 60, away: Double = 0) {
        let dock = dock(at: side, thickness: thickness)
        sheet.lay(frames.enumerated().map { (picture: "\($0)", frame: $1) }, in: dock, away: away) { $1.name = $0 }
    }

    private var rider: CALayer? { window.contentView?.layer?.sublayers?.first }
    private var pictures: [CALayer] { rider?.sublayers ?? [] }

    @Test func theSheetReachesFromThePicturesToTheScreensEdge() {
        lay([CGRect(x: 300, y: 20, width: 10, height: 30), CGRect(x: 400, y: 10, width: 10, height: 30)])
        #expect(window.frame == CGRect(x: 300, y: 0, width: 110, height: 50))
        #expect(pictures.map(\.frame) == [CGRect(x: 0, y: 20, width: 10, height: 30), CGRect(x: 100, y: 10, width: 10, height: 30)])
        #expect(pictures.map(\.name) == ["0", "1"])
        #expect(rider?.frame == CGRect(x: 0, y: 0, width: 110, height: 50))
        // At the right of the screen the edge is there.
        lay([CGRect(x: 1870, y: 300, width: 30, height: 10)], at: .right)
        #expect(window.frame == CGRect(x: 1870, y: 300, width: 50, height: 10))
        #expect(pictures.map(\.frame) == [CGRect(x: 0, y: 0, width: 30, height: 10)])
        #expect(!sheet.isVisible)
    }

    @Test func layersAreKeptForAsManyPicturesAsThereAre() {
        let frames = [300, 400, 500].map { CGRect(x: $0, y: 20, width: 10, height: 30) }
        lay(frames)
        let (first, frame) = (pictures, window.frame)
        lay(frames)
        #expect(pictures.elementsEqual(first, by: ===) && window.frame == frame && pictures.map(\.frame.minX) == [0, 100, 200])
        lay([frames[0]])
        #expect(pictures.count == 1 && pictures[0] === first[0] && window.frame.width == 10)
        lay(frames)
        #expect(pictures.count == 3 && pictures.map(\.name) == ["0", "1", "2"])
        // With nothing to show, the window stays where it was.
        lay([])
        #expect(window.frame == frame && !sheet.isVisible)
    }

    @Test func picturesSlideAsFarAsTheDockWhileItIsNotFollowed() {
        let sides: [(side: DockEdge.Side, frame: CGRect, x: CGFloat, y: CGFloat)] = [
            (.bottom, CGRect(x: 300, y: 10, width: 10, height: 30), 0, -33), (.left, CGRect(x: 10, y: 300, width: 30, height: 10), -33, 0),
            (.right, CGRect(x: 1880, y: 300, width: 30, height: 10), 33, 0),
        ]
        for (side, frame, x, y) in sides {
            // Half of 65 points, in whole ones. The window stays, and what is on it goes.
            lay([frame], at: side, away: 0.5)
            #expect(rider?.frame.origin == CGPoint(x: x, y: y))
            let there = window.frame
            lay([frame], at: side)
            #expect(rider?.frame.origin == .zero && window.frame == there)
        }
        // The Dock's own distance: three quarters of 65.6 points, and not of 66.
        lay([sides[0].frame], thickness: 60.6, away: 0.75)
        #expect(rider?.frame.origin == CGPoint(x: 0, y: -49))
    }
}
