import DockitCore
import SwiftUI

/// Which version this is and who makes it, new versions, and where to find out more.
struct AboutSettings: View {
    @Bindable var updater: Updater
    private static let website = URL(string: "https://chenghsj.github.io/Dockit/")!
    private static let source = URL(string: "https://github.com/chenghsj/Dockit")!
    private static let issues = URL(string: "https://github.com/chenghsj/Dockit/issues")!
    private static let version = info("CFBundleShortVersionString")
    private static let copyright = info("NSHumanReadableCopyright")

    var body: some View {
        Form {
            Section {
                VStack(spacing: 3) {
                    // With the background chosen for it, as in the Dock.
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80).accessibilityHidden(true)
                    Text(verbatim: AppIdentity.name).font(.title2.weight(.semibold))
                    // Selectable, to be copied into a report.
                    Text("版本 \(Self.version)").foregroundStyle(.secondary).textSelection(.enabled)
                    Text(verbatim: Self.copyright).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                Toggle("自動檢查更新", isOn: $updater.checksAutomatically).disabled(!updater.isAvailable)
                LabeledContent {
                    Button("檢查更新…") { updater.check() }.disabled(!updater.canCheck)
                } label: {
                    if let date = updater.lastCheck {
                        Text("上次檢查：\(date.formatted(date: .abbreviated, time: .shortened))")
                    } else {
                        Text("還沒檢查過")
                    }
                }
            }
            Section {
                link("網站", to: Self.website)
                link("原始碼", to: Self.source)
                link("回報問題", to: Self.issues)
            }
        }
        .settingsPage()
    }

    /// A row that can be clicked all along, with the arrow of what opens in the browser.
    private func link(_ name: LocalizedStringKey, to page: URL) -> some View {
        Link(destination: page) {
            HStack {
                Text(name)
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
    }

    private static func info(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}
