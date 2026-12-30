import DockitCore
import ServiceManagement
import SwiftUI

/// The app itself: when it opens, where it shows, and new versions.
struct GeneralSettings: View {
    let model: DockModel
    @Bindable var updater: Updater
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage(DockitApp.showsMenuBarIcon) private var showsMenuBarIcon = true
    @AppStorage(DockitApp.hidesDockIcon) private var hidesDockIcon = false
    @AppStorage(AppIcon.backgroundKey) private var iconBackground: String?

    var body: some View {
        Form {
            SortingSettings()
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
        .settingsPage()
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
struct GroupSettings: View {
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
        .settingsPage()
        .onAppear { hover.checkPermission() }
    }
}

/// Sliders and what is as wide as one are all this wide, so that they line up down a pane.
let settingsControlWidth: CGFloat = 220

extension View {
    /// A page of settings under the preview of the Dock. Some of them are written to the Dock, which waits
    /// for "apply": the preview shows those at once, and says how many there are.
    func settingsPage() -> some View { modifier(SettingsPage()) }
}

/// The form is as wide as the window, so that it scrolls at the window's edge, but what is in it stays
/// narrow enough to read.
private struct SettingsPage: ViewModifier {
    private static let contentWidth: CGFloat = 660
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, max((width - Self.contentWidth) / 2, 0), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

func note(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}
