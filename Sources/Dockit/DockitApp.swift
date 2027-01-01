import AppKit
import DockitCore
import SwiftUI

struct DockitApp: App {
    static let showsMenuBarIcon = "showsMenuBarIcon"
    static let hidesDockIcon = "hidesDockIcon"
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: DockModel
    @State private var hover: DockHover
    @State private var lines: DockLines
    @State private var updater = Updater()
    @State private var state = WindowState()
    @AppStorage(showsMenuBarIcon) private var showsMenuBarIcon = true
    @AppStorage(AppAppearance.key) private var appearance: AppAppearance?

    init() {
        let model = DockModel()
        _model = State(initialValue: model)
        let watcher = DockWatcher()
        _hover = State(initialValue: DockHover(folder: model.groupFolder, watcher: watcher))
        _lines = State(initialValue: DockLines(watcher: watcher, model: model))
        AppDelegate.model = model
        Task { await model.arrangeDockAgain() }
    }

    var body: some Scene {
        Window(AppIdentity.name, id: "main") {
            ContentView(model: model, hover: hover, updater: updater, state: state)
                .environment(\.locale, AppLanguage.shared.locale)
                .frame(minWidth: 820, minHeight: 480)
                .preferredColorScheme(appearance?.colorScheme ?? SystemAppearance.shared.colorScheme)
                .background(WindowFinder { delegate.track($0) })
        }
        .defaultSize(width: 1200, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("檢查更新…") { updater.check() }.disabled(!updater.canCheck)
            }
            CommandGroup(replacing: .saveItem) {
                Button("套用到 Dock") { Task { await model.apply() } }
                    .keyboardShortcut("s")
                    .disabled(!model.canApply)
                Button("放棄變更") { model.discardChanges() }
                    .keyboardShortcut("r")
                    .disabled(!model.canDiscard)
            }
            ArrangeCommands(model: model, state: state)
            PageCommands(state: state)
        }

        MenuBarExtra(isInserted: $showsMenuBarIcon) {
            MenuBarMenu(model: model, lines: lines, updater: updater, state: state)
                .environment(\.locale, AppLanguage.shared.locale)
        } label: {
            Image(nsImage: MenuBarIcon.image).accessibilityLabel(AppIdentity.name)
        }
    }
}

/// What is about the app as a whole: its window, its settings, new versions, and quitting. Apps are opened
/// from the Dock itself, and what waits for "apply" is applied where it was changed. Blocks can be turned off for
/// the time of a film, which has to be quick.
private struct MenuBarMenu: View {
    let model: DockModel
    let lines: DockLines
    let updater: Updater
    let state: WindowState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("打開 \(AppIdentity.name)") { show() }
        Divider()
        if model.settings.splitsDock, model.applied.drawnThings.contains(.blocks) {
            Toggle("顯示區塊", isOn: Binding { BlockSwitch.shared.isOn } set: {
                BlockSwitch.shared.isOn = $0
                lines.lookAgain()
            })
            Divider()
        }
        Button("設定…") {
            state.showsSettings = true
            show()
        }
        Button("檢查更新…") {
            // Sparkle's window would open behind the others as well.
            AppDelegate.comeForward()
            updater.check()
        }
        .disabled(!updater.canCheck)
        Divider()
        Button("結束") { NSApp.terminate(nil) }
    }

    private func show() {
        openWindow(id: "main")
        AppDelegate.showWindowed()
    }
}

/// The pages of the window, in the View menu, and the settings where every app has them.
private struct PageCommands: Commands {
    let state: WindowState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            // The page that was open last, like the switch in the toolbar.
            Button("設定…") { show(state.settingsPage) }.keyboardShortcut(",")
        }
        CommandGroup(before: .toolbar) {
            Button(WindowPage.arrange.menuName) { show(.arrange) }.keyboardShortcut("1")
            Divider()
            ForEach(Array(WindowPage.settings.enumerated()), id: \.offset) { index, page in
                Button(page.menuName) { show(page) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 2)")))
            }
            Divider()
        }
    }

    /// The window may be closed while the app is still in the menu bar.
    private func show(_ page: WindowPage) {
        state.page = page
        openWindow(id: "main")
    }
}

/// Keeps the app out of the Dock while only its menu bar icon is in use.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var model: DockModel?
    private static weak var shownWindow: NSWindow?
    private weak var window: NSWindow?
    /// Until when the app comes back by itself if the system puts it behind the others.
    private static var staysInFrontUntil: Date?

    /// With a window open the app is in the Dock, unless its icon is to stay out of it.
    static func showWindowed() {
        let hides = UserDefaults.standard.bool(forKey: DockitApp.hidesDockIcon)
        let policy: NSApplication.ActivationPolicy = hides ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return comeForward() }
        // Leaving the Dock takes the window off the screen and puts the app behind the others. That arrives
        // a moment later, up to 0.13 s and sometimes twice, and until then the app still counts as active,
        // so that asking to come forward does nothing. `didResignActive` asks again when it happens.
        staysInFrontUntil = hides ? Date(timeIntervalSinceNow: 0.5) : nil
        NSApp.setActivationPolicy(policy)
        DispatchQueue.main.async {
            shownWindow?.makeKeyAndOrderFront(nil)
            comeForward()
        }
    }

    /// Puts the app in front of the others. Asking the system for that with `activate()` is only granted
    /// while the app has no window yet: with the main window or the settings open behind another app,
    /// the other one opened from the menu bar stayed behind as well.
    static func comeForward() { NSApp.activate(ignoringOtherApps: true) }

    func applicationDidResignActive(_ notification: Notification) {
        guard let until = Self.staysInFrontUntil, until > .now else { return }
        Self.comeForward()
    }

    /// Opening the app again brings back its window. Out of the Dock, that does not happen by itself.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows, let window else { return true }
        window.makeKeyAndOrderFront(nil)
        Self.showWindowed()
        return false
    }

    private var showsMenuBarIcon: Bool {
        UserDefaults.standard.object(forKey: DockitApp.showsMenuBarIcon) as? Bool ?? true
    }

    func track(_ window: NSWindow?) {
        guard let window, window !== self.window else { return }
        self.window = window
        Self.shownWindow = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(self, selector: #selector(didShow), name: NSWindow.didBecomeKeyNotification, object: window)
    }

    @objc private func willClose() {
        Self.staysInFrontUntil = nil
        if showsMenuBarIcon { NSApp.setActivationPolicy(.accessory) }
    }

    @objc private func didShow() { Self.showWindowed() }

    func applicationDidFinishLaunching(_ notification: Notification) { AppIcon.apply() }

    /// For an app that ends only to open again right away.
    static var leavesDockArranged = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Self.leavesDockArranged, let model = Self.model, model.settings.leavesDockPlain else { return .terminateNow }
        Task {
            await model.makeDockPlain()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    // Without the icon there would be no way back to a running app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !showsMenuBarIcon }
}

private struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    final class Finder: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found?(window)
        }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.found = found
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}
