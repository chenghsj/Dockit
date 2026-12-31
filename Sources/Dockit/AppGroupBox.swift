import DockitCore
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
    @Environment(\.colorScheme) private var colorScheme

    // Computed, since a generic type cannot store them.
    /// Around the title row and the apps, and once more at the ends of the title row.
    private static var padding: CGFloat { 6 }
    /// Between the title and the button with the group's options.
    private static var titleGap: CGFloat { 4 }
    private static var menuWidth: CGFloat { 24 }

    /// The part that drags the whole group: the title row without its button, down to the icons of the apps.
    static func isHeader(_ point: CGPoint, of box: CGRect?) -> Bool {
        guard let box, box.contains(point) else { return false }
        return point.y < box.minY + CategoryCard.groupLead + AppLabel.padding
            && point.x < box.maxX - 2 * padding - titleGap - menuWidth
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Self.titleGap) {
                if isEditable, model.renaming == group.id {
                    NameField(model: model, prompt: localized("子群組名稱"))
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
                Menu { actions } label: {
                    MoreLabel(name: "「\(group.name)」的選項", width: Self.menuWidth, height: 20)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .hoverFill()
            }
            .padding(.horizontal, Self.padding)
            apps
        }
        .environment(\.colorScheme, isWhite ? .light : colorScheme)
        .padding(Self.padding)
        .background(shade.fill.opacity(isTarget ? 1 : 0.6), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isTarget ? category.color.color : shade.edge,
                    style: StrokeStyle(lineWidth: isTarget ? 1.5 : 1, dash: GroupShade(group.background).name == "clear" && !isTarget ? [4, 3] : [])
                )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("子群組「\(group.name)」")
    }

    /// White enough for the names on it to be dark, in a dark window as well.
    private var isWhite: Bool {
        let shade = GroupShade(group.background)
        return shade.name == "white" && shade.opacity > 0.5
    }

    /// Follows the background chosen for the group's icon in the Dock.
    private var shade: (fill: Color, edge: Color) {
        let chosen = GroupShade(group.background)
        let fill: Color = switch chosen.name {
        case "white": .white.opacity(0.9)
        case "gray": .gray.opacity(0.28)
        case "dark": Color(white: 0.3).opacity(0.42)
        case "black": .black.opacity(0.55)
        case "clear": .clear
        case let name?: (CategoryColor(rawValue: name) ?? category.color).color.opacity(0.3)
        case nil: category.color.color.opacity(0.14)
        }
        let edge: Color = switch chosen.name {
        case "white": .primary.opacity(0.14)
        case "gray": .gray.opacity(0.5)
        case "dark": Color(white: 0.3).opacity(0.7)
        case "black": .black.opacity(0.8)
        case "clear": .primary.opacity(0.28)
        case let name?: (CategoryColor(rawValue: name) ?? category.color).color.opacity(0.55)
        case nil: category.color.color.opacity(0.25)
        }
        // The outline stays, or a faint group could not be told from the apps around it.
        return (fill.opacity(chosen.opacity), edge)
    }

    private func setShade(_ change: (inout GroupShade) -> Void) {
        var shade = GroupShade(group.background)
        change(&shade)
        model.setBackground(shade.stored, of: group)
    }

    @ViewBuilder
    private var actions: some View {
        Button("重新命名") { model.startRenaming(group) }
        Menu("移到類別") {
            ForEach(model.categories.filter { $0.id != category.id }) { target in
                Button(target.name, systemImage: target.symbol) { model.move(group, to: target.id) }
            }
        }
        Picker("圖示底色", selection: Binding { GroupShade(group.background).name } set: { name in
            setShade { $0.name = name }
        }) {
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
        Picker("底色不透明度", selection: Binding { GroupShade(group.background).opacity } set: { opacity in
            setShade { $0.opacity = opacity }
        }) {
            ForEach(GroupShade.opacities, id: \.self) { Text($0.formatted(.percent)).tag($0) }
        }
        .pickerStyle(.menu)
        .disabled(GroupShade(group.background).name == "clear")
        Divider()
        Button("解散子群組") { model.dissolve(group) }
    }
}

/// Where the name of a group or category is typed, in its place.
struct NameField: View {
    @Bindable var model: DockModel
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(prompt, text: $model.newName)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .focused($isFocused)
            // With a name that is taken there is still something to type.
            .onSubmit { if model.newNameClash == nil { model.endRenaming() } else { isFocused = true } }
            .onExitCommand { model.endRenaming(keepsName: false) }
            .onChange(of: isFocused) { if !isFocused { model.endRenaming() } }
            .task { isFocused = true }
    }
}
