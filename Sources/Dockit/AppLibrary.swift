import DockitCore
import SwiftUI

/// Installed apps that are not in the Dock. Drag one out to add it, or drag an app here to remove it.
struct AppLibrary: View {
    let model: DockModel
    let geometry: WorkspaceGeometry
    let drag: WorkspaceDrag?
    @Binding var search: String

    private var isRemoving: Bool {
        guard let drag, drag.startedInDock, let id = drag.appID else { return false }
        return model.placement[id] == nil
    }

    var body: some View {
        let apps = model.library(matching: search)
        let docked = search.isEmpty ? [] : model.docked(matching: search)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("不在 Dock 上").font(.headline)
                Text("\(apps.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            SearchField(prompt: localized("搜尋 app"), text: $search)
            Text(isRemoving ? "放開以從 Dock 移除" : "拖到左邊的類別，或按兩下加入 Dock")
                .font(.subheadline)
                .foregroundStyle(isRemoving ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            if !search.isEmpty, "Finder".localizedStandardContains(search) {
                Label {
                    Text("Finder 已固定在 Dock 最左邊，macOS 不允許移動或移除。").font(.subheadline)
                } icon: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"))
                        .resizable().frame(width: 32, height: 32)
                }
            }
            if !docked.isEmpty {
                // Above the list, and not part of it: these are found, not picked up.
                VStack(alignment: .leading, spacing: 2) {
                    Text("已在 Dock 上").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(docked.prefix(4)) { tile in dockedRow(tile) }
                }
                if !apps.isEmpty { Text("不在 Dock 上").font(.subheadline).foregroundStyle(.secondary) }
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 4, alignment: .top)], spacing: 8) {
                    ForEach(apps) { tile in cell(tile) }
                }
                .coordinateSpace(.named(WorkspaceGeometry.library))
                .background(ScrollViewFinder { geometry.libraryScrollView = $0 })
            }
            .overlay {
                if apps.isEmpty, docked.isEmpty, !"Finder".localizedStandardContains(search) {
                    Text("沒有符合的 app").foregroundStyle(.secondary)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                geometry.libraryList = $0
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay {
            if isRemoving {
                RoundedRectangle(cornerRadius: 14)
                    .fill(.red.opacity(0.06))
                    .strokeBorder(.red, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    /// An app that the search found in the Dock. A click shows where it is.
    private func dockedRow(_ tile: DockTile) -> some View {
        let category = model.categories.first { $0.id == model.placement[tile.id] }
        return Button {
            model.select(tile.id)
            geometry.showCell(tile.id)
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: model.icon(for: tile)).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(tile.label).lineLimit(1)
                    if let category {
                        Text(category.name).font(.subheadline).foregroundStyle(category.color.color).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.left.circle").foregroundStyle(.secondary)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("顯示「\(tile.label)」在哪個類別")
    }

    private func cell(_ tile: DockTile) -> some View {
        AppLabel(icon: model.icon(for: tile), name: tile.label, outline: tile.id == drag?.appID ? .secondary : nil)
            .contentShape(.rect)
            .help(tile.label)
            .onTapGesture(count: 2) { model.add(tileID: tile.id) }
            .contextMenu {
                Section("加入 Dock") {
                    ForEach(model.categories) { category in
                        Button(category.name, systemImage: category.symbol) { model.move(tileID: tile.id, to: category.id) }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "加入 Dock") { model.add(tileID: tile.id) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.library)) } action: {
                geometry.libraryCells[tile.id] = $0
            }
    }
}
