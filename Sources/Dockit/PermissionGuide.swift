import AppKit
import DockitCore
import SwiftUI

/// How Accessibility is given, step by step, in a small panel beside the window of the system's settings. That is
/// where the steps are taken, and this app's own window may be behind it by then.
///
/// It goes by nothing but where that window is, which any app may ask. Which step the user is at is not shown:
/// it could only be guessed from how large the windows of the system's settings are.
@MainActor
final class PermissionGuide {
    static let shared = PermissionGuide()
    private static let settings = "com.apple.systempreferences"

    private var panel: NSPanel?
    private var following: Task<Void, Never>?

    /// What there is to say, by how the permission stands.
    enum Stage {
        case steps
        /// It was given for some apps only, and has to be given once more.
        case partly
        /// Given, and some of it counts once the app is opened again.
        case reopening
        case done

        init(_ standing: Permissions.Standing, readsDock: Bool, for use: Permissions.Use) {
            self = switch standing {
            case .missing: .steps
            case .partly: use == .readingDock && readsDock ? .done : .partly
            case .needsReopening: .reopening
            case .given: .done
            }
        }

        @MainActor static func now(for use: Permissions.Use) -> Self {
            Self(Permissions.shared.accessibility, readsDock: Permissions.shared.readsDock, for: use)
        }

        var isGiven: Bool { self == .reopening || self == .done }
    }

    /// Shows as soon as the window of the system's settings does.
    func show(for use: Permissions.Use) {
        close()
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let content = GuideHostingView(rootView: GuideView(use: use) { [weak self] in self?.close() })
        panel.contentView = content
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setAccessibilityLabel(String(localized: "允許 \(AppIdentity.name)", bundle: .shown))
        self.panel = panel
        following = Task { [weak self] in await self?.follow(panel, content, use) }
    }

    func close() {
        following?.cancel()
        following = nil
        panel?.close()
        panel = nil
    }

    /// Keeps the panel beside the window until the system's settings are quit.
    private func follow(_ panel: NSPanel, _ content: NSView, _ use: Permissions.Use) async {
        // They take a while to open, and longer where the system's request shows first and they are opened from it.
        // Once they were there, one look that does not find them is not the end of them.
        var goneAt = ContinuousClock.now + .seconds(60)
        var movedAt = ContinuousClock.now
        while !Task.isCancelled {
            let now = ContinuousClock.now
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.settings).first
            let window = app.flatMap { Self.window(of: $0.processIdentifier) }
            if app != nil { goneAt = now + .seconds(3) } else if now > goneAt {
                // Quit right after the permission was given: that is still to be said.
                Permissions.shared.look(at: use)
                if !Stage.now(for: use).isGiven { return close() }
            }
            let size = content.fittingSize
            if let window, let screen = Self.screen(of: window) {
                let frame = CGRect(origin: Self.origin(of: size, beside: window, on: screen), size: size)
                if frame != panel.frame {
                    panel.setFrame(frame, display: true)
                    panel.invalidateShadow()
                    movedAt = now
                }
            }
            // Not over another app that the user has gone to. Without a place yet, it has never shown.
            let shows = panel.frame.width > 0 && (window != nil || app == nil) && Self.isInFront
            if shows != panel.isVisible { if shows { panel.orderFrontRegardless() } else { panel.orderOut(nil) } }
            // Closely while the window is being moved.
            try? await Task.sleep(for: now - movedAt < .seconds(0.5) ? .milliseconds(16) : .milliseconds(150))
        }
    }

    /// Whether the user is at the system's settings or at this app. The system asks for the password in a process
    /// that is no app of its own.
    private static var isInFront: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular else { return true }
        return app.bundleIdentifier == settings || app == .current
    }

    /// The window itself, and none of what it asks, which are smaller windows of their own.
    private static func window(of process: pid_t) -> CGRect? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let frames = all.compactMap { window -> CGRect? in
            guard window[kCGWindowOwnerPID] as? pid_t == process, window[kCGWindowLayer] as? Int == 0,
                  let bounds = window[kCGWindowBounds] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        guard var frame = frames.max(by: { $0.width * $0.height < $1.width * $1.height }), let main = NSScreen.screens.first else { return nil }
        // Counted from the top of the first screen, and here from its bottom.
        frame.origin.y = main.frame.maxY - frame.maxY
        return frame
    }

    /// The room on the screen that most of the window is on.
    private static func screen(of window: CGRect) -> CGRect? {
        func shared(_ screen: NSScreen) -> CGFloat {
            let both = screen.frame.intersection(window)
            return both.isNull ? 0 : both.width * both.height
        }
        return NSScreen.screens.max { shared($0) < shared($1) }?.visibleFrame
    }

    /// Right of the window, or left of it where there is no room. With room on neither side it lies on the
    /// window's lower left corner, where there are only the names of other pages.
    static func origin(of size: CGSize, beside window: CGRect, on screen: CGRect) -> CGPoint {
        let gap = 12.0
        var origin = CGPoint(x: window.maxX + gap, y: window.maxY - size.height)
        if origin.x + size.width > screen.maxX { origin.x = window.minX - gap - size.width }
        if origin.x < screen.minX { origin = CGPoint(x: window.minX + gap, y: window.minY + gap) }
        return CGPoint(
            x: max(screen.minX, min(origin.x, screen.maxX - size.width)),
            y: max(screen.minY, min(origin.y, screen.maxY - size.height))
        )
    }
}

