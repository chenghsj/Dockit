import DockitCore
import SwiftUI

/// Asks before all apps go back to the built-in categories, and shows which one goes where. That says it without
/// a word about the rules that decide it.
struct ReturnSheet: View {
    let model: DockModel
    @Environment(\.dismiss) private var dismiss
    @State private var returns: [DockModel.Return]
    @State private var splitsGroups: Bool
    @State private var isDone = false
    /// How tall the list is, to scroll only when it is long.
    @State private var height: CGFloat = 0

    init(model: DockModel) {
        self.model = model
        _returns = State(initialValue: model.returns)
        _splitsGroups = State(initialValue: model.resettingSplitsGroups)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("要把這些 app 移回內建類別嗎？").font(.title3.bold())
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    ForEach(returns) { row($0) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .frame(height: min(height, 300))
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text("你自己移的也會移回。按「套用」後 Dock 才會改變。")
                if splitsGroups { Text("有些子群組會散開。") }
            }
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("移回") {
                    isDone = true
                    model.resetAssignments()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(returns.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
        // The wand may still be at work. What was moved back stays on the list while the sheet closes.
        .onChange(of: model.placement) {
            guard !isDone else { return }
            returns = model.returns
            splitsGroups = model.resettingSplitsGroups
        }
    }

    private func row(_ item: DockModel.Return) -> some View {
        GridRow {
            HStack(spacing: 8) {
                Image(nsImage: model.icon(for: item.tile)).resizable().frame(width: 24, height: 24)
                Text(item.tile.label).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            name(item.from).foregroundStyle(.secondary)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            name(item.to)
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ category: DockCategory) -> some View {
        HStack(spacing: 5) {
            Image(systemName: category.symbol).foregroundStyle(category.color.color).frame(width: 18)
            Text(category.name).lineLimit(1)
        }
    }
}
