import AppKit
import DockitCore
import SwiftUI

/// What sets the categories apart in the Dock: what goes between them, how lines look, and whether the Dock
/// is in blocks. The preview above the settings shows each change right away.
struct SeparatorSettings: View {
    let model: DockModel
    private var maySplit: Bool { Permissions.shared.mayRecordScreen }
    /// Whether the Dock's places are not to be had, so that neither lines nor blocks can be drawn.
    @State private var lacksPlaces = DockWatcher.lacksPermission

    private var style: DividerStyle { model.settings.dividerStyle }
    /// Each has a place in front of it. For the first one that is the place after the Finder.
    private var separated: [DockCategory] { model.expandedCategories }
    /// Whether there is any line, wide or thin, so that there is something to choose for them.
    private var showsLines: Bool { usesWideLines || usesThinLines }
    private var usesThinLines: Bool {
        // In a Dock in blocks the gap in front of the running apps is where it is cut, and has no line.
        BlockLook(model.settings.look, isAllowed: maySplit).drawsRunningLine
            || model.settings.currentSpacer.kind == .line || separated.contains { model.separator(before: $0.id).kind == .line }
    }
    private var usesWideLines: Bool {
        model.settings.currentSpacer.kind == .divider || separated.contains { model.separator(before: $0.id).kind == .divider }
    }

