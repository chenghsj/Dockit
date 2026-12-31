import AppKit
import DockitCore
import SwiftUI

/// A card for each category with apps. The empty ones are in `EmptyCategories`, which stays in view above.
struct CategoryBoard: View {
    let model: DockModel
    let geometry: WorkspaceGeometry
    let drag: WorkspaceDrag?
    let state: WindowState

    private var draggedCategory: String? {
        if case .category(let category) = drag?.item { category.id } else { nil }
    }

    /// The app or group being dragged.
    private var dragged: String? {
        if case .group(let group) = drag?.item { group.id } else { drag?.appID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("把 app 拖到另一個 app 的圖示上停一下，可以合成子群組，在 Dock 上只佔一格。直接放開則是調整順序。")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                ResetButton(model: model, state: state).buttonStyle(.link).fixedSize()
            }
            .font(.callout)
            // One row for each category, from top to bottom in the order of the Dock.
            // Those that are a folder come last, as they do in the Dock, where folders are on the right.
            let categories = model.boardCategories
            let firstFolder = categories.first { model.settings.collapsed.contains($0.id) }?.id
            VStack(alignment: .leading, spacing: 10) {
                ForEach(categories) { category in
                    if category.id == firstFolder {
                        Label("Dock 右側的資料夾", systemImage: "folder")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                    CategoryCard(
                        model: model, category: category, geometry: geometry, dragged: dragged,
                        mergeTarget: drag?.mergeTarget, mergeCandidate: drag?.hovered?.target,
                        followers: Set(drag?.followers ?? []), minHeight: drag?.heights[category.id], state: state
                    )
                    .landingSpot(draggedCategory == category.id, color: category.color.color, cornerRadius: 12)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.board)) } action: {
                        geometry.cards[category.id] = $0
                    }
                }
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
    /// Set while a dragged app is on this one's icon, before the two merge.
    var candidateColor: Color?
    var showsName = true
    /// Set to mark an app that was just sorted.
    var isMarked = false

    /// Around the image and the name.
    static let padding: CGFloat = 4
    private static let imageSize: CGFloat = 44
    /// Icons have a clear margin, so what is visible is smaller than the image.
    private static let imageMargin: CGFloat = 4

