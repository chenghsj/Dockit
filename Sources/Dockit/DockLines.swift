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
    /// Marks for open apps, where those are this app's and not the Dock's own dots.
    private let marksWindow: NSWindow
    /// Has the marks on it, and slides with the Dock like the lines.
    private let marks = CALayer()
    /// Where the apps are that are open now, and since when that is known.
    private var open: (paths: Set<String>, at: TimeInterval) = ([], -Double.infinity)
    private static let categoryColors = Dictionary(uniqueKeysWithValues: CategoryColor.allCases.map { ($0, NSColor($0.color)) })
    private let cover: DockCover
    private let ends: DockEnds
    /// Until when the Dock's items may still be moving to new places, after an app has come or gone.
    private var settlesUntil = -Double.infinity
    /// When this last looked.
    private var lookedAt = -Double.infinity
    private var monitor: Any?
    private var timer: Timer?
    private var images: [String: NSImage] = [:]
    /// Has the lines on it, and slides with the Dock: see `DockFollower`.
    private let rider = CALayer()
    private static let log = Logger(subsystem: "local.docksorter.app", category: "lines")
    private var lastState = ""
    private var arrangement: [String]?

    init(watcher: DockWatcher, model: DockModel) {
        self.watcher = watcher
        self.model = model
        // Only a panel like this one can show over another app's full screen window.
        // Right above the Dock, and below its menus.
        window = Self.makeWindow(aboveDockBy: 1)
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.addSublayer(rider)
        tintWindow = Self.makeWindow(aboveDockBy: -1)
        marksWindow = Self.makeWindow(aboveDockBy: 1)
        marksWindow.contentView?.wantsLayer = true
        marksWindow.contentView?.layer?.addSublayer(marks)
        tintWindow.contentView?.wantsLayer = true
        tintWindow.contentView?.layer?.cornerCurve = .continuous
        // Above the ends: where those give the Dock more bar, the cover takes the line at its edge away again.
        cover = DockCover(window: Self.makeWindow(aboveDockBy: 2), follower: watcher.follower)
        ends = DockEnds(window: Self.makeWindow(aboveDockBy: 1))
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            // Running apps make the Dock wider.
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        DockWatcher.afterLaunch { [weak self] in self?.watchPointer() }
        schedule(DockPace(wait: 0, isFast: false))
    }

    private func watchPointer() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            // Where the pointer was, and not where it is by now: it may only touch the edge between two looks.
            let place = event.window == nil ? event.locationInWindow : NSEvent.mouseLocation
            MainActor.assumeIsolated {
                guard let self else { return }
                // Followed closely already, or about to look.
                guard !self.isFast else { return self.watcher.notePointer(at: place) }
                guard self.watcher.isPointerAtDock else { return }
                self.watcher.notePointer(at: place)
                // Right away, but no more often than the screen is drawn however often the pointer is heard of:
                // near a Dock that is away, every move comes here.
                let wait = self.lookedAt + 1 / 60 - ProcessInfo.processInfo.systemUptime
                self.schedule(DockPace(wait: max(wait, 0), isFast: true))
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
        schedule(DockPace(wait: 0, isFast: false))
    }

    private func schedule(_ pace: DockPace) {
        timer?.invalidate()
        let timer = Timer(timeInterval: pace.wait, target: self, selector: #selector(tick), userInfo: pace.isFast, repeats: false)
        timer.tolerance = pace.isFast ? 0 : pace.wait / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func tick() {
        guard watcher.hasNews else { return schedule(DockPace(wait: 1 / 120, isFast: true)) }
        // Something was moved in the Dock itself, which the model only hears of when the app comes to the front.
        if watcher.arrangement != arrangement {
            if arrangement != nil { model.reload() }
            arrangement = watcher.arrangement
        }
        // As last applied: what is chosen in the window since waits.
        let drawing = model.applied.drawing
        let blocks = BlockLook(drawing.look, isAllowed: Permissions.shared.mayRecordScreen)
        let tint = drawing.look.tint
        let drawsMarks = model.applied.drawsMarks
        let needs = DockNeeds(
            hasTint: tint != nil, hasLines: !drawing.lines.isEmpty || drawsMarks, hasBlocks: blocks.isOn,
            isSettling: ProcessInfo.processInfo.systemUptime < settlesUntil
        )
        let scene = watcher.look(for: needs)
        lookedAt = scene.time
        let slide = scene.slide
        // What the blocks come to on this Dock: where it is cut, and which of the lines are still drawn.
        let cut = blocks.drawn(drawing.lines, showsRecents: scene.showsRecents, arrangement: scene.arrangement)
        cover.update(scene, blocks, cut)
        watcher.follow(scene)
        ends.update(scene, blocks)
        // The lines come and go with the Dock.
        if let geometry = slide.places {
            draw(cut.lines, in: geometry, away: slide.away)
        } else {
            hide()
        }
        self.tint(tint, in: slide.shown, away: slide.coming)
        mark(drawsMarks ? slide.places : nil, drawing, away: slide.away)
        let state = "lines=\(cut.lines.count) splits=\(cut.splits) geometry=\(watcher.geometry != nil) shown=\(slide.shown != nil) visible=\(window.isVisible)"
        if state != lastState {
            lastState = state
            Self.log.info("\(state, privacy: .public)")
        }
        schedule(.after(scene, needs, covers: cut.covers, isAppActive: NSApp.isActive))
        // Sent to the screen now, and not when the app next comes to rest: every moment counts.
        if scene.isGrowing { CATransaction.flush() }
    }

    private func hide() {
        watcher.follower.drop(rider)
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
        let frame = geometry.slid(geometry.bar, away: away)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = color.cgColor
        layer.cornerRadius = geometry.thickness * DockLook.dockCorner
        CATransaction.commit()
        if tintWindow.frame != frame { tintWindow.setFrame(frame, display: false) }
        if !tintWindow.isVisible { tintWindow.orderFrontRegardless() }
    }

    /// Marks the apps that are open, the way the Dock's own dots do, between each one and the screen's edge.
    /// `away` is how much of the Dock is beyond the screen's edge, from 0 to 1.
    private func mark(_ geometry: DockGeometry?, _ drawing: DockDrawing, away: Double) {
        guard let geometry else {
            watcher.follower.drop(marks)
            if marksWindow.isVisible { marksWindow.orderOut(nil) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        // An app can also turn into one that the Dock shows as open, or stop being one, while it runs.
        if now - open.at > 1 {
            let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
            open = (Set(apps.compactMap { $0.bundleURL?.standardizedFileURL.path }), now)
        }
        let style = drawing.look.indicator
        let places = geometry.marks(for: geometry.items.filter { open.paths.contains($0.url.standardizedFileURL.path) }, style: style)
        guard let bounds = places.map(\.frame).reduce(nil, { $0?.union($1) ?? $1 }) else {
            watcher.follower.drop(marks)
            if marksWindow.isVisible { marksWindow.orderOut(nil) }
            return
        }
        // On to the screen's edge, where the marks go out of sight with the Dock.
        let frame = geometry.reachingEdge(bounds)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while (marks.sublayers?.count ?? 0) > places.count { marks.sublayers?.last?.removeFromSuperlayer() }
        while (marks.sublayers?.count ?? 0) < places.count { marks.addSublayer(CALayer()) }
        marks.bounds = CGRect(origin: .zero, size: frame.size)
        for (layer, place) in zip(marks.sublayers ?? [], places) {
            let color: NSColor = switch style.tint {
            case .gray: NSColor(white: 0.5, alpha: 1)
            case .white: .white
            case .black: .black
            case .category: drawing.colors[place.url.standardizedFileURL.path].flatMap { Self.categoryColors[$0] } ?? .white
            case .custom(let hex): NSColor(hex: hex) ?? .white
            }
            layer.backgroundColor = color.withAlphaComponent(style.opacity).cgColor
            layer.frame = place.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
            layer.cornerRadius = min(place.frame.width, place.frame.height) / 2
        }
        CATransaction.commit()
        if marksWindow.frame != frame { marksWindow.setFrame(frame, display: false) }
        watcher.follower.carry(
            marks, home: CGPoint(x: frame.width / 2, y: frame.height / 2), side: geometry.side,
            otherwise: geometry.distance(away: away)
        )
        if !marksWindow.isVisible { marksWindow.orderFrontRegardless() }
    }

    /// `away` is how much of the Dock is still beyond the screen's edge, from 0 to 1.
    private func draw(_ lines: [DockLine], in geometry: DockGeometry, away: Double) {
        let paths = geometry.items.map(\.url.standardizedFileURL.path)
        let isAcross = geometry.side != .bottom
        let bar = geometry.axes.atDock(geometry.bar)
        let side = geometry.thickness.rounded()
        let places: [(NSImage, CGRect)] = lines.compactMap { line in
            let middle: CGFloat
            if let url = line.url {
                // The line stays clear of the items on both sides, wherever in its gap it is put.
                let reach = (line.style.shape == .dot ? line.style.thickness + 1 : line.style.thickness / 2) + 2
                guard let index = paths.firstIndex(of: url.standardizedFileURL.path),
                      let gap = index > 0
                        ? geometry.gap(
                            between: geometry.items[index - 1].frame, and: geometry.items[index].frame, at: line.position,
                            margin: reach
                        )
                        : geometry.gap(before: geometry.items[index].frame, at: line.position, margin: reach)
                else { return nil }
                middle = gap
            } else {
                guard let gap = geometry.runningGap else { return nil }
                middle = gap
            }
            let center = geometry.axes.point(along: middle, inwards: bar.near + bar.depth / 2)
            let place = CGRect(x: (center.x - side / 2).rounded(), y: (center.y - side / 2).rounded(), width: side, height: side)
            return (image(for: line, side: side, isAcross: isAcross), place)
        }
        guard !places.isEmpty else { return hide() }
        let bounds = places.map(\.1).reduce(CGRect.null) { $0.union($1) }
        // On to the screen's edge, where the lines go out of sight with the Dock.
        let frame = geometry.reachingEdge(bounds)
        let scale = window.screen?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while (rider.sublayers?.count ?? 0) > places.count { rider.sublayers?.last?.removeFromSuperlayer() }
        while (rider.sublayers?.count ?? 0) < places.count { rider.addSublayer(CALayer()) }
        // The position is what slides, so the layer is where the window is.
        rider.bounds = CGRect(origin: .zero, size: frame.size)
        for (layer, (image, place)) in zip(rider.sublayers ?? [], places) {
            let frame = place.offsetBy(dx: -frame.minX, dy: -frame.minY)
            if layer.contents as AnyObject? !== image {
                layer.contents = image
                layer.contentsScale = scale
            }
            if layer.frame != frame { layer.frame = frame }
        }
        CATransaction.commit()
        if window.frame != frame { window.setFrame(frame, display: false) }
        // As far from its place as the Dock is from its own, towards the screen's edge that it comes from.
        watcher.follower.carry(
            rider, home: CGPoint(x: frame.width / 2, y: frame.height / 2), side: geometry.side,
            otherwise: (away * (side + DockGeometry.barMargin)).rounded()
        )
        show()
    }

    /// `isAcross` turns the line on its side, for a Dock at the left or right of the screen.
    private func image(for line: DockLine, side: CGFloat, isAcross: Bool) -> NSImage {
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let key = "\(line.style.look(for: line.category)) \(side) \(scale) \(isAcross)"
        if let image = images[key] { return image }
        if images.count > 100 { images = [:] }
        let image = HelperApps.dividerIcon(
            line.style, before: line.category, points: side, sizes: [Int(side * scale)], isAcross: isAcross
        )
        image.size = NSSize(width: side, height: side)
        images[key] = image
        return image
    }
}
