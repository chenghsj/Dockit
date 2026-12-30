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
    private var categoryColors: (colors: [String: NSColor], at: TimeInterval) = ([:], -Double.infinity)
    private let cover: DockCover
    private let ends: DockEnds
    /// Where things were when the Dock was last on the screen, for the time it takes to slide away.
    private var lastShown: (geometry: DockGeometry, at: TimeInterval)?
    /// Whether items are growing under the pointer, and where they were at the last look: they are looked
    /// at again with every move of the pointer, see `watchPointer`.
    /// Whether items are growing under the pointer, and when everything was last looked at for them.
    ///
    /// The Dock moves them some sixty to eighty times a second. It is asked twice as often as the screen is
    /// drawn whether the one under the pointer has moved, which is a single question, and everything is read
    /// and drawn only when it has. The pointer's own moves are no help: this app hears of about twenty of
    /// them a second. Asked a thousand times a second, what is drawn here was still a frame behind the Dock
    /// for one frame in five or so, which is why nothing is drawn right next to an item that has grown:
    /// see `DockGeometry.cover`.
    private var growth: (isOn: Bool, lookedAt: TimeInterval) = (false, -Double.infinity)
    /// How often the items were found moved since `since`, for the log.
    private var looks: (since: TimeInterval, moved: Int) = (0, 0)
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
        cover = DockCover(window: Self.makeWindow(aboveDockBy: 2))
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
        if growth.isOn {
            let now = ProcessInfo.processInfo.systemUptime
            let hasMoved = watcher.hasGrowthMoved
            if hasMoved { looks.moved += 1 }
            if now - looks.since > 1 {
                if looks.moved > 0 { Self.log.info("growth moved=\(self.looks.moved)") }
                looks = (now, 0)
            }
            // Nothing else is looked at until it has, but for the pointer leaving and the like now and then.
            guard hasMoved || now - growth.lookedAt > 1 / 30 else { return schedule(after: 1 / 120, isFast: true) }
        }
        // Something was moved in the Dock itself, which the model only hears of when the app comes to the front.
        if watcher.arrangement != arrangement {
            if arrangement != nil { model.reload() }
            arrangement = watcher.arrangement
        }
        let wantsBlocks = model.appliedSplits && DockCover.isAllowed
        let drawn = model.lines
        // Followed closely while a button is down at the Dock: its size may be changing under the pointer.
        let isDragging = NSEvent.pressedMouseButtons != 0 && watcher.isPointerAtDock
        let tint = model.drawnTint
        let wantsMarks = model.drawsMarks
        let isNeeded = !drawn.isEmpty || tint != nil || wantsBlocks || wantsMarks
        let now = ProcessInfo.processInfo.systemUptime
        // A cover that is not where the gaps are would lie on the items.
        let isSettling = wantsBlocks && now < settlesUntil
        // Items that grow under the pointer are somewhere else with every move of it.
        let isGrowing = isNeeded && watcher.isGrowing
        if isNeeded { watcher.refresh(maxAge: isDragging || isSettling ? 0.05 : 1) }
        if isGrowing { watcher.remeasure() }
        // Only a Dock with gaps can be in blocks. A gap with a thin line in it is left whole, within a block.
        // The gap in front of the running apps sets them apart, and so has no line.
        // With suggested and recent apps the Dock has a line of its own where those begin, which is cut too
        // when the apps without a place are set apart: see `DockModel.trailingGapHalves`.
        let cutsRecents = wantsBlocks && model.drawn.separatesRunning && watcher.showsRecents
        let splits = wantsBlocks
            && (cutsRecents || watcher.arrangement.contains { $0.hasPrefix("spacer:") && $0.hasSuffix("spacer-tile") })
        let lines = splits ? drawn.filter { $0.url != nil } : drawn
        let whole = splits ? lines.compactMap(\.url) : []
        // A block has no line at its edge, as the corners that the cover makes have none. Items that grow
        // under the pointer reach across that edge: the cover is cut to them, see `DockGeometry.grown`.
        let trimsEdge = wantsBlocks
        // Corners that are rounder than the Dock's own are made at its two ends as well, gaps or not.
        // So are corners as round as its own while the edge is covered, or they alone would keep the line.
        let corner = model.drawn.blockCorner
        let roundsEnds = wantsBlocks && (corner > SorterSettings.dockCorner || trimsEdge && corner == SorterSettings.dockCorner)
        let covers = splits || roundsEnds || trimsEdge
        let shown = isNeeded ? watcher.shownGeometry() : nil
        if let shown { lastShown = (shown.geometry, now) }
        growth = (isGrowing, now)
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
            (shown?.geometry ?? (isLeaving ? lastShown?.geometry : nil))?.cut(atRecents: cutsRecents).whole(before: whole),
            edge: watcher.edge, away: away,
            follower: watcher.follower, isOn: covers, isNear: isAbout, stays: shown != nil,
            padding: model.drawn.blockPadding, roundsEnds: roundsEnds, trimsEdge: trimsEdge,
            itemsGrow: watcher.isMagnified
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
        // The lines come and go with the Dock.
        if let geometry = shown?.geometry ?? (isLeaving ? lastShown?.geometry : nil) {
            draw(lines, in: geometry, away: away)
        } else {
            hide()
        }
        self.tint(tint, in: shown?.geometry, away: coming)
        mark(wantsMarks ? shown?.geometry ?? (isLeaving ? lastShown?.geometry : nil) : nil, away: away)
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
        // While items grow, see `growth`.
        schedule(
            after: isGrowing ? 1 / 120 : isSliding || isNear ? 1 / 60 : isFollowing ? 1 / 30 : 1,
            isFast: isNear || isSliding || isGrowing
        )
        // Sent to the screen now, and not when the app next comes to rest: every moment counts.
        if isGrowing { CATransaction.flush() }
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

    /// Marks the apps that are open, the way the Dock's own dots do, between each one and the screen's edge.
    /// `away` is how much of the Dock is beyond the screen's edge, from 0 to 1.
    private func mark(_ geometry: DockGeometry?, away: Double) {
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
        let style = model.drawn.indicator
        if style.tint == .category, now - categoryColors.at > 1 { categoryColors = (model.categoryColors, now) }
        let places = geometry.marks(for: geometry.items.filter { open.paths.contains($0.url.standardizedFileURL.path) }, style: style)
        guard let bounds = places.map(\.frame).reduce(nil, { $0?.union($1) ?? $1 }) else {
            watcher.follower.drop(marks)
            if marksWindow.isVisible { marksWindow.orderOut(nil) }
            return
        }
        // On to the screen's edge, where the marks go out of sight with the Dock. The bar is this far from it.
        let edge: CGFloat = 5
        let bar = geometry.bar
        let frame = switch geometry.side {
        case .bottom: CGRect(x: bounds.minX, y: bar.minY - edge, width: bounds.width, height: bounds.maxY - bar.minY + edge)
        case .left: CGRect(x: bar.minX - edge, y: bounds.minY, width: bounds.maxX - bar.minX + edge, height: bounds.height)
        case .right: CGRect(x: bounds.minX, y: bounds.minY, width: bar.maxX + edge - bounds.minX, height: bounds.height)
        }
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
            case .category: categoryColors.colors[place.url.standardizedFileURL.path] ?? .white
            case .custom(let hex): NSColor(hex: hex) ?? .white
            }
            layer.backgroundColor = color.withAlphaComponent(style.opacity).cgColor
            layer.frame = place.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
            layer.cornerRadius = min(place.frame.width, place.frame.height) / 2
        }
        CATransaction.commit()
        if marksWindow.frame != frame { marksWindow.setFrame(frame, display: false) }
        let thickness = geometry.side == .bottom ? bar.height : bar.width
        watcher.follower.carry(
            marks, home: CGPoint(x: frame.width / 2, y: frame.height / 2), side: geometry.side,
            otherwise: (away * (thickness + edge)).rounded()
        )
        if !marksWindow.isVisible { marksWindow.orderFrontRegardless() }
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
            let center = isAcross ? CGPoint(x: bar.midX, y: middle) : CGPoint(x: middle, y: bar.midY)
            let place = CGRect(x: (center.x - side / 2).rounded(), y: (center.y - side / 2).rounded(), width: side, height: side)
            return (image(for: line, side: side, isAcross: isAcross), place)
        }
        guard !places.isEmpty else { return hide() }
        let bounds = places.map(\.1).reduce(CGRect.null) { $0.union($1) }
        // On to the screen's edge, where the lines go out of sight with the Dock. The bar is this far from it.
        let edge: CGFloat = 5
        let frame = switch geometry.side {
        case .bottom: CGRect(x: bounds.minX, y: bounds.minY - edge, width: bounds.width, height: bounds.height + edge)
        case .left: CGRect(x: bounds.minX - edge, y: bounds.minY, width: bounds.width + edge, height: bounds.height)
        case .right: CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width + edge, height: bounds.height)
        }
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
            otherwise: (away * (side + edge)).rounded()
        )
        show()
    }

    /// `isAcross` turns the line on its side, for a Dock at the left or right of the screen.
    private func image(for line: DockModel.Line, side: CGFloat, isAcross: Bool) -> NSImage {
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
