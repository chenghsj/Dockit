import DockitCore
import SwiftUI

extension Permissions {
    /// What the system calls the list that `readingDock` and `tellingDock` are given in.
    static var accessibilityName: String {
        if #available(macOS 27.3, *) { localized("覆蓋系統與 App 防護") } else { localized("輔助使用") }
    }
}

extension Permissions.Use: Identifiable {
    var id: Self { self }
}

/// Says what Accessibility is for before the system's settings open. Shown once by itself, the first time the app
/// is opened, and by every button that asks for it. Nothing else in the app waits for it. How it is given is said
/// beside the system's settings, see `PermissionGuide`.
struct AccessibilitySheet: View {
    private static let wasShown = "explainedAccessibility"

    let use: Permissions.Use
    @Environment(\.dismiss) private var dismiss

    /// Goes by the permission alone. What was arranged before says nothing about it: that may come from another copy
    /// of the app, or from before this one was removed.
    static func showAtFirst(_ state: WindowState, permissions: Permissions = .shared, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: wasShown) else { return }
        defaults.set(true, forKey: wasShown)
        if !permissions.mayReadDock { state.asking = .readingDock }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("讓 \(AppIdentity.name) 知道 Dock 在哪裡").font(.title3.bold())
                    // Groups are only spoken of where they are what it is asked for.
                    Text(use == .tellingDock
                        ? "分隔細線、區塊、底色和指示燈要跟著 Dock 走，子群組開著時也要讓 Dock 留著，這些需要系統允許。排列 app 不需要。"
                        : "細線、區塊、底色和指示燈要跟著 Dock 走，需要系統允許。排列 app 不需要。")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button("先不要", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("打開系統設定…") {
                    dismiss()
                    Permissions.shared.ask(for: use)
                    PermissionGuide.shared.show(for: use)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        // It may be given without the button, too.
        .task { await Permissions.shared.watch(use) }
        .onChange(of: PermissionGuide.Stage.now(for: use).isGiven) { _, isGiven in
            if isGiven { dismiss() }
        }
    }
}

/// Under the setting that keeps the Dock on the screen while a group is open, which does nothing without
/// Accessibility. Nothing else says so: what cannot be drawn is told of under the preview, see `ShortfallStrip`.
struct KeepingDockLine: View {
    let state: WindowState

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            let waits = Permissions.shared.accessibility == .needsReopening
            note(waits ? localized("已允許，重新開啟這個 app 後才有作用。")
                : String(localized: "要允許「\(Permissions.accessibilityName)」才有作用。", bundle: .shown))
            Spacer()
            if waits {
                Button("重新開啟") { AppLanguage.reopen() }.controlSize(.small)
            } else {
                Button("允許…") { state.asking = .tellingDock }.controlSize(.small)
            }
        }
    }
}

/// Asks for Screen Recording, or opens the app again once it is given and does not count yet.
struct RecordingButtons: View {
    /// Not where the text beside it says so already.
    var saysWhy = true

    var body: some View {
        HStack {
            if Permissions.shared.recording == .needsReopening {
                if saysWhy { Text("重新開啟後生效") }
                Button("重新開啟") { AppLanguage.reopen() }.controlSize(.small)
            } else {
                Button("允許…") { Permissions.shared.ask(for: .recordingScreen) }.controlSize(.small)
            }
        }
    }
}

/// Both permissions in one place, whether they are given or not: what each is for and how it stands. Where one is
/// missing its button says so, and nothing else does.
struct PermissionSection: View {
    let model: DockModel
    let state: WindowState

    private var permissions: Permissions { .shared }

    var body: some View {
        Section("權限") {
            LabeledContent {
                HStack {
                    switch permissions.accessibility {
                    case .given: given
                    case .needsReopening:
                        Text("重新開啟後生效")
                        Button("重新開啟") { AppLanguage.reopen() }.controlSize(.small)
                    case .partly:
                        Text("只允許部分 app")
                        accessibilityButton
                    case .missing: accessibilityButton
                    }
                }
            } label: {
                Text(Permissions.accessibilityName)
                Text("讓細線、區塊、底色和指示燈跟著 Dock，子群組開著時讓 Dock 留著。")
            }
            LabeledContent {
                if permissions.mayRecordScreen { given } else { RecordingButtons() }
            } label: {
                Text("螢幕與系統錄音")
                Text("只有把 Dock 分成區塊時需要。畫面只用來顯示，不會存下來。")
            }
        }
        // The pages that need the one for groups look at it, and nothing else does for as long as no group opens.
        .task { await permissions.watch(.tellingDock) }
        .task { await permissions.watch(.readingDock) }
    }

    private var given: some View {
        Label("已允許", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
    }

    private var accessibilityButton: some View {
        Button("允許…") { state.asking = permissions.readsDock ? .tellingDock : .readingDock }.controlSize(.small)
            .accessibilityLabel(Text("允許…") + Text(verbatim: " ") + Text(Permissions.accessibilityName))
    }
}

/// Under the preview on every page: what it shows and the Dock does not have.
struct ShortfallStrip: View {
    let model: DockModel
    let state: WindowState
    @State private var lack = DockWatcher.lack
    /// The one that was closed. It counts until something else is missing.
    @AppStorage("closedShortfall") private var closed: String?

    private var shortfall: Shortfall? {
        Shortfall(
            of: model.applied.drawnThings, lack: lack, mayRecord: Permissions.shared.mayRecordScreen,
            showsBlocks: BlockSwitch.shared.isOn
        )
    }

    var body: some View {
        let shortfall = shortfall
        VStack(spacing: 0) {
            if let shortfall, shortfall.id != closed {
                HStack(spacing: 10) {
                    Label { Text(shortfall.text) } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    switch shortfall.reason {
                    case .recording: RecordingButtons()
                    case .hidden: Button("顯示區塊") { BlockSwitch.shared.isOn = true }.controlSize(.small)
                    case .places, .alone: Button("允許…") { state.asking = .readingDock }.controlSize(.small)
                    }
                    Spacer(minLength: 0)
                    Button("關閉訊息", systemImage: "xmark") { closed = shortfall.id }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("關閉訊息")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                Divider()
            }
        }
        // The permission counts as soon as it is given, in the system's settings, and what is missing without it
        // depends on the Dock's own. Again when it is given or taken back.
        .task(id: Permissions.shared.readsDock) {
            repeat {
                let now = DockWatcher.lack
                if now != lack { lack = now }
                try? await Task.sleep(for: .seconds(1))
            } while !Permissions.shared.readsDock && !Task.isCancelled
        }
        // For every button that asks for it: this is on every page.
        .task { await Permissions.shared.watchRecording() }
        // Once it is there again, losing it is news.
        .onChange(of: shortfall) { _, shortfall in
            if shortfall == nil { closed = nil }
        }
    }
}
