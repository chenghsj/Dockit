import AppKit
import DockPopup
import DockitCore
import os

/// Draws thin lines in the Dock's gaps between categories. The Dock has no such lines of its own,
/// so they are in a clear window on top of it. Follows the Dock for all that this app shows at it:
/// the lines, the colour behind it, and the cover that makes it look like separate blocks.
@MainActor
final class DockLines {
    private let watcher: DockWatcher
    private let model: DockModel
    private let window: NSWindow
    /// Under the Dock, whose bar lets a colour behind it show through.
    private let tintWindow: NSWindow
    private let cover: DockCover
    private let ends: DockEnds
    /// Where things were when the Dock was last on the screen, for the time it takes to slide away.
    private var lastShown: (geometry: DockGeometry, at: TimeInterval)?
    /// When the Dock was first found to be leaving.
    private var leftAt: TimeInterval?
    /// Where the pointer was when this last looked.
    private var lastPointer = CGPoint.zero
    /// Whether the Dock has said that it is at its place, since it came.
    private var hasArrived = false
    /// Until when the Dock's items may still be moving to new places, after an app has come or gone.
    private var settlesUntil = -Double.infinity
    private var monitor: Any?
    private var timer: Timer?
    private var images: [String: NSImage] = [:]
    private static let log = Logger(subsystem: "local.docksorter.app", category: "lines")
    private var lastState = ""
    private var arrangement: [String]?

    init(watcher: DockWatcher, model: DockModel) {
        self.watcher = watcher
        self.model = model
        // Only a panel like this one can show over another app's full screen window.
        // Right above the Dock, and below its menus.
        window = Self.makeWindow(aboveDockBy: 1)
        tintWindow = Self.makeWindow(aboveDockBy: -1)
        tintWindow.contentView?.wantsLayer = true
        tintWindow.contentView?.layer?.cornerCurve = .continuous
        cover = DockCover(window: Self.makeWindow(aboveDockBy: 1))
        ends = DockEnds(window: Self.makeWindow(aboveDockBy: 1))
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            // Running apps make the Dock wider.
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        DockWatcher.afterLaunch { [weak self] in self?.watchPointer() }
        schedule(after: 0, isFast: false)
    }

