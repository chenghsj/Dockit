import AppKit
import SwiftUI

/// Shows one group's apps beside the Dock.
@MainActor
public final class PopupPresenter {
    private var panel: NSPanel?
    private var state = PopupState()
    /// The visible part, in screen coordinates. Nil while nothing is shown.
    public private(set) var frame: CGRect?
    /// The way to the popup from the item in the Dock, which is some distance away from it: as wide as the item,
    /// so that the items next to it are not part of it.
    private var way: CGRect?

    /// Whether a point is on the popup, or on the way to it from its item in the Dock.
    public func reaches(_ point: CGPoint, margin: CGFloat = 0) -> Bool {
        [frame, way].contains { $0?.insetBy(dx: -margin, dy: -margin).contains(point) ?? false }
    }

    static func way(from anchor: CGRect, to frame: CGRect, side: DockEdge.Side) -> CGRect {
        let both = frame.union(anchor)
        // Only the side counts here, and any screen does to go there and back.
        let axes = DockAxes(side: side, screen: both)
        let item = axes.atDock(anchor)
        return axes.onScreen(axes.atDock(both).along(from: item.start, to: item.end))
    }
    public var didClose: (() -> Void)?
    /// Tests look at what a click opens here, in place of really opening it.
    var opens: ((GroupContents.App) -> Void)?
    var window: NSWindow? { panel }
    var frames: [Int: CGRect] { state.frames }
    func point(at place: CGPoint?) { state.pointer = place }

    public init() {}

    /// A popup that is closing is given this, to tell it from one that is open.
    /// Read back as a number of less precision, so the two are compared with room between them.
    private static let closingAlpha = 0.9

    /// Whether Dockit or a group's own app already shows a popup, so that a second one does not cover it.
    public static var isShownByAnotherApp: Bool { isShown { $0.hasPrefix("local.docksorter.") } }

    /// Whether Dockit itself shows a popup, as it does while the pointer is over a group.
    public static var isShownBySorter: Bool { isShown { $0 == PopupController.sorterIdentifier } }

    private static func isShown(by owner: (String) -> Bool) -> Bool {
        let own = ProcessInfo.processInfo.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains { window in
            // One that is fading away does not count.
            guard window[kCGWindowLayer] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)),
                  window[kCGWindowAlpha] as? Double ?? 1 > (1 + Self.closingAlpha) / 2,
                  let pid = window[kCGWindowOwnerPID] as? pid_t, pid != own else { return false }
            return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map(owner) ?? false
        }
    }

    /// `anchor` is the group's place in the Dock. Without `takesFocus`, typing continues in the current app.
    /// `leavesNameRoom` puts the popup beyond the name that the Dock shows for the group, when that name
    /// cannot be kept from showing.
    public func show(
        _ contents: GroupContents, anchor: CGRect, edge: DockEdge = .current, takesFocus: Bool = false,
        leavesNameRoom: Bool = true
    ) {
        removePanel()
        let state = PopupState()
        self.state = state
        let origin: UnitPoint = switch edge.side {
        case .bottom: .bottom
        case .left: .leading
        case .right: .trailing
        }
        let view = PopupHostingView(rootView: PopupView(contents: contents, state: state, anchor: origin) { [weak self] in
            self?.open($0)
        })
        view.moved = { state.pointer = $0 }
        view.clicked = { [weak self] point in
            guard let index = state.frames.first(where: { $0.value.contains(point) })?.key,
                  contents.apps.indices.contains(index) else { return }
            self?.open(contents.apps[index])
        }
        let margin = PopupView.margin
        let outer = view.fittingSize
        let size = CGSize(width: outer.width - 2 * margin, height: outer.height - 2 * margin)
        let center = CGPoint(x: anchor.midX, y: anchor.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main
        let frame = edge.popupFrame(size: size, anchor: anchor, screen: screen?.frame ?? anchor,
                                    nameRoom: leavesNameRoom ? edge.nameRoom(for: contents.name) : 0)

        let panel = PopupPanel(contentRect: frame.insetBy(dx: -margin, dy: -margin),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        self.panel = panel
        self.frame = frame
        way = Self.way(from: anchor, to: frame, side: edge.side)
        if takesFocus { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        withAnimation(.spring(duration: 0.24, bounce: 0.25)) { state.isShown = true }
    }

    public func close() {
        guard let panel else { return }
        self.panel = nil
        frame = nil
        way = nil
        panel.ignoresMouseEvents = true
        panel.alphaValue = Self.closingAlpha
        withAnimation(.easeOut(duration: 0.12)) { state.isShown = false }
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            panel.close()
        }
        didClose?()
    }

    /// Without animation, because another one takes its place.
    private func removePanel() {
        panel?.close()
        panel = nil
        frame = nil
        way = nil
    }

    private func open(_ app: GroupContents.App) {
        close()
        if let opens { return opens(app) }
        guard let url = app.url else { return NSSound.beep() }
        // Asking only to open it changes the desktop but can leave the app behind the one in use,
        // since this app is either not the active one or stays active itself.
        let running = NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.standardizedFileURL == url.standardizedFileURL
        }
        if let running { Self.bringForward(running) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { opened, _ in
            guard let opened else { return }
            Task { @MainActor in Self.bringForward(opened) }
        }
    }

    private static func bringForward(_ app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        app.activate(from: .current, options: [.activateAllWindows])
    }
}

private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class PopupHostingView: NSHostingView<PopupView> {
    var moved: ((CGPoint?) -> Void)?
    var clicked: ((CGPoint) -> Void)?
    private var pressed: CGPoint?

    /// From the top left, like SwiftUI.
    private func place(of event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y)
    }

    override func mouseDown(with event: NSEvent) {
        pressed = place(of: event)
    }

    override func mouseUp(with event: NSEvent) {
        let point = place(of: event)
        // Not after dragging away.
        if let pressed, abs(pressed.x - point.x) < 12, abs(pressed.y - point.y) < 12 { clicked?(point) }
        pressed = nil
    }

    // The first click must already open an app.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["popup"] != nil { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: ["popup": true]
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        moved?(place(of: event))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        moved?(nil)
    }
}
