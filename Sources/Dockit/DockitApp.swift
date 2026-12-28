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
        Window("Dockit", id: "main") {
            ContentView(model: model, state: state)
                .frame(minWidth: 820, minHeight: 480)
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
        }

        Settings {
            SettingsView(model: model, hover: hover, updater: updater)
        }

        MenuBarExtra(isInserted: $showsMenuBarIcon) {
            MenuBarMenu(model: model)
        } label: {
            Image(nsImage: MenuBarIcon.image).accessibilityLabel("Dockit")
        }
    }
}

/// Opens apps by category, in the order of the Dock, and brings back the window.
/// What is a setting is left to the Settings window.
private struct MenuBarMenu: View {
    let model: DockModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(model.expandedCategories + model.collapsedCategories) { category in
            Menu {
                openers(model.looseTiles(in: category.id))
                ForEach(model.groups(in: category.id)) { group in
                    Menu(group.name) { openers(model.tiles(in: group)) }
                }
            } label: {
                Label(category.name, systemImage: category.symbol)
            }
        }
        Divider()
        Button("打開 Dockit") {
            openWindow(id: "main")
            AppDelegate.showWindowed()
        }
        Button("套用到 Dock") { Task { await model.apply() } }.disabled(!model.canApply)
        Button("設定…") {
            // Only in the menu bar, the app is behind the others.
            NSApp.activate()
            openSettings()
        }
        Divider()
        Button("結束") { NSApp.terminate(nil) }
    }

    private func openers(_ tiles: [DockTile]) -> some View {
        ForEach(tiles) { tile in
            Button { model.open(tile) } label: {
                Label { Text(tile.label) } icon: { Image(nsImage: menuIcon(for: tile)) }
            }
        }
    }

    /// Menus show images at their full size.
    private func menuIcon(for tile: DockTile) -> NSImage {
        let icon = model.icon(for: tile).copy() as? NSImage ?? NSImage()
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }
}

/// Keeps the app out of the Dock while only its menu bar icon is in use.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var model: DockModel?
    private static weak var shownWindow: NSWindow?
    private weak var window: NSWindow?

    /// With a window open the app is in the Dock, unless its icon is to stay out of it.
    static func showWindowed() {
        let hides = UserDefaults.standard.bool(forKey: DockitApp.hidesDockIcon)
        let policy: NSApplication.ActivationPolicy = hides ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return NSApp.activate() }
        NSApp.setActivationPolicy(policy)
        // Leaving the Dock takes the window off the screen and puts the app behind the others.
        DispatchQueue.main.async {
            shownWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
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
        if showsMenuBarIcon { NSApp.setActivationPolicy(.accessory) }
    }

    @objc private func didShow() { Self.showWindowed() }

    func applicationDidFinishLaunching(_ notification: Notification) { AppIcon.apply() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, model.settings.leavesDockPlain else { return .terminateNow }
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