    var body: some View {
        Form {
            if lacksPlaces {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("現在畫不出線和區塊")
                            note(localized("Dock 在螢幕側邊、會放大或顯示最近使用的 app 時，各個項目在哪裡只有 Dock 自己知道，要系統允許才問得到。按「允許…」會打開系統設定的「覆蓋系統與 App 防護」，在那裡按「加入」並選這個 app。"))
                        }
                        Spacer()
                        Button("允許…") { Permissions.shared.ask(for: .readingDock) }.controlSize(.small)
                    }
                }
            }
            // Which Dock the separators below are for comes first: each of the two has its own.
            Section {
                Toggle(isOn: Binding { model.settings.splitsDock } set: { model.setSplitsDock($0) }) {
                    Text("把 Dock 分成區塊")
                    Text("類別之間的間隔看起來是斷開的，每個類別自成一塊。這個 app 開著時才有。")
                }
                if model.settings.splitsDock, !maySplit {
                    HStack(alignment: .firstTextBaseline) {
                        note(localized("需要系統允許。按「允許…」會打開系統設定的「螢幕與系統錄音」，在那裡打開這個 app，再重新打開它。"))
                        Spacer()
                        Button("允許…") { Permissions.shared.ask(for: .recordingScreen) }.controlSize(.small)
                    }
                }
                if model.settings.splitsDock, maySplit { loginHint }
            } footer: {
                note(localized("間隔處顯示的是 Dock 後面的畫面，所以要錄下螢幕上 Dock 所在的那一條。畫面只用來顯示，不會存下來。"))
            }
            Section {
                LabeledContent {
                    Picker("類別之間", selection: Binding { model.settings.currentSpacer.kind } set: {
                        model.setSpacer(model.settings.currentSpacer.changed(to: $0))
                    }) {
                        ForEach(model.separatorKinds, id: \.self) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                } label: {
                    Text("類別之間")
                    if model.settings.splitsDock {
                        Text("分成區塊的 Dock 有自己的一套。間隔處斷開，細線、寬線和無不會斷開。")
                    }
                }
                SeparatorFit(model: model, separator: model.settings.currentSpacer) { model.setSpacer($0) }
                if !separated.isEmpty {
                    LabeledContent {
                        Button("全部跟隨整體") { model.resetSeparators() }.disabled(!model.hasOwnSeparators)
                    } label: {
                        Text("個別的地方")
                        Text("要讓某一處不一樣，在上面的預覽點那一處。Finder 後面也可以點，那裡原本什麼都不放。")
                    }
                }
                LabeledContent {
                    EndSeparatorPicker(model: model, place: .running)
                } label: {
                    Text(EndPlace.running.name)
                    Text("開著但不在排列裡的 app 會排在最後面，子群組裡的 app 也是。")
                }
                // In one piece the Dock has its own line there, and that is all.
                if model.settings.splitsDock {
                    LabeledContent {
                        EndSeparatorPicker(model: model, place: .folders)
                    } label: {
                        Text(EndPlace.folders.name)
                        Text("細線是 Dock 自己的那條線。間隔把它蓋掉，資料夾和垃圾桶自成一塊。")
                    }
                }
                // Here, where a thin line is chosen, and not with the look of the lines, which is out of sight at first.
                // With blocks it is up there with them.
                if usesThinLines, !(model.settings.splitsDock && maySplit) { loginHint }
            }
            if showsLines { lines }
            if model.settings.splitsDock { blocks }
        }
        .settingsPage()
        // The permission counts as soon as it is given, in the system's settings and so while this page is open.
        // It is no longer needed once the Dock is made a plain one there, either.
        .task {
            repeat {
                lacksPlaces = DockWatcher.lacksPermission
                try? await Task.sleep(for: .seconds(1))
            } while lacksPlaces && !Task.isCancelled
        }
    }

    /// Lines and blocks are gone after a restart until the app is opened, which nothing else here says.
    /// Not while they cannot be drawn anyway: one thing to see to at a time.
    @ViewBuilder
    private var loginHint: some View {
        if !LoginItem.shared.isOn, !lacksPlaces {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    note(localized("重新開機或登入後，要先打開這個 app，才看得到細線和區塊。"))
                    if let error = LoginItem.shared.error { Text(error).font(.subheadline).foregroundStyle(.red) }
                }
                Spacer()
                Button("登入時自動開啟") { LoginItem.shared.set(true) }.controlSize(.small)
            }
        }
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
            SliderRow(
                name: style.shape == .dot ? localized("大小") : localized("粗細"), value: choice(\.thickness),
                range: DividerStyle.thicknessRange, step: 0.5, text: "\(style.thickness.formatted()) pt", hold: model.holdSlider
            )
            if style.shape != .dot {
                SliderRow(
                    name: localized("長度"), value: choice(\.length), range: DividerStyle.lengthRange, step: 0.05,
                    text: percent(style.length), hold: model.holdSlider
                )
            }
            SliderRow(
                name: localized("不透明度"), value: choice(\.opacity), range: DividerStyle.opacityRange, step: 0.05,
                text: percent(style.opacity), hold: model.holdSlider
            )
            LabeledContent("顏色") { colors }
        } header: {
            Text("線的樣式")
        } footer: {
            HStack(alignment: .top) {
                note(usesWideLines
                    ? localized("寬線在 Dock 上佔一個 app 的寬度，滑過會顯示名稱。細線沒有名稱，寬度和位置都可以調。")
                    : localized("細線由這個 app 畫在 Dock 上，app 要開著才看得到，否則只會看到間隔。"))
                Spacer()
                Button("恢復預設") { model.setDividerStyle(DividerStyle()) }
                    .controlSize(.small)
                    .disabled(style == DividerStyle())
            }
        }
    }

    /// How far two blocks look apart at a gap as wide as all categories have. Nothing where they have no gap
    /// between them.
    private var blockDistance: String {
        let between = model.settings.currentSpacer
        guard between.kind == .gap else { return "" }
        let open = BlockRoom.open(of: between.halves, padding: model.settings.blockPadding)
        return String(localized: "兩塊看起來相距約 \(open.formatted(.number.precision(.fractionLength(0...1)))) 個圖示。", bundle: .shown)
    }

    /// How the blocks look. None of it touches the Dock itself.
    private var blocks: some View {
        Section {
            LabeledContent {
                SliderBetween(
                    name: localized("區塊留白"), value: Binding { model.settings.blockPadding } set: { model.setBlockPadding($0) },
                    range: DockLook.blockPaddings, least: localized("窄"), most: localized("寬"), hold: model.holdSlider
                )
            } label: {
                Text("區塊留白")
                Text("每一塊兩端比圖示多出的空間。\(blockDistance)")
            }
            LabeledContent {
                SliderBetween(
                    name: localized("圓角"), value: Binding { model.settings.blockCorner } set: { model.setBlockCorner($0) },
                    range: DockLook.blockCorners, least: localized("無"), most: localized("最圓"), hold: model.holdSlider
                )
            } label: {
                Text("圓角")
                Text("比 Dock 原本更方時，兩端的角是照旁邊的顏色補上去的。")
            }
        } footer: {
            // The sliders show no numbers, so where they stood to begin with is not found by hand.
            HStack(alignment: .top) {
                note(localized("一塊裡面圖示和圖示的距離由 Dock 決定，這裡改不了。"))
                Spacer()
                Button("恢復預設") { model.resetBlocks() }
                    .controlSize(.small)
                    .disabled(model.hasStandardBlocks)
            }
        }
    }

    private func choice<Value>(_ path: WritableKeyPath<DividerStyle, Value>) -> Binding<Value> {
        Binding { style[keyPath: path] } set: {
            var changed = style
            changed[keyPath: path] = $0
            model.setDividerStyle(changed)
        }
    }

    private var colors: some View {
        TintSwatches(tint: choice(\.tint))
    }
}