/// Its buttons work at the first click, though the app is not the one in front.
private final class GuideHostingView: NSHostingView<GuideView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct GuideView: View {
    let use: Permissions.Use
    let close: () -> Void
    /// The steps were not enough for a while.
    @State private var takesLong = false

    private var steps: [String] {
        guard #available(macOS 27.3, *) else {
            return [String(localized: "在系統設定的清單裡打開 \(AppIdentity.name)。", bundle: .shown)]
        }
        return [
            String(localized: "按「+」，選 \(AppIdentity.name)", bundle: .shown),
            localized("選「覆蓋系統防護」"),
            localized("確認警告，輸入密碼"),
        ]
    }

    var body: some View {
        let stage = PermissionGuide.Stage.now(for: use)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                Text("允許 \(AppIdentity.name)").font(.headline)
                Spacer(minLength: 0)
                Button("關閉訊息", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("關閉訊息")
            }
            switch stage {
            case .steps:
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if steps.count > 1 {
                            Text(verbatim: "\(index + 1)").font(.caption.bold()).monospacedDigit()
                                .frame(width: 18, height: 18)
                                .background(.quaternary, in: .circle)
                        }
                        Text(step).fixedSize(horizontal: false, vertical: true)
                    }
                }
                note(String(localized: "\(AppIdentity.name) 只用它讀取 Dock 的位置，和告訴 Dock 滑鼠在哪裡。", bundle: .shown))
                if takesLong { note(String(localized: "清單裡已經有 \(AppIdentity.name) 卻沒有作用時，先移除再加一次。", bundle: .shown)) }
            case .partly:
                Text("只允許部分 app")
                note(String(localized: "在清單裡選 \(AppIdentity.name)，按「−」移除，再按「+」加一次，改選「覆蓋系統防護」。", bundle: .shown))
            case .reopening:
                given
                note(localized("子群組開著時讓 Dock 留著，要重新開啟這個 app 後才有作用。"))
                HStack {
                    Spacer(minLength: 0)
                    Button("稍後", action: close)
                    Button("重新開啟") { AppLanguage.reopen() }.buttonStyle(.borderedProminent)
                }
            case .done:
                given
            }
        }
        .padding(14)
        .frame(width: 270, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator) }
        .environment(\.locale, AppLanguage.shared.locale)
        .task {
            await Permissions.shared.watch(use)
            // The one counts before the other.
            for use in [Permissions.Use.readingDock, .tellingDock] { Permissions.shared.look(at: use) }
        }
        .task {
            try? await Task.sleep(for: .seconds(45))
            takesLong = true
        }
        .task(id: stage) {
            guard stage == .done else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { close() }
        }
    }

    private var given: some View {
        Label("已允許", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
    }
}
