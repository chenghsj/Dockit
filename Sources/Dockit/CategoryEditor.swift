import DockitCore
import SwiftUI

struct CategoryEditor: View {
    let model: DockModel
    @State var category: DockCategory
    let isNew: Bool
    let save: (DockCategory) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var search = ""
    @State private var section = SymbolCatalog.common
    private let catalog = SymbolCatalog.shared

    private var name: String { category.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !name.isEmpty && model.nameClash(name, for: category.id) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(isNew ? "新增類別" : "編輯類別").font(.title3.bold())
                Spacer()
                Image(systemName: category.symbol).font(.title2).foregroundStyle(category.color.color)
            }
            TextField("名稱", text: $category.name, prompt: Text("例如：學習"))
                .textFieldStyle(.roundedBorder)
                .onSubmit(commit)
            SameNameNote(model: model, name: category.name, id: category.id)
            HStack(spacing: 10) {
                ForEach(CategoryColor.allCases, id: \.self) { option in
                    Button { category.color = option } label: {
                        Circle().fill(option.color).frame(width: 20, height: 20)
                            .padding(3)
                            .overlay { if category.color == option { Circle().strokeBorder(.primary, lineWidth: 2) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(category.color == option ? .isSelected : [])
                }
            }
            symbolPicker
            // The button comes with the first category of one's own, so until then nothing else tells of it.
            if isNew, !model.hasOwnCategories, model.sortingModel.availability() != .never {
                Label("建好後，可以用工具列的魔術棒把 app 分進來。", systemImage: "wand.and.stars")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("儲存", action: commit).keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    @ViewBuilder
    private var symbolPicker: some View {
        let symbols = catalog.symbols(in: section, matching: search)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SearchField(prompt: localized("搜尋圖示"), text: $search)
                Picker("圖示分類", selection: $section) {
                    ForEach(catalog.categories) { Text($0.name).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(!search.isEmpty)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 9), spacing: 6) {
                    ForEach(symbols, id: \.self) { symbol in symbolButton(symbol) }
                }
                .padding(2)
            }
            .frame(height: 230)
            .overlay {
                if symbols.isEmpty {
                    Text("沒有符合的圖示，可以換個詞或試試英文").foregroundStyle(.secondary)
                }
            }
            Text("\(symbols.count) 個圖示").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func symbolButton(_ symbol: String) -> some View {
        let isSelected = category.symbol == symbol
        return Button { category.symbol = symbol } label: {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(isSelected ? category.color.color : .primary)
                .background(isSelected ? category.color.color.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(symbol)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func commit() {
        guard canSave else { return }
        category.name = name
        save(category)
        dismiss()
    }
}

extension CategoryColor {
    var name: String {
        switch self {
        case .blue: localized("藍色")
        case .teal: localized("藍綠色")
        case .mint: localized("薄荷色")
        case .green: localized("綠色")
        case .orange: localized("橘色")
        case .red: localized("紅色")
        case .pink: localized("粉紅色")
        case .purple: localized("紫色")
        case .indigo: localized("靛色")
        case .brown: localized("棕色")
        case .gray: localized("灰色")
        }
    }
}
