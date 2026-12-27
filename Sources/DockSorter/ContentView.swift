import DockSorterCore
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
    @Environment(\.undoManager) private var undoManager
    @State private var editing: DockCategory?
    @State private var showsDividers = false
    @State private var showsBehavior = false
    @State private var confirmsReset = false
    @State private var confirmsOriginal = false
    @State private var unused: UnusedFiles?

    var body: some View {
        VStack(spacing: 0) {
            DockPreview(model: model)
            Divider()
            Workspace(model: model) { editing = $0 }
                // Lets a dragged item pass over the preview.
                .zIndex(1)
            if let status = model.status {
                Divider()
                StatusBar(status: status) { model.status = nil }
            }
        }
        .animation(.snappy, value: model.placement)
        .animation(.snappy, value: model.categories)
        .animation(.snappy, value: model.settings.groups)
        .animation(.snappy, value: model.settings.grouped)
        .toolbar { toolbar }
        .sheet(item: $editing) { category in
            CategoryEditor(category: category, isNew: !model.categories.contains { $0.id == category.id }) {
                model.saveCategory($0)
            }
        }
        .confirmationDialog("要重新自動分類嗎？", isPresented: $confirmsReset) {
            Button("重新分類") { model.resetAssignments() }
        } message: {
            Text("你手動調整過的 app 會回到自動判斷的分類。類別本身和 Dock 都不受影響。")
        }
        .confirmationDialog("要還原到使用這個 app 之前的 Dock 嗎？", isPresented: $confirmsOriginal) {
            Button("還原 Dock") {
                if let original = model.originalBackup { Task { await model.restore(original) } }
            }
        } message: {
            Text("Dock 會恢復成第一次套用前的 app、順序和間隔，並重新啟動一下。目前的 Dock 會先備份。")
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
            Task { await model.loadInstalledApps() }
        }
        .onChange(of: undoManager, initial: true) { model.undoManager = undoManager }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { _ in model.refreshUndoState() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { _ in model.refreshUndoState() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button("還原", systemImage: "arrow.uturn.backward") { undoManager?.undo() }
                .help("還原上一步（⌘Z）")
                .disabled(!model.canUndo)
            Button("重做", systemImage: "arrow.uturn.forward") { undoManager?.redo() }
                .help("重做下一步（⇧⌘Z）")
                .disabled(!model.canRedo)
        }
        ToolbarItemGroup {
            Button("新增類別", systemImage: "plus") {
                editing = DockCategory(name: "", symbol: "folder", color: .blue)
            }
            .help("新增類別")
            Button("重新自動分類", systemImage: "wand.and.stars") { confirmsReset = true }
                .help("清除手動調整，重新自動分類")
                .disabled(model.settings.assignments.isEmpty)
            Button("分隔方式", systemImage: "arrow.left.and.right") { showsDividers.toggle() }
                .popover(isPresented: $showsDividers, arrowEdge: .bottom) { DividerEditor(model: model) }
                .help("類別之間的分隔方式")
            Button("Dock 行為", systemImage: "slider.horizontal.3") { showsBehavior.toggle() }
                .popover(isPresented: $showsBehavior, arrowEdge: .bottom) { BehaviorEditor(model: model, hover: hover) }
                .help("Dock 出現的時間、動畫速度，以及子群組的彈出方式")
            Menu("備份", systemImage: "clock.arrow.circlepath") {
                Button("還原到使用這個 app 之前…") { confirmsOriginal = true }
                    .disabled(model.originalBackup == nil)
                Section("還原到某次套用前") {
                    ForEach(model.backups) { backup in
                        Button(backup.date.formatted(date: .abbreviated, time: .standard)) {
                            Task { await model.restore(backup) }
                        }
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
                Text("套用到 Dock").padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canApply)
            .help("Dock 會重新啟動一下，套用前會自動備份")
        }
    }
}

private struct StatusBar: View {
    let status: DockModel.Status
    let dismiss: () -> Void

    var body: some View {
        HStack {
            switch status {
            case .success(let text):
                Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .failure(let text):
                Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Spacer()
            Button("關閉訊息", systemImage: "xmark", action: dismiss).labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}
