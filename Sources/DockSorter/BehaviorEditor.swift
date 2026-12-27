import DockSorterCore
import ServiceManagement
import SwiftUI

/// How the Dock comes and goes, and how groups open.
struct BehaviorEditor: View {
    let model: DockModel
    let hover: DockHover
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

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
            Text("子群組").font(.headline)
            Toggle("滑鼠移上去就彈出", isOn: Binding { hover.isEnabled } set: { hover.isEnabled = $0 })
            if hover.isEnabled {
                Grid(alignment: .leading, horizontalSpacing: 12) {
                    GridRow {
                        Text("彈出前等待")
                        Slider(value: Binding { hover.delay } set: { hover.delay = ($0 / 0.05).rounded() * 0.05 }, in: 0...1)
                            .accessibilityLabel("彈出前等待")
                        amount(hover.delay, zero: localized("立即"))
                    }
                }
                Toggle("清單開著時 Dock 不收起", isOn: Binding { hover.keepsDock } set: { hover.keepsDock = $0 })
                if hover.keepsDock, !hover.mayKeepDock {
                    HStack(alignment: .firstTextBaseline) {
                        caption(localized("需要系統允許。按「允許…」會打開系統設定的「覆蓋系統與 App 防護」，在那裡按「加入」並選這個 app，再重新打開它。"))
                        Button("允許…") { hover.askToKeepDock() }.controlSize(.small)
                    }
                    Text(Bundle.main.bundlePath).font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
                        .lineLimit(2).truncationMode(.middle)
                }
                caption(localized("這個 app 要開著，滑過彈出和分隔細線才有效果。關掉視窗沒關係。"))
            }
            Toggle("登入時自動開啟這個 app", isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) })
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
        }
        .padding(16)
        .onAppear { hover.checkPermission() }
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
            amount(model.timing[keyPath: path] ?? standard, zero: zero)
        }
    }

    private func amount(_ seconds: Double, zero: String) -> some View {
        Text(seconds == 0 ? zero : String(localized: "\(seconds.formatted(.number.precision(.fractionLength(2)))) 秒"))
            .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = String(localized: "無法變更：\(error.localizedDescription)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
