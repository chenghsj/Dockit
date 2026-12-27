import AppKit
import DockPopup
import DockSorterCore
import os

/// Draws thin lines in the Dock's gaps between categories. The Dock has no such lines of its own,
/// so they are in a clear window on top of it.
@MainActor
final class DockLines {
    private let watcher: DockWatcher
    private let model: DockModel
    private let window: NSWindow
    private var monitor: Any?
    private var timer: Timer?
    private var images: [String: NSImage] = [:]
    private static let log = Logger(subsystem: "local.docksorter.app", category: "lines")
    private var lastState = ""

    init(watcher: DockWatcher, model: DockModel) {
        self.watcher = watcher
        self.model = model
        // Only a panel like this one can show over another app's full screen window.
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (window as? NSPanel)?.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.canHide = false
        window.animationBehavior = .none
        // Right above the Dock, and below its menus.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.setAccessibilityElement(false)
        window.contentView = NSView()
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            // Running apps make the Dock wider.
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isFast, self.watcher.isPointerNearDock else { return }
                self.schedule(after: 0, isFast: true)
            }
        }
        schedule(after: 0, isFast: false)
    }

    // MARK: Following

    private var isFast: Bool { timer?.isValid == true && timer?.userInfo as? Bool == true }

    @objc private func appsChanged() {
        watcher.refresh(maxAge: 0)
        schedule(after: 0, isFast: false)
    }

    private func schedule(after delay: TimeInterval, isFast: Bool) {
        timer?.invalidate()
        let timer = Timer(timeInterval: delay, target: self, selector: #selector(tick), userInfo: isFast, repeats: false)
        timer.tolerance = isFast ? 0 : delay / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func tick() {
        let lines = model.lines
        if !lines.isEmpty { watcher.refresh() }
        let geometry = lines.isEmpty ? nil : watcher.settledGeometry()
        if let geometry { draw(lines, in: geometry) } else { hide() }
        let state = "lines=\(lines.count) geometry=\(watcher.geometry != nil) settled=\(geometry != nil) visible=\(window.isVisible)"
        if state != lastState {
            lastState = state
            Self.log.info("\(state, privacy: .public)")
        }
        // Keep up while the Dock is about to come or go, and save energy otherwise.
        let isNear = !lines.isEmpty && watcher.isHiding && watcher.isPointerNearDock
        schedule(after: isNear ? 1 / 30 : 1, isFast: isNear)
    }

    private func hide() {
        if window.isVisible { window.orderOut(nil) }
    }

    private func show() {
        if !window.isVisible { window.orderFrontRegardless() }
    }

    // MARK: Drawing

    private func draw(_ lines: [DockModel.Line], in geometry: DockGeometry) {
        let paths = geometry.items.map(\.url.standardizedFileURL.path)
        let side = geometry.bar.height.rounded()
        let places: [(NSImage, CGRect)] = lines.compactMap { line in
            guard let index = paths.firstIndex(of: line.url.standardizedFileURL.path), index > 0,
                  let x = Self.gap(between: geometry.items[index - 1].frame, and: geometry.items[index].frame) else { return nil }
            let place = CGRect(x: (x - side / 2).rounded(), y: (geometry.bar.midY - side / 2).rounded(), width: side, height: side)
            return (image(for: line, side: side), place)
        }
        guard !places.isEmpty, let view = window.contentView else { return hide() }
        let bounds = places.map(\.1).reduce(CGRect.null) { $0.union($1) }
        while view.subviews.count > places.count { view.subviews.last?.removeFromSuperview() }
        while view.subviews.count < places.count {
            let imageView = NSImageView()
            imageView.imageScaling = .scaleAxesIndependently
            view.addSubview(imageView)
        }
        if window.frame != bounds { window.setFrame(bounds, display: false) }
        for (subview, (image, place)) in zip(view.subviews, places) {
            guard let imageView = subview as? NSImageView else { continue }
            let frame = place.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            if imageView.image !== image { imageView.image = image }
            if imageView.frame != frame { imageView.frame = frame }
        }
        show()
    }

    /// The middle of the room between two neighbours. Nil when they touch, as the gap is not in the Dock yet.
    nonisolated static func gap(between before: CGRect, and after: CGRect) -> CGFloat? {
        after.minX - before.maxX > 8 ? (before.maxX + after.minX) / 2 : nil
    }

    private func image(for line: DockModel.Line, side: CGFloat) -> NSImage {
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let key = "\(line.style.look(for: line.category)) \(side) \(scale)"
        if let image = images[key] { return image }
        if images.count > 100 { images = [:] }
        let image = HelperApps.dividerIcon(line.style, before: line.category, points: side, sizes: [Int(side * scale)])
        image.size = NSSize(width: side, height: side)
        images[key] = image
        return image
    }
}
