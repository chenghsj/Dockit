import DockitCore
import SwiftUI

/// How the Dock comes and goes. These are the Dock's own settings, so they wait for "apply" like the arrangement.
/// What the app does by itself is in its settings window.
struct BehaviorEditor: View {
    let model: DockModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Dock 出現方式").font(.headline)
            Toggle("自動隱藏 Dock", isOn: Binding { model.timing.hides } set: { set(\.hides, $0) })
            Toggle("在開啟的 app 下方顯示圓點", isOn: Binding { model.timing.showsIndicators ?? true } set: {
                set(\.showsIndicators, $0)
            })
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                slider(localized("出現前等待"), \.delay, standard: DockTiming.systemDelay, zero: localized("立即"))
                slider(localized("動畫長度"), \.duration, standard: DockTiming.systemDuration, zero: localized("無動畫"))
            }
            .disabled(!model.timing.hides)
            HStack(alignment: .top) {
                caption(localized("按「套用到 Dock」後生效。圓點的設定和系統設定是同一個，子群組的彈出視窗也會跟著。"))
                Spacer()
                Button("系統預設") {
                    model.setTiming(DockTiming(hides: model.timing.hides, showsIndicators: model.timing.showsIndicators))
                }
                .disabled(model.timing.delay == nil && model.timing.duration == nil)
            }
            Divider()
            HStack {
                caption(localized("Dock 底色、子群組的彈出方式和這個 app 自己的選項，都在設定裡，改了立刻生效。"))
                Spacer()
                SettingsLink { Text("設定…") }
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private func set<Value>(_ path: WritableKeyPath<DockTiming, Value>, _ value: Value, recordsUndo: Bool = true) {
        var changed = model.timing
        changed[keyPath: path] = value
        model.setTiming(changed, recordsUndo: recordsUndo)
    }

    private func slider(
        _ name: String, _ path: WritableKeyPath<DockTiming, Double?>, standard: Double, zero: String
    ) -> some View {
        GridRow {
            Text(name)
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
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
