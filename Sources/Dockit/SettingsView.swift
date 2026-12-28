import DockitCore
import ServiceManagement
import SwiftUI

/// The panes of the Settings window. Every setting is in one of them, by what it is about.
enum SettingsPane: String {
    case general, separators, dock, groups

    /// Where the pane to show is kept, so that the main window can open a certain one.
    static let key = "settingsPane"
}

/// Everything that can be set: the app itself, what is between the categories, the Dock, and the groups.
/// Some of it is written to the Dock, which waits for "apply". The bar at the bottom of a pane says when
/// something does, so that nobody has to know which settings those are.
struct SettingsView: View {
    let model: DockModel
    let hover: DockHover
    let updater: Updater
    @AppStorage(SettingsPane.key) private var pane = SettingsPane.general

    var body: some View {
        TabView(selection: $pane) {
            GeneralSettings(model: model, updater: updater)
                .tabItem { Label("一般", systemImage: "gearshape") }
                .tag(SettingsPane.general)
            SeparatorSettings(model: model)
                .tabItem { Label("分隔", systemImage: "arrow.left.and.right") }
                .tag(SettingsPane.separators)
            DockSettings(model: model)
                .tabItem { Label("Dock", systemImage: "dock.rectangle") }
                .tag(SettingsPane.dock)
            GroupSettings(model: model, hover: hover)
                .tabItem { Label("子群組", systemImage: "square.grid.2x2") }
                .tag(SettingsPane.groups)
        }
        .frame(width: 520)
    }
}

private struct GeneralSettings: View {
    let model: DockModel
    @Bindable var updater: Updater
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage(DockitApp.showsMenuBarIcon) private var showsMenuBarIcon = true
    @AppStorage(DockitApp.hidesDockIcon) private var hidesDockIcon = false
    @AppStorage(AppIcon.backgroundKey) private var iconBackground: String?

    var body: some View {
        Form {
            Section {
                Toggle("登入時自動開啟", isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) })
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            } footer: {
                note(localized("要開著，子群組和分隔細線才有效果。關掉視窗沒關係。"))
            }
            Section {
                Toggle("顯示選單列圖示", isOn: $showsMenuBarIcon)
                Toggle(isOn: $hidesDockIcon) {
                    Text("不在 Dock 顯示圖示")
                    Text("視窗開著時也不出現在 Dock 和 app 切換器。")
                }
                .onChange(of: hidesDockIcon) { AppDelegate.showWindowed() }
                if !hidesDockIcon {
                    LabeledContent("圖示底色") {
                        HStack {
                            ColorPicker("圖示底色", selection: Binding {
                                Color(nsColor: iconBackground.flatMap { NSColor(hex: $0) } ?? AppIcon.standardBackground)
                            } set: { color in
                                if let hex = NSColor(color).hex { AppIcon.background = hex }
                            }, supportsOpacity: false)
                            .labelsHidden()
                            Button("預設") { AppIcon.background = nil }.disabled(iconBackground == nil)
                        }
                    }
                }
            }
            Section {
                Toggle(isOn: Binding { model.settings.leavesDockPlain } set: { model.setLeavesDockPlain($0) }) {
                    Text("結束時還原 Dock")
                    Text("拿掉分隔線、子群組和資料夾，app 的順序不變。下次打開會自動套用回來。")
                }
            }
            Section {
                Toggle("自動檢查更新", isOn: $updater.checksAutomatically).disabled(!updater.isAvailable)
                Button("檢查更新…") { updater.check() }.disabled(!updater.canCheck)
            }
        }
        .pane(model)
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

/// How the groups in the Dock open.
private struct GroupSettings: View {
    let model: DockModel
    let hover: DockHover

    var body: some View {
        Form {
            Section {
                Toggle("滑鼠移上去就彈出", isOn: Binding { hover.isEnabled } set: { hover.isEnabled = $0 })
                if hover.isEnabled {
                    LabeledContent("彈出前等待") {
                        HStack {
                            Slider(value: Binding { hover.delay } set: { hover.delay = ($0 / 0.05).rounded() * 0.05 }, in: 0...1)
                                .accessibilityLabel("彈出前等待")
                            Text(hover.delay == 0 ? localized("立即")
                                : String(localized: "\(hover.delay.formatted(.number.precision(.fractionLength(2)))) 秒"))
                                .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
                        }
                        .frame(width: settingsControlWidth)
                    }
                    Toggle("清單開著時 Dock 不收起", isOn: Binding { hover.keepsDock } set: { hover.keepsDock = $0 })
                    if hover.keepsDock, !hover.mayKeepDock {
                        HStack(alignment: .firstTextBaseline) {
                            note(localized("需要系統允許。按「允許…」會打開系統設定的「覆蓋系統與 App 防護」，在那裡按「加入」並選這個 app，再重新打開它。"))
                            Spacer()
                            Button("允許…") { hover.askToKeepDock() }.controlSize(.small)
                        }
                        Text(Bundle.main.bundlePath).font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
                            .lineLimit(2).truncationMode(.middle)
                    }
                }
            } footer: {
                HStack {
                    Spacer()
                    Button("恢復預設") { hover.reset() }
                        .controlSize(.small)
                        .disabled(hover.isStandard)
                }
            }
        }
        .pane(model)
        .onAppear { hover.checkPermission() }
    }
}

/// Sliders and what is as wide as one are all this wide, so that they line up down a pane.
let settingsControlWidth: CGFloat = 220

extension View {
    /// A pane of the Settings window: as high as what is in it, with what waits for "apply" below.
    func pane(_ model: DockModel) -> some View {
        VStack(spacing: 0) {
            formStyle(.grouped).fixedSize(horizontal: false, vertical: true)
            PendingBar(model: model)
        }
    }
}

/// Says that something waits to be written to the Dock, and writes it. The main window does the same,
/// but a setting is changed here.
private struct PendingBar: View {
    let model: DockModel

    var body: some View {
        if model.hasChanges || model.isApplying {
            Divider()
            HStack(spacing: 10) {
                if case .failure(let text) = model.status {
                    Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                } else {
                    let count = model.changeCount
                    Text("有 \(count) 處尚未套用").foregroundStyle(.secondary).contentTransition(.numericText())
                }
                Spacer()
                Button("放棄變更") { model.discardChanges() }.disabled(!model.canDiscard)
                Button("套用到 Dock") { Task { await model.apply() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canApply)
            }
            .font(.callout)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }
}

func note(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}
