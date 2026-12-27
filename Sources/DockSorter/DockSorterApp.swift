import AppKit
import DockSorterCore
import SwiftUI

@main
struct DockSorterApp: App {
    static let showsMenuBarIcon = "showsMenuBarIcon"
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: DockModel
    @State private var hover: DockHover
    @State private var lines: DockLines
    @State private var updater = Updater()
    @AppStorage(showsMenuBarIcon) private var showsMenuBarIcon = true

    init() {
        let model = DockModel()
        _model = State(initialValue: model)
        let watcher = DockWatcher()
        _hover = State(initialValue: DockHover(folder: model.groupFolder, watcher: watcher))
        _lines = State(initialValue: DockLines(watcher: watcher, model: model))
    }

    var body: some Scene {
        Window("Dock 分類", id: "main") {
            ContentView(model: model, hover: hover)
                .frame(minWidth: 820, minHeight: 480)
                .background(WindowFinder { delegate.track($0) })
        }
        .defaultSize(width: 1200, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                UpdateCommands(updater: updater)
            }
            CommandGroup(after: .appSettings) {
                Toggle("顯示選單列圖示", isOn: $showsMenuBarIcon)
            }
            CommandGroup(replacing: .saveItem) {
                Button("套用到 Dock") { Task { await model.apply() } }
                    .keyboardShortcut("s")
                    .disabled(!model.canApply)
                Button("重新載入 Dock") { model.reload(force: true) }
                    .keyboardShortcut("r")
            }
        }

        MenuBarExtra("Dock 分類", systemImage: "dock.rectangle", isInserted: $showsMenuBarIcon) {
            MenuBarMenu(model: model, updater: updater)
        }
    }
}

/// Opens apps by category, and brings back the window.
private struct MenuBarMenu: View {
    let model: DockModel
    let updater: Updater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(model.filledCategories) { category in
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
        Button("打開 Dock 分類") {
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("套用到 Dock") { Task { await model.apply() } }.disabled(!model.canApply)
        Divider()
        UpdateCommands(updater: updater)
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

private struct UpdateCommands: View {
    @Bindable var updater: Updater

    var body: some View {
        Button("檢查更新…") { updater.check() }
            .disabled(!updater.canCheck)
        Toggle("自動檢查更新", isOn: $updater.checksAutomatically)
            .disabled(!updater.isAvailable)
    }
}

/// Keeps the app out of the Dock while only its menu bar icon is in use.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private weak var window: NSWindow?

    private var showsMenuBarIcon: Bool {
        UserDefaults.standard.object(forKey: DockSorterApp.showsMenuBarIcon) as? Bool ?? true
    }

    func track(_ window: NSWindow?) {
        guard let window, window !== self.window else { return }
        self.window = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(self, selector: #selector(didShow), name: NSWindow.didBecomeKeyNotification, object: window)
    }

    @objc private func willClose() {
        if showsMenuBarIcon { NSApp.setActivationPolicy(.accessory) }
    }

    @objc private func didShow() {
        NSApp.setActivationPolicy(.regular)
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