    /// The visible part of the icon in a label with this frame.
    static func iconFrame(in frame: CGRect) -> CGRect {
        let size = imageSize - 2 * imageMargin
        return CGRect(x: frame.midX - size / 2, y: frame.minY + padding + imageMargin, width: size, height: size)
    }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: icon).resizable().frame(width: Self.imageSize, height: Self.imageSize)
                .sortedDot(isMarked && outline == nil, iconSize: Self.imageSize)
                .scaleEffect(mergeColor == nil ? 1 : 0.7)
                .background {
                    if let mergeColor {
                        RoundedRectangle(cornerRadius: 12).fill(mergeColor.opacity(0.25))
                            .strokeBorder(mergeColor, lineWidth: 2)
                            .padding(-4)
                    } else if let candidateColor {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(candidateColor.opacity(0.5), lineWidth: 1.5)
                            .padding(-4)
                    }
                }
                .landingSpot(outline != nil, color: outline ?? .clear, cornerRadius: 9, inset: Self.imageMargin)
            Text(mergeColor == nil ? name : localized("合成子群組")).font(.subheadline).lineLimit(2).multilineTextAlignment(.center)
                .opacity(outline == nil && showsName ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
        .padding(Self.padding)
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
    /// The app that the dragged one is on, before the two merge.
    var mergeCandidate: String?
    /// The other selected apps, which go along with the dragged one.
    var followers: Set<String> = []
    let minHeight: CGFloat?
    /// Nil for the floating copy, which opens nothing.
    let state: WindowState?
    @State private var isTitleHovered = false

    private static let padding: CGFloat = 12
    /// The column with the name, on the left of the apps.
    private static let titleWidth: CGFloat = 132
    static let cellWidth: CGFloat = 76
    /// How far the apps in a group are below the top of its box.
    static let groupLead: CGFloat = 30
    /// The row with the category's name, and how far below it the card can still be picked up.
    private static let titleHeight: CGFloat = 24
    private static let titleReach: CGFloat = 6

    /// The button for the category's settings, at the end of the row with its name, and its distance from the name.
    private static let moreWidth: CGFloat = 24
    private static let moreGap: CGFloat = 0

    /// The part that drags the whole category: the row with its name, without the button at its end.
    static func isHeader(_ point: CGPoint, of card: CGRect?) -> Bool {
        guard let card, card.contains(point) else { return false }
        return point.y < card.minY + padding + titleHeight + titleReach
            && point.x < card.minX + padding + titleWidth - moreWidth - moreGap
    }

    /// Whether a point in a card is beside the apps, where the name is.
    static func isBesideApps(_ point: CGPoint, of card: CGRect?) -> Bool {
        guard let card else { return false }
        return point.x < card.minX + padding + titleWidth
    }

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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Self.moreGap) {
                handle
                // Name, look, how it shows in the Dock, what is in front of it and its place: all in one panel.
                Button { state?.info = (category.id, .board) } label: {
                    MoreLabel(name: "「\(category.name)」的設定", width: Self.moreWidth, height: Self.titleHeight)
                }
                .buttonStyle(.plain)
                .hoverFill(isOpen: state?.showsInfo(of: category.id, .board) ?? false)
                .help("名稱、顏色、圖示、在 Dock 上的樣子和前面的分隔")
                .categoryInfo(category, at: .board, model: model, state: state, arrowEdge: .trailing)
            }
            // Under the name, past the symbol.
            Group {
                if geometry != nil, model.renamingCategory == category.id, let other = model.newNameClash {
                    NameTaken(other: other).padding(.top, 2)
                } else {
                    let count = model.tiles(in: category.id).count
                    Text(count == 1 ? localized("1 個 app") : String(localized: "\(count) 個 app", bundle: .shown))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }
            }
            .padding(.leading, 28)
        }
    }

    /// The part that the card is picked up by, and that is clicked twice for another name.
    private var handle: some View {
        HStack(spacing: 8) {
            Image(systemName: category.symbol)
                .foregroundStyle(category.color.color)
                .frame(width: 20)
            if geometry != nil, model.renamingCategory == category.id {
                NameField(model: model, prompt: localized("類別名稱"))
            } else {
                Text(category.name).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                // Says that the card can be picked up here, once the pointer is here.
                if isTitleHovered {
                    Image(systemName: "line.3.horizontal")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
        }
        .frame(minHeight: Self.titleHeight)
        .padding(.horizontal, 6)
        .background(.primary.opacity(isTitleHovered ? 0.06 : 0), in: .rect(cornerRadius: 7))
        .padding(.leading, -6)
        .contentShape(.rect)
        .onHover { isTitleHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isTitleHovered)
        .grabPointer()
        .onTapGesture(count: 2) { model.startRenaming(category) }
        .help("拖曳以移動整個類別，按兩下重新命名")
    }

    private func cell(_ tile: DockTile, group: AppGroup?) -> some View {
        AppCell(model: model, tile: tile, category: category, group: group, isPlaceholder: tile.id == dragged,
                isMergeTarget: tile.id == mergeTarget, isMergeCandidate: tile.id == mergeCandidate)
            // Goes along with the dragged app once that is dropped.
            .opacity(followers.contains(tile.id) ? 0.35 : 1)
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
    let isMergeCandidate: Bool

    @State private var isHovered = false

    private var otherCategories: [DockCategory] { model.categories.filter { $0.id != category.id } }
    private var isSelected: Bool { !isPlaceholder && model.selection.contains(tile.id) }

    var body: some View {
        AppLabel(icon: model.icon(for: tile), name: tile.label, outline: isPlaceholder ? category.color.color : nil,
                 mergeColor: isMergeTarget ? category.color.color : nil,
                 candidateColor: isMergeCandidate ? category.color.color : nil,
                 isMarked: model.sortedMove(of: tile.id) != nil)
            // Lights up under the pointer, to say that the app can be picked up. Not while something is carried.
            .background(.primary.opacity(isHovered && !isSelected && model.dragOrigin == nil ? 0.07 : 0), in: .rect(cornerRadius: 10))
            .background(Color.accentColor.opacity(isSelected ? 0.22 : 0), in: .rect(cornerRadius: 10))
            .overlay {
                if isSelected { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1.5) }
            }
            .askedAbout(model.sorting?.id == tile.id, cornerRadius: 10)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .grabPointer()
            .help(model.title(of: tile))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.title(of: tile))
            .contextMenu {
                // For every selected app, when this one is among them.
                let ids = model.targets(of: tile.id)
                if ids.count > 1 {
                    let count = ids.count
                    Button("已選 \(count) 個 app") {}.disabled(true)
                    Divider()
                } else if let origin = model.categoryBeforeSorting(of: tile.id) {
                    Button("移回「\(origin.name)」", systemImage: "arrow.uturn.backward") { model.moveBack(tileID: tile.id) }
                    Divider()
                }
                Menu("子群組", systemImage: "square.grid.2x2") {
                    Button("放進新的子群組") { model.group(tileIDs: ids) }
                    if ids.count > 1 {
                        Button("移出子群組") { model.ungroup(tileIDs: ids) }.disabled(!model.isGrouped(ids))
                    } else if group != nil {
                        Button("移出「\(group?.name ?? "")」") { model.ungroup(tileIDs: ids) }
                    }
                    let others = model.groups(in: category.id).filter { $0.id != group?.id || ids.count > 1 }
                    if !others.isEmpty {
                        Section("放進") {
                            ForEach(others) { other in
                                Button(other.name) { model.move(tileIDs: ids, to: category.id, group: other.id) }
                            }
                        }
                    }
                }
                Button("往前移", systemImage: "arrow.left") { model.shift(tileIDs: ids, by: -1) }
                Button("往後移", systemImage: "arrow.right") { model.shift(tileIDs: ids, by: 1) }
                Button("從 Dock 移除", systemImage: "minus.circle") { model.remove(tileIDs: ids) }
                Section("移到") {
                    ForEach(ids.count > 1 ? model.categories : otherCategories) { target in
                        Button(target.name, systemImage: target.symbol) { model.move(tileIDs: ids, to: target.id) }
                    }
                }
            }
            .accessibilityActions {
                if let origin = model.categoryBeforeSorting(of: tile.id) {
                    Button("移回「\(origin.name)」") { model.moveBack(tileID: tile.id) }
                }
                Button("從 Dock 移除") { model.remove(tileID: tile.id) }
                Button("放進新的子群組") { model.createGroup(with: tile.id) }
                Button("往前移") { model.shift(tileIDs: [tile.id], by: -1) }
                Button("往後移") { model.shift(tileIDs: [tile.id], by: 1) }
                ForEach(otherCategories) { target in
                    Button("移到\(target.name)") { model.move(tileID: tile.id, to: target.id) }
                }
            }
    }
}

