import DockitCore
import SwiftUI

/// The Dock itself: the colour behind it, which the app puts there while it runs, and how the Dock comes
/// and goes. The latter are the Dock's own settings, so they wait for "apply" like the arrangement.
struct DockSettings: View {
    let model: DockModel

    var body: some View {
        Form {
            Section {
                LabeledContent("Dock 底色") {
                    HStack {
                        ColorPicker("Dock 底色", selection: Binding {
                            Color(nsColor: model.dockTint ?? NSColor.gray.withAlphaComponent(0.5))
                        } set: { model.setDockTint(NSColor($0)) }, supportsOpacity: true)
                        .labelsHidden()
                        Button("不上色") { model.setDockTint(nil) }.disabled(model.dockTint == nil)
                    }
                }
            } footer: {
                note(localized("顏色和不透明度都在色塊裡調。墊在 Dock 後面，這個 app 開著時才有。"))
            }
            Section {
                Picker("Dock 位置", selection: Binding { model.timing.side ?? .bottom } set: { set(\.side, $0) }) {
                    Text("左邊").tag(DockSide.left)
                    Text("下方").tag(DockSide.bottom)
                    Text("右邊").tag(DockSide.right)
                }
                .pickerStyle(.segmented)
                Toggle("自動隱藏 Dock", isOn: Binding { model.timing.hides } set: { set(\.hides, $0) })
                Group {
                    slider(localized("出現前等待"), \.delay, standard: DockTiming.systemDelay, zero: localized("立即"))
                    slider(localized("動畫長度"), \.duration, standard: DockTiming.systemDuration, zero: localized("無動畫"))
                }
                .disabled(!model.timing.hides)
                LabeledContent {
                    Picker("開啟中 app 的指示燈", selection: Binding { model.marks } set: { model.setMarks($0) }) {
                        Text("不顯示").tag(DockModel.Marks.none)
                        Text("系統的圓點").tag(DockModel.Marks.system)
                        Text("自訂").tag(DockModel.Marks.own)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                } label: {
                    Text("開啟中 app 的指示燈")
                    if model.marks == .own {
                        Text("系統的圓點只有一種樣子。自訂的由這個 app 畫在 Dock 上，開著時才有。")
                    }
                }
            } header: {
                Text("Dock 的位置和出現方式")
            } footer: {
                HStack(alignment: .top) {
                    note(localized("按「套用」後生效。這些和系統設定裡的是同一個，在那裡改了這裡也會跟著。子群組的彈出視窗會跟著圓點的設定。"))
                    Spacer()
                    Button("系統預設") {
                        model.setTiming(DockTiming(
                            hides: model.timing.hides, showsIndicators: model.timing.showsIndicators, side: model.timing.side
                        ))
                    }
                    .controlSize(.small)
                    .disabled(model.timing.delay == nil && model.timing.duration == nil)
                }
            }
            if model.marks == .own { indicator }
        }
        .settingsPage()
    }

    private var style: IndicatorStyle { model.settings.indicator }

    /// What this app's own marks look like. None of it touches the Dock, so it shows at once.
    private var indicator: some View {
        Section {
            Picker("形狀", selection: Binding { style.shape } set: { change(\.shape, $0) }) {
                Text("圓點").tag(IndicatorStyle.Shape.dot)
                Text("橫線").tag(IndicatorStyle.Shape.bar)
            }
            .pickerStyle(.segmented)
            look(style.shape == .dot ? localized("大小") : localized("粗細"), \.size, IndicatorStyle.sizeRange, step: 1) {
                "\($0.formatted()) pt"
            }
            if style.shape == .bar {
                look(localized("長度"), \.length, IndicatorStyle.lengthRange, step: 0.05) {
                    $0.formatted(.percent.precision(.fractionLength(0)))
                }
            }
            look(localized("不透明度"), \.opacity, IndicatorStyle.opacityRange, step: 0.05) {
                $0.formatted(.percent.precision(.fractionLength(0)))
            }
            LabeledContent("顏色") { TintSwatches(tint: Binding { style.tint } set: { change(\.tint, $0) }) }
        } header: {
            Text("指示燈的樣式")
        } footer: {
            HStack(alignment: .top) {
                note(localized("按「套用」後才會換上。"))
                Spacer()
                Button("恢復預設") { model.setIndicator(IndicatorStyle()) }
                    .controlSize(.small)
                    .disabled(style == style.keepingLook(of: IndicatorStyle()))
            }
        }
    }

    private func change<Value>(_ path: WritableKeyPath<IndicatorStyle, Value>, _ value: Value, recordsUndo: Bool = true) {
        var changed = style
        changed[keyPath: path] = value
        model.setIndicator(changed, recordsUndo: recordsUndo)
    }

    private func look(
        _ name: String, _ path: WritableKeyPath<IndicatorStyle, Double>, _ range: ClosedRange<Double>, step: Double,
        format: (Double) -> String
    ) -> some View {
        LabeledContent(name) {
            HStack {
                Slider(value: Binding { style[keyPath: path] } set: {
                    change(path, ($0 / step).rounded() * step, recordsUndo: false)
                }, in: range) { isEditing in
                    if isEditing { model.recordIndicatorChange() }
                }
                .accessibilityLabel(name)
                Text(format(style[keyPath: path])).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
            }
            .frame(width: settingsControlWidth)
        }
    }

    private func set<Value>(_ path: WritableKeyPath<DockTiming, Value>, _ value: Value, recordsUndo: Bool = true) {
        var changed = model.timing
        changed[keyPath: path] = value
        model.setTiming(changed, recordsUndo: recordsUndo)
    }

    private func slider(
        _ name: String, _ path: WritableKeyPath<DockTiming, Double?>, standard: Double, zero: String
    ) -> some View {
        LabeledContent(name) {
            HStack {
                Slider(value: Binding { model.timing[keyPath: path] ?? standard } set: {
                    set(path, ($0 / 0.05).rounded() * 0.05, recordsUndo: false)
                }, in: 0...1) { isEditing in
                    if isEditing { model.recordTimingChange() }
                }
                .accessibilityLabel(name)
                Text(model.timing[keyPath: path] ?? standard == 0 ? zero
                    : String(localized: "\((model.timing[keyPath: path] ?? standard).formatted(.number.precision(.fractionLength(2)))) 秒", bundle: .shown))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
            }
            .frame(width: settingsControlWidth)
        }
    }
}
