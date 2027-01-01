import DockitCore
import SwiftUI

/// The Dock itself: the colour behind it, which the app puts there while it runs, and how the Dock comes
/// and goes. The latter are the Dock's own settings, so they wait for "apply" like the arrangement.
struct DockSettings: View {
    let model: DockModel
    /// Whether the Dock's places are not to be had, so that neither the colour nor the marks can be drawn.
    @State private var lacksPlaces = DockWatcher.lacksPermission

    var body: some View {
        Form {
            // Only with something chosen that needs it. The marks would leave the Dock with none at all.
            if lacksPlaces, model.dockTint != nil || model.marks == .own { PlacesRequest() }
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
                    slider(localized("出現前等待"), \.delay, standard: DockTiming.systemDelay, zero: localized("立即")) {
                        String(localized: "\($0) 秒", bundle: .shown)
                    }
                    slider(localized("動畫長度"), \.duration, standard: DockTiming.systemDuration, zero: localized("無動畫")) {
                        // Not seconds: the Dock takes it as a share of the slide it comes with.
                        String(localized: "\($0) 倍", bundle: .shown)
                    }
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
                    note(localized("按「套用」後生效。位置和自動隱藏與系統設定同步。子群組的彈出視窗跟著系統圓點的設定。"))
                    Spacer()
                    Button("重設等待和動畫") {
                        var standard = model.timing
                        (standard.delay, standard.duration) = (nil, nil)
                        model.setTiming(standard)
                    }
                    .controlSize(.small)
                    .disabled(model.timing.delay == nil && model.timing.duration == nil)
                }
            }
            if model.marks == .own { indicator }
        }
        .settingsPage()
        .watchesPlaces($lacksPlaces)
    }

    private var style: IndicatorStyle { model.settings.indicator }

    /// What this app's own marks look like. None of it touches the Dock itself.
    private var indicator: some View {
        Section {
            Picker("形狀", selection: choice(\.shape)) {
                Text("圓點").tag(IndicatorStyle.Shape.dot)
                Text("橫線").tag(IndicatorStyle.Shape.bar)
            }
            .pickerStyle(.segmented)
            SliderRow(
                name: style.shape == .dot ? localized("大小") : localized("粗細"), value: choice(\.size),
                range: IndicatorStyle.sizeRange, step: 1, text: "\(style.size.formatted()) pt", hold: model.holdSlider
            )
            if style.shape == .bar {
                SliderRow(
                    name: localized("長度"), value: choice(\.length), range: IndicatorStyle.lengthRange, step: 0.05,
                    text: percent(style.length), hold: model.holdSlider
                )
            }
            SliderRow(
                name: localized("不透明度"), value: choice(\.opacity), range: IndicatorStyle.opacityRange, step: 0.05,
                text: percent(style.opacity), hold: model.holdSlider
            )
            LabeledContent("顏色") { TintSwatches(tint: choice(\.tint)) }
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

    private func choice<Value>(_ path: WritableKeyPath<IndicatorStyle, Value>) -> Binding<Value> {
        Binding { style[keyPath: path] } set: {
            var changed = style
            changed[keyPath: path] = $0
            model.setIndicator(changed)
        }
    }

    private func set<Value>(_ path: WritableKeyPath<DockTiming, Value>, _ value: Value) {
        var changed = model.timing
        changed[keyPath: path] = value
        model.setTiming(changed)
    }

    private func slider(
        _ name: String, _ path: WritableKeyPath<DockTiming, Double?>, standard: Double, zero: String,
        text: (String) -> String
    ) -> some View {
        let value = model.timing[keyPath: path] ?? standard
        return SliderRow(
            name: name, value: Binding { model.timing[keyPath: path] ?? standard } set: { set(path, $0) },
            range: 0...1, step: 0.05,
            text: value == 0 ? zero : text(value.formatted(.number.precision(.fractionLength(2)))),
            textWidth: 56, hold: model.holdSlider
        )
    }
}
