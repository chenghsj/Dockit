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
                Toggle("自動隱藏 Dock", isOn: Binding { model.timing.hides } set: { set(\.hides, $0) })
                Group {
                    slider(localized("出現前等待"), \.delay, standard: DockTiming.systemDelay, zero: localized("立即"))
                    slider(localized("動畫長度"), \.duration, standard: DockTiming.systemDuration, zero: localized("無動畫"))
                }
                .disabled(!model.timing.hides)
                Toggle("在開啟的 app 下方顯示圓點", isOn: Binding { model.timing.showsIndicators ?? true } set: {
                    set(\.showsIndicators, $0)
                })
            } header: {
                Text("Dock 出現方式")
            } footer: {
                HStack(alignment: .top) {
                    note(localized("按「套用到 Dock」後生效。圓點的設定和系統設定是同一個，子群組的彈出視窗也會跟著。"))
                    Spacer()
                    Button("系統預設") {
                        model.setTiming(DockTiming(hides: model.timing.hides, showsIndicators: model.timing.showsIndicators))
                    }
                    .controlSize(.small)
                    .disabled(model.timing.delay == nil && model.timing.duration == nil)
                }
            }
        }
        .settingsPage()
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
                    : String(localized: "\((model.timing[keyPath: path] ?? standard).formatted(.number.precision(.fractionLength(2)))) 秒"))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
            }
            .frame(width: settingsControlWidth)
        }
    }
}
