import DockitCore
import SwiftUI

extension CategoryColor {
    var color: Color {
        switch self {
        case .blue: .blue
        case .teal: .teal
        case .mint: .mint
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .purple: .purple
        case .indigo: .indigo
        case .brown: .brown
        case .gray: .gray
        }
    }
}

struct ContentView: View {
    let model: DockModel
    let hover: DockHover
    let updater: Updater
    @Bindable var state: WindowState
    @Environment(\.undoManager) private var undoManager
    @State private var confirmsOriginal = false
    @State private var restoring: DockBackup?
    @State private var unused: UnusedFiles?

    var body: some View {
        VStack(spacing: 0) {
            DockPreview(model: model, state: state)
            Divider()
            ZStack {
                // Kept while the settings are in its place, only out of sight and out of reach: putting all
                // the apps on the board again took the main thread a good part of a second each time, which is
                // what the switch in the toolbar stuttered over.
                Workspace(model: model, state: state)
                    .opacity(state.page == .arrange ? 1 : 0)
                    .allowsHitTesting(state.page == .arrange)
                    .accessibilityHidden(state.page != .arrange)
                switch state.page {
                case .arrange: EmptyView()
                case .separators: settings { SeparatorSettings(model: model) }
                case .dock: settings { DockSettings(model: model) }
                case .groups: settings { GroupSettings(model: model, hover: hover) }
                case .general: settings { GeneralSettings(model: model) }
                case .about: settings { AboutSettings(updater: updater) }
                }
            }
            // Lets a dragged item pass over the preview.
            .zIndex(1)
            if let status = model.message {
                Divider()
                StatusBar(status: status, revert: model.revertible == nil ? nil : { Task { await model.revertApply() } }) {
                    model.closeMessage()
                }
            }
        }
        .animation(.snappy, value: model.placement)
        .animation(.snappy, value: model.categories)
        .animation(.snappy, value: model.settings.groups)
        .animation(.snappy, value: model.settings.grouped)
        .animation(.snappy, value: model.settings.collapsed)
        .toolbar { toolbar }
        .sheet(item: $state.editing) { category in
            let isNew = !model.categories.contains { $0.id == category.id }
            CategoryEditor(model: model, category: category, isNew: isNew) { saved in
                // A category made from the selected apps takes them in.
                if isNew, !state.members.isEmpty {
                    model.addCategory(saved, with: state.members)
                } else {
                    model.saveCategory(saved)
                }
                state.members = []
            }
        }
        .confirmationDialog("要重新自動分類嗎？", isPresented: $state.confirmsReset) {
            Button("重新分類") { model.resetAssignments() }
        } message: {
            let splits = model.resettingSplitsGroups ? "\n" + localized("有些子群組會散開。") : ""
            Text(localized("你調整過的 app 會回到自動判斷的分類，自建類別會清空。類別本身和 Dock 都不受影響。") + splits)
        }
        .confirmationDialog("要還原到使用這個 app 之前的 Dock 嗎？", isPresented: $confirmsOriginal) {
            Button("還原 Dock") {
                if let original = model.originalBackup { Task { await model.restore(original) } }
            }
        } message: {
            Text("Dock 會恢復成第一次套用前的 app、順序和間隔，並重新啟動一下。目前的 Dock 會先備份。")
        }
        .confirmationDialog(
            "要還原到這份備份嗎？", isPresented: Binding { restoring != nil } set: { if !$0 { restoring = nil } },
            presenting: restoring
        ) { backup in
            Button("還原 Dock") { Task { await model.restore(backup) } }
        } message: { backup in
            Text("Dock 會恢復成 \(backup.date.formatted(date: .abbreviated, time: .shortened)) 套用前的樣子，並重新啟動一下。目前的 Dock 會先備份，還沒套用的變更會被取代。")
        }
        .confirmationDialog(
            "要清除沒用到的舊檔嗎？", isPresented: Binding { unused != nil } set: { if !$0 { unused = nil } }, presenting: unused
        ) { _ in
            Button("清除", role: .destructive) { model.removeUnusedFiles() }
        } message: { unused in
            Text("有 \(unused.urls.count) 個先前排列留下的分隔線、子群組或資料夾，共 \(ByteCountFormatter.string(fromByteCount: Int64(unused.size), countStyle: .file))。目前的 Dock 和所有備份都沒用到它們，清除後無法復原。")
        }
        .task { await model.loadInstalledApps() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reload()
            LoginItem.shared.look()
            Task { await model.loadInstalledApps() }
        }
        .onChange(of: undoManager, initial: true) { model.undoManager = undoManager }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { _ in model.refreshUndoState() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { _ in model.refreshUndoState() }
    }

    /// A page of the settings under its tabs, which stay in place while the page scrolls.
    private func settings(@ViewBuilder page: () -> some View) -> some View {
        VStack(spacing: 0) {
            SettingsTabs(page: $state.page)
            Divider()
            page()
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // What is under the preview: the arrangement, which is what the window is for, or the settings.
        ToolbarItem(placement: .principal) {
            PageSwitch(state: state)
        }
        // On every page, as changes to the settings can be taken back as well.
        ToolbarItemGroup {
            Button("還原", systemImage: "arrow.uturn.backward") { undoManager?.undo() }
                .help("還原上一步（⌘Z）")
                .disabled(!model.canUndo)
            Button("重做", systemImage: "arrow.uturn.forward") { undoManager?.redo() }
                .help("重做下一步（⇧⌘Z）")
                .disabled(!model.canRedo)
        }
        // Otherwise they share one shape with what follows.
        if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
        // Only what changes the arrangement.
        ToolbarItemGroup {
            // The settings have no categories to sort into or to add one to. Both stay in their places, though:
            // a toolbar that gains or loses a button is laid out again, in the middle of the switch's slide.
            // It is not there at all where it could never do anything, which does not change while the app runs.
            if model.sortingModel.availability() != .never {
                SortingButton(model: model)
                    .disabled(state.showsSettings)
            }
            Button("新增類別", systemImage: "plus") { state.newCategory() }
                .help("新增類別（⇧⌘N）")
                .disabled(state.showsSettings)
            Menu("備份", systemImage: "clock.arrow.circlepath") {
                Button("還原到使用這個 app 之前…") { confirmsOriginal = true }
                    .disabled(model.originalBackup == nil)
                Section("還原到某次套用前") {
                    ForEach(model.backups) { backup in
                        Button(backup.date.formatted(date: .abbreviated, time: .standard) + "…") { restoring = backup }
                    }
                }
                Divider()
                Button("清除沒用到的舊檔…") {
                    let found = model.unusedFiles
                    if found.isEmpty { model.status = .success(localized("沒有可以清除的舊檔。")) } else { unused = found }
                }
            }
            .help("從備份還原先前的 Dock，或清除舊檔")
            .disabled(model.isApplying)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button { Task { await model.apply() } } label: {
                // Toolbar buttons leave little room around text.
                Text("套用").padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canApply)
            .help("Dock 會重新啟動一下，套用前會自動備份")
        }
    }
}

/// The switch between the arrangement and the settings. It keeps its own word for which is chosen and passes it on
/// a moment later: putting the other page under the preview takes the main thread long enough to hold up
/// the switch's own slide, which then began with a jerk.
private struct PageSwitch: View {
    let state: WindowState
    @State private var showsSettings: Bool

    init(state: WindowState) {
        self.state = state
        _showsSettings = State(initialValue: state.showsSettings)
    }

    var body: some View {
        Picker("顯示", selection: $showsSettings) {
            Text("排列").tag(false)
            Text("設定").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .onChange(of: showsSettings) { _, shows in
            // After the slide has been handed over to be drawn, which is at the end of this turn of the run loop.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                if showsSettings == shows, state.showsSettings != shows { state.showsSettings = shows }
            }
        }
        // The menus and the keyboard change the page too.
        .onChange(of: state.showsSettings) { _, shows in showsSettings = shows }
    }
}

/// The pages of the settings. Plain text with a line under the open one, so that they read as parts of
/// "設定" in the toolbar and not as a second switch like it.
private struct SettingsTabs: View {
    @Binding var page: WindowPage
    @Namespace private var line

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WindowPage.settings, id: \.self) { tab in
                Button { page = tab } label: {
                    Text(tab.name)
                        .foregroundStyle(page == tab ? .primary : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .overlay(alignment: .bottom) {
                            if page == tab {
                                Capsule().fill(.tint).frame(height: 2).matchedGeometryEffect(id: "open", in: line)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == tab ? .isSelected : [])
            }
        }
        .animation(.snappy(duration: 0.2), value: page)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("設定")
    }
}

private struct StatusBar: View {
    let status: DockModel.Status
    /// Set right after an "apply", to take it back.
    let revert: (() -> Void)?
    let dismiss: () -> Void

    var body: some View {
        // What closes the message is next to it, not at the other end of the window.
        HStack(spacing: 10) {
            switch status {
            case .success(let text):
                Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failure(let text):
                Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            case .notice(let text):
                Label(text, systemImage: "info.circle.fill").foregroundStyle(.secondary)
            }
            if case .success = status, let revert {
                Button("退回這次套用", action: revert)
                    .controlSize(.small)
                    .help("Dock 和這裡的排列都回到套用前的樣子，Dock 會重新啟動一下")
            }
            Button("關閉訊息", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("關閉訊息")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}