/// The colours a line or a mark can have: three plain ones, the colour of the category, or any other.
struct TintSwatches: View {
    @Binding var tint: DividerStyle.Tint

    var body: some View {
        HStack(spacing: 8) {
            swatch(.gray, localized("灰色"), Color(white: 0.5))
            swatch(.white, localized("白色"), .white)
            swatch(.black, localized("黑色"), .black)
            swatch(.category, localized("依類別"), AngularGradient(
                colors: [.red, .orange, .green, .blue, .purple, .red], center: .center
            ))
            ColorPicker("自訂顏色", selection: Binding {
                if case .custom(let hex) = tint, let color = NSColor(hex: hex) { return Color(nsColor: color) }
                return .accentColor
            } set: { color in
                if let hex = NSColor(color).hex { tint = .custom(hex) }
            }, supportsOpacity: false)
            .labelsHidden()
            .help("自訂顏色")
        }
    }

    private func swatch(_ choice: DividerStyle.Tint, _ name: String, _ fill: some ShapeStyle) -> some View {
        Button { tint = choice } label: {
            Circle().fill(fill)
                .overlay { Circle().strokeBorder(.primary.opacity(0.2)) }
                .frame(width: 20, height: 20)
                .padding(3)
                .overlay { if tint == choice { Circle().strokeBorder(Color.accentColor, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(tint == choice ? .isSelected : [])
    }
}

/// What goes in front of one category: what all categories have, or something of its own.
struct SeparatorPicker: View {
    let model: DockModel
    let category: DockCategory
    let title: String
    /// All choices in a list, without the title, as in the preview's popover. Else a menu.
    var isList = false

    var body: some View {
        // After the Finder there is nothing unless chosen, so nothing to follow.
        let isFirst = category.id == model.expandedCategories.first?.id
        let own = isFirst ? model.separator(before: category.id, isFirst: true) : model.settings.currentSeparators[category.id]
        let picker = Picker(title, selection: Binding { own?.kind } set: { kind in
            // Its own to begin with is what it had by following. A gap where there was none is as wide
            // as those between the other categories, and not the narrowest there is.
            let overall = model.settings.currentSpacer
            model.setSeparator(kind.map { (own ?? overall).changed(to: $0, like: overall) }, before: category.id)
        }) {
            if !isFirst {
                Text("跟隨整體（\(model.settings.currentSpacer.kind.name)）").tag(Separator.Kind?.none)
                // A list of radio buttons shows a line between its choices as one more, empty choice.
                if !isList { Divider() }
            }
            ForEach(model.separatorKinds, id: \.self) { Text($0.name).tag(Optional($0)) }
        }
        if isList { picker.pickerStyle(.radioGroup).labelsHidden() } else { picker }
        if let own {
            // Both places this is in are popovers.
            SeparatorFit(model: model, separator: own, isNarrow: true) { model.setSeparator($0, before: category.id) }
        }
    }
}

/// What goes in one of the two places after the last app.
struct EndSeparatorPicker: View {
    let model: DockModel
    let place: EndPlace
    /// All choices in a list, as in the preview's popover. Else side by side.
    var isList = false

    var body: some View {
        let kinds = place == .running ? model.runningSeparatorKinds : model.foldersSeparatorKinds
        let picker = Picker(place.name, selection: Binding {
            place == .running ? model.settings.runningSeparator.kind : model.foldersSeparatorKind
        } set: { kind in
            if place == .running { model.setRunningSeparator(kind) } else { model.setFoldersSeparator(kind) }
        }) {
            ForEach(kinds, id: \.self) { Text($0.name).tag($0) }
        }
        .labelsHidden()
        if isList { picker.pickerStyle(.radioGroup) } else { picker.pickerStyle(.segmented).fixedSize() }
    }
}

/// How wide a gap is, and where a thin line is in its gap. For what all categories have and for one place alike.
struct SeparatorFit: View {
    let model: DockModel
    let separator: Separator
    /// Under one another in a narrow popover, where a form's rows of name and control have no room.
    var isNarrow = false
    let set: (Separator) -> Void

    /// A Dock at a side goes from the top down.
    private var isAcross: Bool { (model.timing.side ?? .bottom) != .bottom }
    private var before: String { isAcross ? localized("上") : localized("左") }
    private var after: String { isAcross ? localized("下") : localized("右") }

    /// In items, which is what stays the same when the Dock gets larger or smaller.
    private static func items(_ halves: Double) -> String {
        (halves / 2).formatted(.number.precision(.fractionLength(0...2)))
    }

    var body: some View {
        if separator.isGap {
            if isNarrow {
                HStack { Text("寬度"); Spacer(minLength: 12); width }
            } else {
                LabeledContent("寬度") { width }
            }
        }
        if separator.kind == .line {
            if isNarrow {
                VStack(alignment: .leading, spacing: 4) { Text("線的位置"); position }
            } else {
                LabeledContent("線的位置") { position }
            }
        }
        if separator.kind == .divider {
            Text("寬線佔一個圖示，線在正中間。").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var width: some View {
        Stepper(value: Binding { separator.halves } set: {
            set(Separator(separator.kind, halves: $0, position: separator.position))
        }, in: Separator.widths) {
            Text("\(Self.items(Double(separator.halves))) 個圖示").monospacedDigit()
        }
        .accessibilityLabel("寬度")
    }

    private var position: some View {
        VStack(alignment: .trailing, spacing: 2) {
            SliderBetween(name: localized("線的位置"), value: Binding { separator.position } set: { value in
                // The middle is found again without trying.
                let position = abs(value - 0.5) < 0.04 ? 0.5 : (value * 100).rounded() / 100
                set(Separator(.line, halves: separator.halves, position: position))
            }, range: 0...1, least: before, most: after, hold: model.holdSlider)
            let width = Double(separator.halves)
            Text("\(before) \(Self.items(width * separator.position)) · \(after) \(Self.items(width * (1 - separator.position))) 個圖示")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

extension Separator {
    /// The same place as another kind: as wide where that has a choice, with a line in the middle.
    /// Where this one has no width, it is as wide as `other`, if that has one.
    func changed(to kind: Kind, like other: Separator? = nil) -> Separator {
        kind == self.kind ? self : Separator(kind, halves: isGap ? halves : other.flatMap { $0.isGap ? $0.halves : nil } ?? 1)
    }
}

extension Separator.Kind {
    var name: String {
        switch self {
        case .line: localized("細線")
        case .divider: localized("寬線")
        case .gap: localized("間隔")
        case .none: localized("無")
        }
    }
}
