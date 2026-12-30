import AppKit
import DockPopup

/// Pictures in a clear window at the Dock that have to be on its items for as long as any of it is seen, as the
/// lines and the marks: they come and go with the Dock, and a `DockFollower` has them slide with it.
@MainActor
final class DockSheet {
    private let window: NSWindow
    private let follower: DockFollower
    /// Has the pictures on it, and is what slides.
    private let rider = CALayer()

    var isVisible: Bool { window.isVisible }
    /// How many pixels a point has where the window is.
    var scale: CGFloat { window.screen?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 2 }

    init(window: NSWindow, follower: DockFollower) {
        self.window = window
        self.follower = follower
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.addSublayer(rider)
    }

    /// Shows `pictures` where they are on the screen with the Dock at its place, or nothing when there are none.
    /// `away` is how much of the Dock is beyond the screen's edge, from 0 to 1, for while it is not followed.
    ///
    /// `draw` puts a picture on a layer of its own, at every call and with the changes to the screen held up. So
    /// whatever takes time is to be done before. The layer may be new, or have had another picture on it.
    func show<Picture>(
        _ pictures: [(picture: Picture, frame: CGRect)], in geometry: DockGeometry, away: Double, draw: (Picture, CALayer) -> Void
    ) {
        lay(pictures, in: geometry, away: away, draw: draw)
        if !pictures.isEmpty, !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() {
        follower.drop(rider)
        if window.isVisible { window.orderOut(nil) }
    }

    /// All of `show` but for bringing the window to the front.
    func lay<Picture>(
        _ pictures: [(picture: Picture, frame: CGRect)], in geometry: DockGeometry, away: Double, draw: (Picture, CALayer) -> Void
    ) {
        guard !pictures.isEmpty else { return hide() }
        // On to the screen's edge, where the pictures go out of sight with the Dock.
        let frame = geometry.reachingEdge(pictures.reduce(CGRect.null) { $0.union($1.frame) })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while (rider.sublayers?.count ?? 0) > pictures.count { rider.sublayers?.last?.removeFromSuperlayer() }
        while (rider.sublayers?.count ?? 0) < pictures.count { rider.addSublayer(CALayer()) }
        // The position is what slides, so the layer is where the window is.
        rider.bounds = CGRect(origin: .zero, size: frame.size)
        for (layer, (picture, place)) in zip(rider.sublayers ?? [], pictures) {
            let place = place.offsetBy(dx: -frame.minX, dy: -frame.minY)
            if layer.frame != place { layer.frame = place }
            draw(picture, layer)
        }
        CATransaction.commit()
        if window.frame != frame { window.setFrame(frame, display: false) }
        // As far from its place as the Dock is from its own, towards the screen's edge that it comes from.
        follower.carry(
            rider, home: CGPoint(x: frame.width / 2, y: frame.height / 2), side: geometry.side,
            otherwise: geometry.distance(away: away)
        )
    }
}
