import DockitCore
import SwiftUI

/// Sorts at one click, with what is chosen in the settings.
struct SortingButton: View {
    let model: DockModel
    @AppStorage(SortingSettings.key) private var agent: SortingAgent?

    var body: some View {
        Button("自動分類", systemImage: "wand.and.stars") { model.sort(with: agent) }
            .help(agent.map { String(localized: "用 \($0.name) 分類，可以在「設定 › 一般」更換") }
                ?? localized("用內建的規則分類，可以在「設定 › 一般」改用 AI"))
            .disabled(!model.canSort)
    }
}

/// The same in the menu bar, while an AI tool is chosen. Sorting by the rules has a command of its own.
struct SortingCommand: View {
    let model: DockModel
    @AppStorage(SortingSettings.key) private var agent: SortingAgent?

    var body: some View {
        if let agent { Button("用 \(agent.name) 分類") { model.sort(with: agent) }.disabled(!model.canSort) }
    }
}

/// Shows at the bottom of the window while a tool is at work.
struct SortingBar: View {
    let agent: SortingAgent
    let cancel: () -> Void

    var body: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text("\(agent.name) 正在分類…").foregroundStyle(.secondary)
            Spacer()
            Button("取消", action: cancel).controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}
