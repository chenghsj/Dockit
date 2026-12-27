import AppKit
import DockSorterCore
import SwiftUI

/// Chooses what goes between categories. The preview above shows each change right away.
struct DividerEditor: View {
    let model: DockModel

    private var style: DividerStyle { model.settings.dividerStyle }
    /// The first category has nothing in front of it.
    private var separated: ArraySlice<DockCategory> { model.expandedCategories.dropFirst() }
    private var showsLines: Bool {
        usesWideLines || model.settings.spacer == .line || separated.contains { model.separator(before: $0.id) == .line }
    }
    private var usesWideLines: Bool {
        model.settings.spacer == .divider || separated.contains { model.separator(before: $0.id) == .divider }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("類別之間", selection: Binding { model.settings.spacer } set: { model.setSpacer($0) }) {
                ForEach([SpacerStyle.line, .divider, .small, .regular, .none], id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if showsLines {
                Picker("樣式", selection: choice(\.shape)) {
                    Text("實線").tag(DividerStyle.Shape.solid)
                    Text("虛線").tag(DividerStyle.Shape.dashed)
                    Text("點線").tag(DividerStyle.Shape.dotted)
                    Text("圓點").tag(DividerStyle.Shape.dot)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    slider(style.shape == .dot ? localized("大小") : localized("粗細"), \.thickness, DividerStyle.thicknessRange, step: 0.5) {
                        "\($0.formatted()) pt"
                    }
                    if style.shape != .dot {
                        slider(localized("長度"), \.length, DividerStyle.lengthRange, step: 0.05) {
                            $0.formatted(.percent.precision(.fractionLength(0)))
                        }
                    }
                    slider(localized("不透明度"), \.opacity, DividerStyle.opacityRange, step: 0.05) {
                        $0.formatted(.percent.precision(.fractionLength(0)))
                    }
                    GridRow {
                        Text("顏色")
                        colors.gridCellColumns(2)
                    }
                }

                HStack(alignment: .top) {
                    Text(usesWideLines
                        ? "寬線在 Dock 上佔一個 app 的寬度，滑過會顯示名稱。細線窄一半，也沒有名稱。"
                        : "細線由這個 app 畫在 Dock 上，app 要開著才看得到，否則只會看到間隔。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("恢復預設") { model.setDividerStyle(DividerStyle()) }
                        .disabled(style == DividerStyle())
                }
            }

            if !separated.isEmpty {
                Divider()
                HStack {
                    Text("個別設定").font(.headline)
                    Spacer()
                    Button("全部跟隨整體") { model.resetSeparators() }
                        .disabled(model.settings.separators.isEmpty)
                }
                Text("選擇每個類別前面放什麼。").font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(separated) { category in
                            HStack {
                                Label {
                                    Text(category.name).lineLimit(1)
                                } icon: {
                                    Image(systemName: category.symbol).foregroundStyle(category.color.color).frame(width: 20)
                                }
                                Spacer()
                                SeparatorPicker(model: model, category: category, title: String(localized: "「\(category.name)」前面"))
                                    .labelsHidden()
                                    .fixedSize()
                            }
                            .frame(height: 24)
                        }
                    }
                }
                .frame(height: min(CGFloat(separated.count) * 30, 180))
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private func choice<Value>(_ path: WritableKeyPath<DividerStyle, Value>) -> Binding<Value> {
        Binding { style[keyPath: path] } set: { set(path, $0) }
    }

    private func set<Value>(_ path: WritableKeyPath<DividerStyle, Value>, _ value: Value, recordsUndo: Bool = true) {
        var changed = style
        changed[keyPath: path] = value
        model.setDividerStyle(changed, recordsUndo: recordsUndo)
    }

    private func slider(
        _ name: String, _ path: WritableKeyPath<DividerStyle, Double>, _ range: ClosedRange<Double>, step: Double,
        format: (Double) -> String
    ) -> some View {
        GridRow {
            Text(name)
            Slider(value: Binding { style[keyPath: path] } set: {
                set(path, ($0 / step).rounded() * step, recordsUndo: false)
            }, in: range) { isEditing in
                if isEditing { model.recordDividerChange() }
            }
            .accessibilityLabel(name)
            Text(format(style[keyPath: path])).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
    }

    private var colors: some View {
        HStack(spacing: 8) {
            swatch(.gray, localized("灰色"), Color(white: 0.5))
            swatch(.white, localized("白色"), .white)
            swatch(.black, localized("黑色"), .black)
            swatch(.category, localized("依類別"), AngularGradient(
                colors: [.red, .orange, .green, .blue, .purple, .red], center: .center
            ))
            ColorPicker("自訂顏色", selection: Binding {
                if case .custom(let hex) = style.tint, let color = NSColor(hex: hex) { return Color(nsColor: color) }
                return .accentColor
            } set: { color in
                if let hex = NSColor(color).hex { set(\.tint, .custom(hex)) }
            }, supportsOpacity: false)
            .labelsHidden()
            .help("自訂顏色")
        }
    }

    private func swatch(_ tint: DividerStyle.Tint, _ name: String, _ fill: some ShapeStyle) -> some View {
        Button { set(\.tint, tint) } label: {
            Circle().fill(fill)
                .overlay { Circle().strokeBorder(.primary.opacity(0.2)) }
                .frame(width: 20, height: 20)
                .padding(3)
                .overlay { if style.tint == tint { Circle().strokeBorder(Color.accentColor, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(style.tint == tint ? .isSelected : [])
    }
}

/// What goes in front of one category.
struct SeparatorPicker: View {
    let model: DockModel
    let category: DockCategory
    let title: String

    var body: some View {
        Picker(title, selection: Binding { model.settings.separators[category.id] } set: {
            model.setSeparator($0, before: category.id)
        }) {
            Text("跟隨整體（\(model.settings.spacer.name)）").tag(SpacerStyle?.none)
            Divider()
            ForEach([SpacerStyle.line, .divider, .small, .regular, .none], id: \.self) { Text($0.name).tag(Optional($0)) }
        }
    }
}

private extension SpacerStyle {
    var name: String {
        switch self {
        case .line: localized("細線")
        case .divider: localized("寬線")
        case .small: localized("小間隔")
        case .regular: localized("大間隔")
        case .none: localized("無")
        }
    }
}
