import DockitCore
import SwiftUI

/// Everything about one category, in one place: its name and look, how it shows in the Dock,
/// what is in front of it, and where it comes in the order. Each change takes effect at once and can be undone.
struct CategoryInfo: View {
    let model: DockModel
    let id: String
    /// Opens the sheet with all symbols.
    let chooseSymbol: (DockCategory) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private var category: DockCategory? { model.categories.first { $0.id == id } }

    var body: some View {
        if let category {
            let hasApps = !model.tiles(in: id).isEmpty
            let isCollapsed = model.settings.collapsed.contains(id)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button {
                        commitName()
                        dismiss()
                        chooseSymbol(category)
                    } label: {
                        Image(systemName: category.symbol).foregroundStyle(category.color.color).frame(width: 22, height: 18)
                    }
                    .help("更換圖示…")
                    .accessibilityLabel("更換圖示…")
                    TextField("類別名稱", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(commitName)
                }
                HStack(spacing: 0) {
                    ForEach(CategoryColor.allCases, id: \.self) { option in
                        if option != CategoryColor.allCases.first { Spacer(minLength: 0) }
                        Button { set(\.color, option) } label: {
                            Circle().fill(option.color).frame(width: 16, height: 16)
                                .padding(3)
                                .overlay { if category.color == option { Circle().strokeBorder(.primary, lineWidth: 2) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.name)
                        .accessibilityAddTraits(category.color == option ? .isSelected : [])
                    }
                }
                if hasApps {
                    Divider()
                    Picker("在 Dock 上", selection: Binding { isCollapsed } set: { model.setCollapsed($0, id) }) {
                        Text("逐一顯示").tag(false)
                        Text("收成資料夾").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if isCollapsed {
                        Text("資料夾在 Dock 右側，macOS 只允許放在那裡。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else if model.expandedCategories.first?.id != id {
                        SeparatorPicker(model: model, category: category, title: localized("前面的分隔"))
                    }
                    HStack {
                        Button("往前移") { model.shiftCategory(id, by: -1) }
                            .disabled(model.neighbour(of: id, offset: -1) == nil)
                        Button("往後移") { model.shiftCategory(id, by: 1) }
                            .disabled(model.neighbour(of: id, offset: 1) == nil)
                    }
                }
                Divider()
                Button("刪除類別", role: .destructive) {
                    dismiss()
                    model.deleteCategory(id)
                }
                .disabled(id == DockCategory.other.id)
            }
            .padding(14)
            .frame(width: 300)
            .onAppear { name = category.name }
            .onDisappear(perform: commitName)
        }
    }

    private func set<Value>(_ path: WritableKeyPath<DockCategory, Value>, _ value: Value) {
        guard var changed = category else { return }
        changed[keyPath: path] = value
        model.saveCategory(changed)
    }

    private func commitName() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != category?.name else { return }
        set(\.name, name)
    }
}
