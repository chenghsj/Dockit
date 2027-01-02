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
    private let lines: DockSheet
    /// Marks for open apps, where those are this app's and not the Dock's own dots.
    private let marks: DockSheet
    /// Under the Dock, whose bar lets a colour behind it show through.
    private let tintWindow: NSWindow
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
    private static let log = Logger(subsystem: "local.docksorter.app", category: "lines")
    private var lastState = ""
    private var arrangement: [String]?
    private var rest = DockRest()
    private var extras = SettledExtras()
    /// Before this the gaps are not tidied, as windows were minimized when it was last tried.
    private var tidiesFrom = -Double.infinity

    init(watcher: DockWatcher, model: DockModel) {
        self.watcher = watcher
        self.model = model
        // Only a panel like this one can show over another app's full screen window.
        // Right above the Dock, and below its menus.
        lines = DockSheet(window: Self.makeWindow(aboveDockBy: 1), follower: watcher.follower)
        tintWindow = Self.makeWindow(aboveDockBy: -1)
        marks = DockSheet(window: Self.makeWindow(aboveDockBy: 1), follower: watcher.follower)
        tintWindow.contentView?.wantsLayer = true
        tintWindow.contentView?.layer?.cornerCurve = .continuous
        // Above the ends: where those give the Dock more bar, the cover takes the line at its edge away again.
        cover = DockCover(window: Self.makeWindow(aboveDockBy: 2), follower: watcher.follower)
        ends = DockEnds(window: Self.makeWindow(aboveDockBy: 1))
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            // Running apps make the Dock wider.
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        DockWatcher.afterLaunch { [weak self] in
            self?.watchPointer()
            FrontChanges.listen { self?.frontChanged() }
        }
        model.openApps = { [weak watcher] in watcher?.openApps }
        schedule(DockPace(wait: 0, isFast: false))
    }

    private func watchPointer() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            // Where the pointer was, and not where it is by now: it may only touch the edge between two looks.
            let place = event.window == nil ? event.locationInWindow : NSEvent.mouseLocation
            let isDrag = event.type == .leftMouseDragged
            MainActor.assumeIsolated {
                guard let self else { return }
                if isDrag { self.cover.pointerDragged() }
                // Followed closely already, or about to look.
                guard !self.isFast else { return self.watcher.notePointer(at: place) }
                guard self.watcher.isPointerAtDock || self.watcher.isPointerComing else { return }
                self.watcher.notePointer(at: place)
                // Right away, but no more often than the screen is drawn however often the pointer is heard of:
                // near a Dock that is away, every move comes here.
                let wait = self.lookedAt + 1 / 60 - ProcessInfo.processInfo.systemUptime
                self.schedule(DockPace(wait: max(wait, 0), isFast: true))
            }
        }
    }

    /// All windows may be about to be shown side by side, and the Dock with them.
    private func frontChanged() {
        watcher.frontChanged()
        if !isFast { schedule(DockPace(wait: 0, isFast: true)) }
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
        DockSpace.take(window)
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
        let blocks = BlockLook(drawing.look, isAllowed: model.maySplitDock && Permissions.shared.mayRecordScreen)
        let tint = drawing.look.tint
        let drawsMarks = model.applied.drawsMarks
        let needs = DockNeeds(
            hasTint: tint != nil, hasLines: !drawing.lines.isEmpty || drawsMarks, hasBlocks: blocks.isOn,
            isSettling: ProcessInfo.processInfo.systemUptime < settlesUntil
        )
        if !needs.any { watcher.refreshArrangement() }
        let scene = watcher.look(for: needs)
        lookedAt = scene.time
        let rests = tidyGaps(scene, isKnown: needs.any)
        let slide = scene.slide
        // What the blocks come to on this Dock: where it is cut, and which of the lines are still drawn.
        let cut = blocks.drawn(drawing.lines, showsRecents: scene.showsRecents, arrangement: scene.arrangement)
        cover.update(scene, blocks, cut)
        watcher.follow(scene)
        ends.update(scene, blocks)
        // The lines come and go with the Dock, and are ready for it before it comes.
        if let geometry = slide.carried {
            draw(cut.lines, in: geometry, away: slide.carriedAway)
        } else {
            lines.hide()
        }
        self.tint(tint, in: slide.shown, away: slide.coming)
        mark(drawsMarks ? slide.carried : nil, drawing, away: slide.carriedAway)
        let state = "lines=\(cut.lines.count) splits=\(cut.splits) geometry=\(watcher.geometry != nil) shown=\(slide.shown != nil) visible=\(lines.isVisible)"
        if state != lastState {
            lastState = state
            Self.log.info("\(state, privacy: .public)")
        }
        var pace = DockPace.after(scene, needs, covers: cut.covers, isAppActive: NSApp.isActive)
        if let rests, rests > 0 { pace.wait = min(pace.wait, rests) }
        // A Dock that is away is looked at once a second, and the recording would go on until then.
        if cover.isRecording || ends.isRecording, !scene.isToRecord { pace.wait = min(pace.wait, DockCover.afterwards / 2) }
        schedule(pace)
        // Sent to the screen now, and not when the app next comes to rest: every moment counts.
        if scene.isGrowing { CATransaction.flush() }
    }

    /// Has the gaps tidied that are wrong in the Dock, once that has been away for a while. Tells how much longer that
    /// takes. Nil with nothing to tidy, or while the Dock is not away. `isKnown` is whether the Dock is looked at.
    private func tidyGaps(_ scene: DockScene, isKnown: Bool) -> TimeInterval? {
        let mayTidyEnd = DockWatcher.mayTidyEnd
        if model.applied.mayTidyEnd != mayTidyEnd { model.applied.mayTidyEnd = mayTidyEnd }
        rest.note(scene, isKnown: isKnown && Permissions.shared.mayReadDock, isLeftAlone: watcher.isLeftAlone)
        let hasExtras = extras.note(model.applied.followsExtras ? watcher.hasExtras() : nil, at: scene.time)
        // In this order: whether there is something to tidy takes working the arrangement out.
        guard scene.time >= tidiesFrom, let rests = rest.remaining(at: scene.time), model.canTidyGaps(hasExtras: hasExtras) else { return nil }
        if rests == 0 {
            Task {
                await model.tidyGaps(hasExtras: hasExtras) { [weak self, watcher] in
                    // The Dock shows the open apps to switch between while ⌘ is down.
                    guard watcher.isLeftAlone, !NSEvent.modifierFlags.contains(.command) else { return false }
                    guard hasExtras == nil || watcher.hasExtras(isFresh: true) == hasExtras else { return false }
                    guard watcher.mayStartAgain else {
                        self?.tidiesFrom = scene.time + 5
                        return false
                    }
                    Self.log.notice("tidying gaps extras=\(hasExtras.map(String.init) ?? "unsettled", privacy: .public)")
                    return true
                }
            }
        }
        return rests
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
        guard let geometry else { return marks.hide() }
        let now = ProcessInfo.processInfo.systemUptime
        // An app can also turn into one that the Dock shows as open, or stop being one, while it runs.
        if now - open.at > 1 {
            let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
            open = (Set(apps.compactMap { $0.bundleURL?.standardizedFileURL.path }), now)
        }
        let style = drawing.look.indicator
        let places = geometry.marks(for: geometry.items.filter { open.paths.contains($0.path) }, style: style)
        let pictures = places.map { place in
            let color: NSColor = switch style.tint {
            case .gray: NSColor(white: 0.5, alpha: 1)
            case .white: .white
            case .black: .black
            case .category: drawing.colors[place.path].flatMap { Self.categoryColors[$0] } ?? .white
            case .custom(let hex): NSColor(hex: hex) ?? .white
            }
            return (picture: color.withAlphaComponent(style.opacity).cgColor, frame: place.frame)
        }
        marks.show(pictures, in: geometry, away: away) { color, layer in
            layer.backgroundColor = color
            layer.cornerRadius = min(layer.bounds.width, layer.bounds.height) / 2
        }
    }

    /// `away` is how much of the Dock is still beyond the screen's edge, from 0 to 1.
    private func draw(_ shown: [DockLine], in geometry: DockGeometry, away: Double) {
        let pictures = geometry.places(of: shown).map { line, frame in
            (picture: image(for: line, side: frame.width, isAcross: geometry.side != .bottom), frame: frame)
        }
        guard !pictures.isEmpty else { return lines.hide() }
        // Asked once, and before the changes to the screen are held up.
        let scale = lines.scale
        lines.show(pictures, in: geometry, away: away) { image, layer in
            guard layer.contents as AnyObject? !== image else { return }
            layer.contents = image
            layer.contentsScale = scale
        }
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
