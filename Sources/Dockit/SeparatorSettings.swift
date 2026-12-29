import AppKit
import DockitCore
import SwiftUI

/// What sets the categories apart in the Dock: what goes between them, how lines look, and whether the Dock
/// is in blocks. The preview in the main window shows each change right away.
struct SeparatorSettings: View {
    let model: DockModel
    @State private var maySplit = DockCover.isAllowed

    private var style: DividerStyle { model.settings.dividerStyle }
    /// The first category has nothing in front of it.
    private var separated: ArraySlice<DockCategory> { model.expandedCategories.dropFirst() }
    /// Thin lines are not drawn in a Dock in blocks, so there is nothing to choose for them.
    private var showsLines: Bool {
        usesWideLines || !(model.settings.splitsDock && maySplit) && (model.settings.separatesRunning
            || model.settings.spacer == .line || separated.contains { model.separator(before: $0.id) == .line })
    }
    private var usesWideLines: Bool {
        model.settings.spacer == .divider || separated.contains { model.separator(before: $0.id) == .divider }
    }

    var body: some View {
        Form {
            Section {
                Picker("類別之間", selection: Binding { model.settings.spacer } set: { model.setSpacer($0) }) {
                    ForEach([SpacerStyle.line, .divider, .small, .regular, .none], id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                if !separated.isEmpty {
                    LabeledContent {
                        Button("全部跟隨整體") { model.resetSeparators() }.disabled(model.settings.separators.isEmpty)
                    } label: {
                        Text("個別類別")
                        Text("要讓某個類別前面不一樣，在主視窗的預覽點那一處分隔。")
                    }
                }
                Toggle(isOn: Binding { model.settings.separatesRunning } set: { model.setSeparatesRunning($0) }) {
                    Text("在沒有固定的執行中 app 前面加細線")
                    Text("開著但不在排列裡的 app 會排在最後面，子群組裡的 app 也是。這條線把它們和固定的 app 分開")
                }
            }
            if showsLines { lines }
            blocks
        }
        .settingsPage()
        .onAppear { maySplit = DockCover.isAllowed }
    }

    private var lines: some View {
        Section {
            Picker("樣式", selection: choice(\.shape)) {
                Text("實線").tag(DividerStyle.Shape.solid)
                Text("虛線").tag(DividerStyle.Shape.dashed)
                Text("點線").tag(DividerStyle.Shape.dotted)
                Text("圓點").tag(DividerStyle.Shape.dot)
            }
            .pickerStyle(.segmented)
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
            LabeledContent("顏色") { colors }
        } header: {
            Text("線的樣式")
        } footer: {
            HStack(alignment: .top) {
                note(usesWideLines
                    ? localized("寬線在 Dock 上佔一個 app 的寬度，滑過會顯示名稱。細線窄一半，也沒有名稱。")
                    : localized("細線由這個 app 畫在 Dock 上，app 要開著才看得到，否則只會看到間隔。"))
                Spacer()
                Button("恢復預設") { model.setDividerStyle(DividerStyle()) }
                    .controlSize(.small)
                    .disabled(style == DividerStyle())
            }
        }
    }

    private var blocks: some View {
        Section {
            Toggle(isOn: Binding { model.settings.splitsDock } set: { model.setSplitsDock($0) }) {
                Text("把 Dock 分成區塊")
                Text("類別之間的間隔看起來是斷開的，每個類別自成一塊。這個 app 開著時才有。")
            }
            if model.settings.splitsDock {
                // What keeps the blocks from showing comes before how they look.
                if !maySplit {
                    HStack(alignment: .firstTextBaseline) {
                        note(localized("需要系統允許。按「允許…」會打開系統設定的「螢幕與系統錄音」，在那裡打開這個 app，再重新打開它。"))
                        Spacer()
                        Button("允許…") { DockCover.ask() }.controlSize(.small)
                    }
                }
                LabeledContent {
                    Picker("區塊距離", selection: Binding { model.settings.blockDistance } set: { model.setBlockDistance($0) }) {
                        Text("小").tag(BlockDistance.small)
                        Text("中").tag(BlockDistance.medium)
                        Text("大").tag(BlockDistance.large)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                } label: {
                    Text("區塊距離")
                    Text("Dock 上間隔的寬度，每一處都一樣。按「套用到 Dock」才會改變。")
                }
                LabeledContent {
                    slider(
                        localized("區塊留白"), Binding { model.settings.blockPadding } set: { model.setBlockPadding($0) },
                        in: SorterSettings.blockPaddings, from: localized("窄"), to: localized("寬")
                    )
                } label: {
                    Text("區塊留白")
                    Text("每一塊兩端比圖示多出的空間。")
                }
                LabeledContent {
                    slider(
                        localized("圓角"), Binding { model.settings.blockCorner } set: { model.setBlockCorner($0) },
                        in: SorterSettings.blockCorners, from: localized("無"), to: localized("最圓")
                    )
                } label: {
                    Text("圓角")
                    Text("比 Dock 原本更方時，兩端的角是照旁邊的顏色補上去的。")
                }
            }
        } footer: {
            HStack(alignment: .top) {
                note(localized("間隔處顯示的是 Dock 後面的畫面，所以要錄下螢幕上 Dock 所在的那一條。畫面只用來顯示，不會存下來。用細線分隔時線不會畫出來，用寬線或不放分隔的地方不會斷開。"))
                // The sliders show no numbers, so where they stood to begin with is not found by hand.
                if model.settings.splitsDock {
                    Spacer()
                    Button("恢復預設") { model.resetBlocks() }
                        .controlSize(.small)
                        .disabled(model.hasStandardBlocks)
                }
            }
        }
    }

    /// From one end of what it sets to the other, which are named at its ends.
    private func slider(
        _ name: String, _ value: Binding<Double>, in range: ClosedRange<Double>, from least: String, to most: String
    ) -> some View {
        Slider(value: value, in: range) {
            Text(name)
        } minimumValueLabel: {
            Text(least).font(.caption).foregroundStyle(.secondary)
        } maximumValueLabel: {
            Text(most).font(.caption).foregroundStyle(.secondary)
        }
        .labelsHidden()
        .frame(width: settingsControlWidth)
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
        LabeledContent(name) {
            HStack {
                Slider(value: Binding { style[keyPath: path] } set: {
                    set(path, ($0 / step).rounded() * step, recordsUndo: false)
                }, in: range) { isEditing in
                    if isEditing { model.recordDividerChange() }
                }
                .accessibilityLabel(name)
                Text(format(style[keyPath: path])).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
            }
            .frame(width: settingsControlWidth)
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
    /// A list of radio buttons shows a line between its choices as one more, empty choice.
    var isMenu = true

    var body: some View {
        Picker(title, selection: Binding { model.settings.separators[category.id] } set: {
            model.setSeparator($0, before: category.id)
        }) {
            Text("跟隨整體（\(model.settings.spacer.name)）").tag(SpacerStyle?.none)
            if isMenu { Divider() }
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