extension View {
    /// Opens the category's settings beside this view, when they are asked for at this place.
    func categoryInfo(
        _ category: DockCategory, at place: WindowState.Place, model: DockModel, state: WindowState?, arrowEdge: Edge
    ) -> some View {
        popover(isPresented: Binding { state?.showsInfo(of: category.id, place) ?? false } set: { isShown in
            if !isShown, state?.showsInfo(of: category.id, place) == true { state?.info = nil }
        }, arrowEdge: arrowEdge) {
            CategoryInfo(model: model, id: category.id) {
                // Once the panel has closed: a sheet cannot open while it is still on its way out.
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    state?.members = []
                    // As it is by then: the panel may have given it another name.
                    state?.editing = model.categories.first { $0.id == category.id }
                }
            }
        }
    }
}

/// Targets for the categories without apps, and the way back for deleted ones. Not part of what scrolls, so that
/// an app can be dragged to them from anywhere in a long list.
struct EmptyCategories: View {
    let model: DockModel
    let geometry: WorkspaceGeometry
    let drag: WorkspaceDrag?
    let state: WindowState

    /// The app or group being dragged.
    private var dragged: String? {
        if case .group(let group) = drag?.item { group.id } else { drag?.appID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.emptyBoardCategories.isEmpty {
                Text("空的類別，把 app 拖進來就會出現在 Dock。點一下可以改名稱和顏色。").font(.callout).foregroundStyle(.secondary)
            }
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(model.emptyBoardCategories) { category in
                    Button { state.info = (category.id, .board) } label: { chip(category) }
                        .buttonStyle(.plain)
                        .categoryInfo(category, at: .board, model: model, state: state, arrowEdge: .bottom)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                            geometry.chips[category.id] = $0
                        }
                }
                RestoreDefaultMenu(model: model)
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .padding(.vertical, 7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func chip(_ category: DockCategory) -> some View {
        let isTarget = dragged.map { model.isIn(category.id, $0) } ?? false
        return Label(category.name, systemImage: category.symbol)
            .lineLimit(1)
            .padding(.vertical, 7)
            .padding(.horizontal, 12)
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

    /// Lights up under the pointer, and stays lit while what it opens is open.
    func hoverFill(isOpen: Bool = false) -> some View { modifier(HoverFill(isOpen: isOpen)) }

    @ViewBuilder
    func grabPointer() -> some View {
        if #available(macOS 15, *) {
            pointerStyle(.grabIdle)
        } else {
            self
        }
    }
}

/// The three dots of a card or a group. All of it takes the click, as all of it lights up.
struct MoreLabel: View {
    let name: LocalizedStringKey
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Label(name, systemImage: "ellipsis")
            .labelStyle(.iconOnly)
            .foregroundStyle(.secondary)
            .frame(width: width, height: height)
            .contentShape(.rect)
    }
}

private struct HoverFill: ViewModifier {
    let isOpen: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(isHovered || isOpen ? 0.1 : 0), in: .rect(cornerRadius: 6))
            .onHover { isHovered = $0 }
    }
}