    private func watchPointer() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isFast, self.watcher.isPointerAtDock else { return }
                self.schedule(after: 0, isFast: true)
            }
        }
    }

    private static func makeWindow(aboveDockBy steps: Int) -> NSWindow {
        // Only a panel like this one can show over another app's full screen window.
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.canHide = false
        window.animationBehavior = .none
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + steps)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.setAccessibilityElement(false)
        window.contentView = NSView()
        return window
    }

    // MARK: Following

    private var isFast: Bool { timer?.isValid == true && timer?.userInfo as? Bool == true }

    @objc private func appsChanged() {
        settlesUntil = ProcessInfo.processInfo.systemUptime + 1.5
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
        // Something was moved in the Dock itself, which the model only hears of when the app comes to the front.
        if watcher.arrangement != arrangement {
            if arrangement != nil { model.reload() }
            arrangement = watcher.arrangement
        }
        let wantsBlocks = model.settings.splitsDock && DockCover.isAllowed
        let drawn = model.lines
        // Followed closely while a button is down at the Dock: its size may be changing under the pointer.
        let isDragging = NSEvent.pressedMouseButtons != 0 && watcher.isPointerAtDock
        let tint = model.dockTint
        let isNeeded = !drawn.isEmpty || tint != nil || wantsBlocks
        let now = ProcessInfo.processInfo.systemUptime
        // A cover that is not where the gaps are would lie on the items.
        let isSettling = wantsBlocks && now < settlesUntil
        if isNeeded { watcher.refresh(maxAge: isDragging || isSettling ? 0.05 : watcher.followingAge) }
        // Only a Dock with gaps can be in blocks. They are set apart by the gaps alone: a line in a gap
        // would be under the cover.
        let splits = wantsBlocks && watcher.arrangement.contains { $0.hasPrefix("spacer:") && $0.hasSuffix("spacer-tile") }
        let lines = splits ? [] : drawn
        // Corners that are rounder than the Dock's own are made at its two ends as well, gaps or not.
        let corner = model.settings.blockCorner
        let roundsEnds = wantsBlocks && corner > SorterSettings.dockCorner
        let covers = splits || roundsEnds
        let shown = isNeeded ? watcher.shownGeometry() : nil
        if let shown { lastShown = (shown.geometry, now) }
        // The Dock slides away once the pointer has left it, and gives no sign of that but where it says it is.
        // What is drawn here is seen a little later than the Dock at the place it gives.
        let followed = isNeeded ? watcher.followedAway(ahead: 0.015) : nil
        let reach = lastShown.map { ($0.geometry.side == .bottom ? $0.geometry.bar.height : $0.geometry.bar.width) + 5 }
        var isLeaving = false
        if shown == nil, watcher.isHiding, let last = lastShown, let reach {
            if let followed {
                // Still there for as long as any of it is, and a moment more: it is seen later than it says.
                let isThere = followed < reach && now - last.at < 0.3
                if isThere { lastShown?.at = now }
                isLeaving = isThere || now - last.at < 0.05
            } else {
                isLeaving = now - last.at < watcher.slideTime + 0.1
            }
        }
        // The pointer left between the last look and this one. Halfway is the closest guess.
        if !isLeaving { leftAt = nil } else if leftAt == nil { leftAt = lastShown.map { ($0.at + now) / 2 } ?? now }
        // How much of the Dock is beyond the screen's edge. Without its word, as far as can be told from the time
        // since it came or since the pointer left.
        let told = shown != nil
            ? shown?.away ?? 0
            : leftAt.map { DockSlide.away(leavingFor: now - $0, duration: watcher.slideTime) } ?? 0
        let away = followed.flatMap { followed in reach.map { min(Double(followed / $0), 1) } } ?? told
        let isAbout = shown != nil || isLeaving || watcher.isPointerAtDock || watcher.isHeld
        cover.update(
            shown?.geometry ?? (isLeaving ? lastShown?.geometry : nil), edge: watcher.edge, away: away,
            follower: watcher.follower, isOn: covers, isNear: isAbout,
            padding: model.settings.blockPadding, roundsEnds: roundsEnds
        ) { Self.cornerRadius(of: $0, share: corner) }
        // The Dock is asked where it is while it may set off or is on its way: when the pointer calls it or moves
        // where it may leave it, and until it has come to rest.
        let pointer = NSEvent.mouseLocation
        let mayMove = shown != nil || isLeaving || watcher.isPointerAtEdge
        // Once it has come to rest it stays, until the pointer moves.
        if shown == nil { hasArrived = false } else if let followed { hasArrived = followed <= 0 }
        if isNeeded, mayMove, pointer != lastPointer || followed.map({ $0 > 0 }) ?? !hasArrived { watcher.follow() }
        lastPointer = pointer
        // Corners that are less round than the Dock's own need more of its bar at the two ends. Not while items
        // grow under the pointer, as the bar is then never where it was a moment ago.
        let coming = shown == nil ? 0 : away
        ends.update(
            shown?.geometry, edge: watcher.edge, away: coming,
            isOn: wantsBlocks && corner < SorterSettings.dockCorner && !watcher.isMagnified,
            isNear: isAbout,
            corner: corner, ownCorner: SorterSettings.dockCorner
        )
        // The lines come up with the Dock.
        if let shown { draw(lines, in: shown.geometry, away: coming) } else { hide() }
        self.tint(tint, in: shown?.geometry, away: coming)
        let isSliding = shown != nil && away > 0 || isLeaving
        let state = "lines=\(lines.count) splits=\(splits) geometry=\(watcher.geometry != nil) shown=\(shown != nil) visible=\(window.isVisible)"
        if state != lastState {
            lastState = state
            Self.log.info("\(state, privacy: .public)")
        }
        // Keep up while the Dock is about to come or go, and save energy otherwise.
        // As often as the screen is drawn: a start seen late shows as lines that lag behind the Dock.
        let isNear = isNeeded && watcher.isHiding && (watcher.isPointerAtDock || watcher.isHeld)
        // The monitor does not hear of the pointer while this app is in front, so the pointer is looked at instead.
        // A colour being picked is followed as well.
        let isWatching = isNeeded && (watcher.isHiding || tint != nil) && NSApp.isActive
        let isFollowing = isWatching || (covers && (isLeaving || isSettling))
        schedule(after: isSliding || isNear ? 1 / 60 : isFollowing ? 1 / 30 : 1, isFast: isNear || isSliding)
    }

    private func hide() {
        if window.isVisible { window.orderOut(nil) }
    }

    private func show() {
        if !window.isVisible { window.orderFrontRegardless() }
    }

    // MARK: Drawing

    private func tint(_ color: NSColor?, in geometry: DockGeometry?, away: Double) {
        guard let color, let geometry, let layer = tintWindow.contentView?.layer else {
            if tintWindow.isVisible { tintWindow.orderOut(nil) }
            return
        }
        let bar = geometry.bar
        let thickness = geometry.side == .bottom ? bar.height : bar.width
        let distance = (away * (thickness + 5)).rounded()
        let frame = switch geometry.side {
        case .bottom: bar.offsetBy(dx: 0, dy: -distance)
        case .left: bar.offsetBy(dx: -distance, dy: 0)
        case .right: bar.offsetBy(dx: distance, dy: 0)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = color.cgColor
        layer.cornerRadius = Self.cornerRadius(of: geometry)
        CATransaction.commit()
        if tintWindow.frame != frame { tintWindow.setFrame(frame, display: false) }
        if !tintWindow.isVisible { tintWindow.orderFrontRegardless() }
    }

    /// As round as `share` of the Dock's thickness, which to begin with is what the Dock's own corners are.
    private static func cornerRadius(of geometry: DockGeometry, share: CGFloat = SorterSettings.dockCorner) -> CGFloat {
        (geometry.side == .bottom ? geometry.bar.height : geometry.bar.width) * share
    }

    /// `away` is how much of the Dock is still beyond the screen's edge, from 0 to 1.
    private func draw(_ lines: [DockModel.Line], in geometry: DockGeometry, away: Double) {
        let paths = geometry.items.map(\.url.standardizedFileURL.path)
        let isAcross = geometry.side != .bottom
        let bar = geometry.bar
        let side = (isAcross ? bar.width : bar.height).rounded()
        let places: [(NSImage, CGRect)] = lines.compactMap { line in
            let middle: CGFloat
            if let url = line.url {
                guard let index = paths.firstIndex(of: url.standardizedFileURL.path),
                      let gap = index > 0
                        ? geometry.gap(between: geometry.items[index - 1].frame, and: geometry.items[index].frame)
                        : geometry.gap(before: geometry.items[index].frame)
                else { return nil }
                middle = gap
            } else {
                guard let gap = geometry.runningGap else { return nil }
                middle = gap
            }
            let center = isAcross ? CGPoint(x: bar.midX, y: middle) : CGPoint(x: middle, y: bar.midY)
            let place = CGRect(x: (center.x - side / 2).rounded(), y: (center.y - side / 2).rounded(), width: side, height: side)
            return (image(for: line, side: side, isAcross: isAcross), place)
        }
        guard !places.isEmpty, let view = window.contentView else { return hide() }
        let bounds = places.map(\.1).reduce(CGRect.null) { $0.union($1) }
        // Towards the screen's edge that the Dock comes from.
        let distance = (away * (side + 5)).rounded()
        let frame = switch geometry.side {
        case .bottom: bounds.offsetBy(dx: 0, dy: -distance)
        case .left: bounds.offsetBy(dx: -distance, dy: 0)
        case .right: bounds.offsetBy(dx: distance, dy: 0)
        }
        while view.subviews.count > places.count { view.subviews.last?.removeFromSuperview() }
        while view.subviews.count < places.count {
            let imageView = NSImageView()
            imageView.imageScaling = .scaleAxesIndependently
            view.addSubview(imageView)
        }
        if window.frame != frame { window.setFrame(frame, display: false) }
        for (subview, (image, place)) in zip(view.subviews, places) {
            guard let imageView = subview as? NSImageView else { continue }
            let frame = place.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            if imageView.image !== image { imageView.image = image }
            if imageView.frame != frame { imageView.frame = frame }
        }
        show()
    }

    /// `isAcross` turns the line on its side, for a Dock at the left or right of the screen.
    private func image(for line: DockModel.Line, side: CGFloat, isAcross: Bool) -> NSImage {
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let key = "\(line.style.look(for: line.category)) \(side) \(scale) \(isAcross)"
        if let image = images[key] { return image }
        if images.count > 100 { images = [:] }
        var image = HelperApps.dividerIcon(line.style, before: line.category, points: side, sizes: [Int(side * scale)])
        image.size = NSSize(width: side, height: side)
        if isAcross {
            let upright = image
            image = NSImage(size: upright.size, flipped: false) { rect in
                let turn = NSAffineTransform()
                turn.translateX(by: rect.midX, yBy: rect.midY)
                turn.rotate(byDegrees: 90)
                turn.translateX(by: -rect.midX, yBy: -rect.midY)
                turn.concat()
                upright.draw(in: rect)
                return true
            }
        }
        images[key] = image
        return image
    }
}
