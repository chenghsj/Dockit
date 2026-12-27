import AppKit
import DockSorterCore
import SwiftUI

/// All categories: a card for each one with apps, and a small target for each empty one.
struct CategoryBoard: View {
    let model: DockModel
    let geometry: WorkspaceGeometry
    let drag: WorkspaceDrag?
    let edit: (DockCategory) -> Void

    private var draggedCategory: String? {
        if case .category(let category) = drag?.item { category.id } else { nil }
    }

    /// The app or group being dragged.
    private var dragged: String? {
        if case .group(let group) = drag?.item { group.id } else { drag?.appID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("把 app 拖到另一個 app 的圖示上，可以合成子群組，在 Dock 上只佔一格。拖到圖示旁邊則是調整順序。")
                .font(.callout).foregroundStyle(.secondary)
            // One row for each category, from top to bottom in the order of the Dock.
            VStack(spacing: 10) {
                ForEach(model.boardCategories) { category in
                    CategoryCard(
                        model: model, category: category, geometry: geometry, dragged: dragged,
                        mergeTarget: drag?.mergeTarget, minHeight: drag?.heights[category.id], edit: { edit(category) }
                    )
                    .landingSpot(draggedCategory == category.id, color: category.color.color, cornerRadius: 12)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.board)) } action: {
                        geometry.cards[category.id] = $0
                    }
                }
            }
            if !model.emptyBoardCategories.isEmpty {
                EmptyCategories(model: model, geometry: geometry, dragged: dragged, edit: edit)
            }
        }
        .padding(20)
        .coordinateSpace(.named(WorkspaceGeometry.board))
    }
}

struct AppLabel: View {
    let icon: NSImage
    let name: String
    /// Set to show only an outline of the icon, where the dragged app will land.
    var outline: Color?
    /// Set to show that a dragged app will join this one in a new group.
    var mergeColor: Color?
    var showsName = true

    /// The visible part of the icon in a label with this frame.
    static func iconFrame(in frame: CGRect) -> CGRect {
        CGRect(x: frame.midX - 18, y: frame.minY + 8, width: 36, height: 36)
    }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: icon).resizable().frame(width: 44, height: 44)
                .scaleEffect(mergeColor == nil ? 1 : 0.7)
                .background {
                    if let mergeColor {
                        RoundedRectangle(cornerRadius: 12).fill(mergeColor.opacity(0.25))
                            .strokeBorder(mergeColor, lineWidth: 2)
                            .padding(-4)
                    }
                }
                // Icons have a clear margin, so the outline is smaller than the image.
                .landingSpot(outline != nil, color: outline ?? .clear, cornerRadius: 9, inset: 4)
            Text(mergeColor == nil ? name : localized("合成子群組")).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                .opacity(outline == nil && showsName ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
        .padding(4)
    }
}

struct AppGrid<Apps: View>: View {
    @ViewBuilder let apps: Apps

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 4, alignment: .top)], spacing: 8) { apps }
    }
}

struct CategoryCard: View {
    let model: DockModel
    let category: DockCategory
    /// Nil for the floating copy, which must not report its position.
    let geometry: WorkspaceGeometry?
    /// The app or group being dragged.
    let dragged: String?
    let mergeTarget: String?
    let minHeight: CGFloat?
    let edit: () -> Void

    private static let padding: CGFloat = 12
    /// The column with the name, on the left of the apps.
    private static let titleWidth: CGFloat = 132
    static let cellWidth: CGFloat = 76
    /// How far the apps in a group are below the top of its box.
    static let groupLead: CGFloat = 30

    /// The part that drags the whole category: its name, without the buttons below it.
    static func isHeader(_ point: CGPoint, of card: CGRect?) -> Bool {
        guard let card, card.contains(point) else { return false }
        return point.y < card.minY + padding + 30 && point.x < card.minX + padding + titleWidth
    }

    /// Whether a point in a card is beside the apps, where the name is.
    static func isBesideApps(_ point: CGPoint, of card: CGRect?) -> Bool {
        guard let card else { return false }
        return point.x < card.minX + padding + titleWidth
    }

