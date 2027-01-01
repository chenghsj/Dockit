import DockitCore
import SwiftUI

/// Everything about one category, in one place: its name and look, how it shows in the Dock,
/// what is in front of it, and where it comes in the order. Each change takes effect at once and can be undone.
struct CategoryInfo: View {
    let model: DockModel
    let id: String
    /// Opens the sheet with all symbols.
    let chooseSymbol: () -> Void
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
                        chooseSymbol()
                    } label: {
                        Image(systemName: category.symbol).foregroundStyle(category.color.color).frame(width: 22, height: 18)
                    }
                    .help("更換圖示…")
                    .accessibilityLabel("更換圖示…")
                    TextField("類別名稱", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(commitName)
                }
                SameNameNote(model: model, name: name, id: id)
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
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !model.groups(in: id).isEmpty {
                            Text("資料夾裡不分子群組，app 直接排在一起。改回「逐一顯示」，子群組就會回來。")
                                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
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
                if id == DockCategory.other.id {
                    fallbackNote(category)
                } else {
                    Button("刪除類別", role: .destructive) {
                        dismiss()
                        model.deleteCategory(id)
                    }
                }
            }
            .padding(14)
            .frame(width: 300)
            .onAppear { name = category.name }
            // Also when it was undone, or closing the panel would bring the undone name back.
            .onChange(of: category.name) { name = category.name }
            .onDisappear(perform: commitName)
        }
    }

    /// Why this one cannot be deleted. Under another name nothing else would tell which one it is.
    @ViewBuilder
    private func fallbackNote(_ category: DockCategory) -> some View {
        let original = localized("其他")
        let isRenamed = category.name != original
        Text(isRenamed ? localized("這是內建的「其他」。找不到合適類別的 app 會放在這裡，所以不能刪除。")
            : localized("找不到合適類別的 app 會放在這裡，所以不能刪除。"))
            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if isRenamed {
            Button("改名為「其他」") {
                name = original
                commitName()
            }
            .controlSize(.small)
            .disabled(model.nameClash(original, for: id) != nil)
            if name != original { SameNameNote(model: model, name: original, id: id) }
        }
    }

    private func set<Value>(_ path: WritableKeyPath<DockCategory, Value>, _ value: Value) {
        guard var changed = category else { return }
        changed[keyPath: path] = value
        model.saveCategory(changed)
    }

    private func commitName() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != category?.name, model.nameClash(name, for: id) == nil else { return }
        set(\.name, name)
    }
}

/// Says under a category's name that it cannot be had, or that another one shares it already.
struct SameNameNote: View {
    let model: DockModel
    let name: String
    /// The category that is being named.
    let id: String

    var body: some View {
        if let other = model.nameClash(name, for: id) {
            NameTaken(other: other)
        } else if let other = model.category(named: name, besides: id) {
            Text("另一個類別也叫「\(other.name)」，改個名稱比較好分辨。")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NameTaken: View {
    let other: DockCategory

    var body: some View {
        Text("已經有「\(other.name)」了。")
            .font(.subheadline).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }
}
