import DockSorterCore
import SwiftUI

/// A group of apps inside a category's card.
struct AppGroupBox<Apps: View>: View {
    let model: DockModel
    let group: AppGroup
    let category: DockCategory
    /// Whether the dragged app will land in it.
    let isTarget: Bool
    /// False for the floating copy.
    let isEditable: Bool
    @ViewBuilder let apps: Apps

    /// The part that drags the whole group: the title row without its button.
    static func isHeader(_ point: CGPoint, of box: CGRect?) -> Bool {
        guard let box, box.contains(point) else { return false }
        return point.y < box.minY + 34 && point.x < box.maxX - 38
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if isEditable, model.renaming == group.id {
                    GroupNameField(model: model)
                } else {
                    HStack(spacing: 6) {
                        Text(group.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text("\(model.tiles(in: group).count)")
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 20)
                    .contentShape(.rect)
                    .grabPointer()
                    .onTapGesture(count: 2) { model.startRenaming(group) }
                    .help("拖曳以移動整個子群組，按兩下重新命名")
                }
                Menu("「\(group.name)」的選項", systemImage: "ellipsis") { actions }
                    .labelStyle(.iconOnly)
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            apps
        }
        .padding(6)
        .background(shade.fill.opacity(isTarget ? 1 : 0.6), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isTarget ? category.color.color : shade.edge,
                    style: StrokeStyle(lineWidth: isTarget ? 1.5 : 1, dash: group.background == "clear" && !isTarget ? [4, 3] : [])
                )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("子群組「\(group.name)」")
    }

    /// Follows the background chosen for the group's icon in the Dock.
    private var shade: (fill: Color, edge: Color) {
        switch group.background {
        case "white": (.white.opacity(0.9), .primary.opacity(0.14))
        case "gray": (.gray.opacity(0.28), .gray.opacity(0.5))
        case "dark": (Color(white: 0.3).opacity(0.42), Color(white: 0.3).opacity(0.7))
        case "black": (.black.opacity(0.55), .black.opacity(0.8))
        case "clear": (.clear, .primary.opacity(0.28))
        case let name?:
            ((CategoryColor(rawValue: name) ?? category.color).color.opacity(0.3),
             (CategoryColor(rawValue: name) ?? category.color).color.opacity(0.55))
        case nil: (category.color.color.opacity(0.14), category.color.color.opacity(0.25))
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("重新命名") { model.startRenaming(group) }
        Menu("移到類別") {
            ForEach(model.categories.filter { $0.id != category.id }) { target in
                Button(target.name, systemImage: target.symbol) { model.move(group, to: target.id) }
            }
        }
        Picker("圖示底色", selection: Binding { group.background } set: { model.setBackground($0, of: group) }) {
            Text("跟隨類別").tag(String?.none)
            Text("透明").tag(Optional("clear"))
            Divider()
            Text("白色").tag(Optional("white"))
            Text("灰色").tag(Optional("gray"))
            Text("深灰").tag(Optional("dark"))
            Text("黑色").tag(Optional("black"))
            Divider()
            ForEach(CategoryColor.allCases.filter { $0 != .gray }, id: \.self) { color in
                Label(color.name, systemImage: "circle.fill").tint(color.color).tag(Optional(color.rawValue))
            }
        }
        .pickerStyle(.menu)
        Divider()
        Button("解散子群組") { model.dissolve(group) }
    }
}

private struct GroupNameField: View {
    @Bindable var model: DockModel
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("子群組名稱", text: $model.newName)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .focused($isFocused)
            .onSubmit { model.endRenaming() }
            .onExitCommand { model.endRenaming(keepsName: false) }
            .onChange(of: isFocused) { if !isFocused { model.endRenaming() } }
            .task { isFocused = true }
    }
}