    private var isCollapsed: Bool { model.settings.collapsed.contains(category.id) }
    private var isTarget: Bool { dragged.map { model.isIn(category.id, $0) } ?? false }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            title.frame(width: Self.titleWidth, alignment: .leading)
            // In the order of the Dock: apps, with the groups between them where they are.
            FlowLayout(spacing: 0, lineSpacing: 8) {
                ForEach(model.items(in: category.id)) { item in
                    switch item {
                    case .tile(let tile): cell(tile, group: nil).frame(width: Self.cellWidth)
                    case .group(let group):
                        let tiles = model.tiles(in: group)
                        AppGroupBox(
                            model: model, group: group, category: category, isTarget: tiles.contains { $0.id == dragged },
                            isEditable: geometry != nil
                        ) {
                            AppGrid { ForEach(tiles) { cell($0, group: group) } }
                        }
                        // As wide as its apps, with room for the name.
                        .frame(width: CGFloat(min(max(tiles.count, 2), 4)) * Self.cellWidth + 12)
                        .padding(.horizontal, 4)
                        .landingSpot(group.id == dragged, color: category.color.color, cornerRadius: 10)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.board)) } action: {
                            geometry?.groups[group.id] = $0
                        }
                        .layoutValue(key: FlowLead.self, value: Self.groupLead)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(minHeight: minHeight.map { $0 - 2 * Self.padding }, alignment: .top)
        .padding(Self.padding)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isTarget ? category.color.color : .primary.opacity(0.08), lineWidth: isTarget ? 2 : 1)
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: category.symbol)
                    .foregroundStyle(category.color.color)
                    .frame(width: 20)
                Text(category.name).font(.headline).lineLimit(1)
                Text("\(model.tiles(in: category.id).count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
            }
            .frame(minHeight: 24)
            .contentShape(.rect)
            .grabPointer()
            .help("拖曳以移動整個類別")
            HStack(spacing: 10) {
                Button(isCollapsed ? "展開「\(category.name)」" : "把「\(category.name)」收合成資料夾",
                       systemImage: isCollapsed ? "folder.fill" : "folder") {
                    model.toggleCollapsed(category.id)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(isCollapsed ? category.color.color : .secondary)
                .help(isCollapsed ? "展開，讓 app 直接顯示在 Dock 上" : "收合成資料夾，放在 Dock 右側")
                Menu("「\(category.name)」的選項", systemImage: "ellipsis") {
                    Button("往前移") { model.shiftCategory(category.id, by: -1) }
                        .disabled(model.neighbour(of: category.id, offset: -1) == nil)
                    Button("往後移") { model.shiftCategory(category.id, by: 1) }
                        .disabled(model.neighbour(of: category.id, offset: 1) == nil)
                    SeparatorPicker(model: model, category: category, title: localized("前面的分隔"))
                        .pickerStyle(.menu)
                        .disabled(isCollapsed || model.expandedCategories.first?.id == category.id)
                    Divider()
                    CategoryActions(model: model, category: category, edit: edit)
                }
                .labelStyle(.iconOnly)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.leading, 2)
            if isCollapsed {
                Text("在 Dock 右側顯示成一個資料夾").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func cell(_ tile: DockTile, group: AppGroup?) -> some View {
        AppCell(model: model, tile: tile, category: category, group: group, isPlaceholder: tile.id == dragged,
                isMergeTarget: tile.id == mergeTarget)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.board)) } action: {
                geometry?.cells[tile.id] = $0
            }
    }
}

private struct AppCell: View {
    let model: DockModel
    let tile: DockTile
    let category: DockCategory
    let group: AppGroup?
    /// Marks where the dragged app will land.
    let isPlaceholder: Bool
    let isMergeTarget: Bool

    private var otherCategories: [DockCategory] { model.categories.filter { $0.id != category.id } }

    var body: some View {
        AppLabel(icon: model.icon(for: tile), name: tile.label, outline: isPlaceholder ? category.color.color : nil,
                 mergeColor: isMergeTarget ? category.color.color : nil)
            .contentShape(.rect)
            .help(tile.label)
            .accessibilityElement(children: .combine)
            .contextMenu {
                Menu("子群組", systemImage: "square.grid.2x2") {
                    Button("放進新的子群組") { model.createGroup(with: tile.id) }
                    if group != nil {
                        Button("移出「\(group?.name ?? "")」") { model.move(tileID: tile.id, to: category.id) }
                    }
                    let others = model.groups(in: category.id).filter { $0.id != group?.id }
                    if !others.isEmpty {
                        Section("放進") {
                            ForEach(others) { other in
                                Button(other.name) { model.move(tileID: tile.id, to: category.id, group: other.id) }
                            }
                        }
                    }
                }
                Button("從 Dock 移除", systemImage: "minus.circle") { model.remove(tileID: tile.id) }
                Section("移到") {
                    ForEach(otherCategories) { target in
                        Button(target.name, systemImage: target.symbol) { model.move(tileID: tile.id, to: target.id) }
                    }
                }
            }
            .accessibilityActions {
                Button("從 Dock 移除") { model.remove(tileID: tile.id) }
                Button("放進新的子群組") { model.createGroup(with: tile.id) }
                ForEach(otherCategories) { target in
                    Button("移到\(target.name)") { model.move(tileID: tile.id, to: target.id) }
                }
            }
    }
}

private struct CategoryActions: View {
    let model: DockModel
    let category: DockCategory
    let edit: () -> Void

    var body: some View {
        Button("編輯…", action: edit)
        Button("刪除類別", role: .destructive) { model.deleteCategory(category.id) }
            .disabled(category.id == DockCategory.other.id)
    }
}

private struct EmptyCategories: View {
    let model: DockModel
    let geometry: WorkspaceGeometry
    let dragged: String?
    let edit: (DockCategory) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("空的類別，把 app 拖進來就會出現在 Dock").font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(model.emptyBoardCategories) { category in
                    chip(category)
                        .contextMenu { CategoryActions(model: model, category: category) { edit(category) } }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.board)) } action: {
                            geometry.chips[category.id] = $0
                        }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ category: DockCategory) -> some View {
        let isTarget = dragged.map { model.isIn(category.id, $0) } ?? false
        return Label(category.name, systemImage: category.symbol)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 10)
            .background(isTarget ? category.color.color.opacity(0.15) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(
                    isTarget ? category.color.color : .secondary.opacity(0.4),
                    style: StrokeStyle(lineWidth: isTarget ? 2 : 1, dash: isTarget ? [] : [4, 3])
                )
            }
    }
}

extension View {
    /// Shows a dashed outline in place of the dragged item, where it will land.
    func landingSpot(_ isActive: Bool, color: Color, cornerRadius: CGFloat, inset: CGFloat = 0) -> some View {
        opacity(isActive ? 0 : 1).overlay {
            if isActive {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(color.opacity(0.1))
                    .strokeBorder(color, style: StrokeStyle(lineWidth: inset > 0 ? 1.5 : 2, dash: inset > 0 ? [4, 3] : [6, 4]))
                    .padding(inset)
            }
        }
    }

    @ViewBuilder
    func grabPointer() -> some View {
        if #available(macOS 15, *) {
            pointerStyle(.grabIdle)
        } else {
            self
        }
    }
}
