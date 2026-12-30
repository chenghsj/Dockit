import AppKit
import DockitCore
import SwiftUI

/// Which of the AI tools are on this Mac, and the models they have.
@MainActor @Observable
final class SortingTools {
    private(set) var installed: Set<SortingAgent.Tool> = []
    /// Nothing for a tool that was not asked yet, or did not say, as Ollama while it is not running.
    private(set) var models: [SortingAgent.Tool: [SortingAgent.Model]] = [:]
    private(set) var loading: Set<SortingAgent.Tool> = []

    func refresh() {
        installed = Set(SortingAgent.Tool.allCases.filter { $0.command != nil })
        if ollamaApp != nil { installed.insert(.ollama) }
    }

    /// Only for the tool that is chosen, as it means running it.
    func loadModels(of tool: SortingAgent.Tool) async {
        guard loading.insert(tool).inserted else { return }
        if let found = await tool.models() { models[tool] = found } else if tool == .ollama { models[tool] = nil }
        loading.remove(tool)
    }

    var ollamaApp: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Ollama.appIdentifier) }

    /// Its server answers a few seconds after the app is opened.
    func openOllama() async {
        guard let ollamaApp else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: ollamaApp, configuration: configuration)
        for _ in 0..<15 where models[.ollama] == nil {
            try? await Task.sleep(for: .seconds(1))
            await loadModels(of: .ollama)
        }
    }
}

/// What the button in the toolbar sorts with: an AI tool and its model, or the rules of this app.
struct SortingSettings: View {
    /// Where the choice is kept. Without one, the rules are used.
    static let key = "sortingAgent"
    @AppStorage(key) private var agent: SortingAgent?
    @State private var tools = SortingTools()

    var body: some View {
        Section {
            Picker("自動分類", selection: Binding { agent?.tool } set: { choose($0) }) {
                Text("不用 AI").tag(SortingAgent.Tool?.none)
                Divider()
                ForEach(SortingAgent.Tool.allCases, id: \.self) { tool in
                    Text(tools.installed.contains(tool) ? tool.name : String(localized: "\(tool.name)（沒有安裝）"))
                        .tag(SortingAgent.Tool?.some(tool))
                }
            }
            if let agent {
                model(of: agent)
                effort(of: agent)
            }
        } footer: {
            note(agent.map {
                String(localized: "按工具列的魔術棒時，會把 Dock 上 app 的名稱和識別碼，以及類別和子群組的名稱傳給 \($0.tool.name)。")
            } ?? localized("按工具列的魔術棒時，用內建的規則分類，不會傳出任何資料。"))
        }
        .task(id: agent?.tool) { await load() }
        // Something may have been installed or opened in the meantime.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await load() }
        }
    }

    @ViewBuilder
    private func model(of agent: SortingAgent) -> some View {
        let models = tools.models[agent.tool]
        if agent.tool == .ollama, models == nil, !tools.loading.contains(.ollama) {
            LabeledContent("Ollama 沒有開著。") {
                if tools.ollamaApp != nil { Button("打開 Ollama") { Task { await tools.openOllama() } } }
            }
        } else {
            Picker(selection: Binding { agent.model } set: { choose(agent.tool, model: $0) }) {
                if agent.tool != .ollama {
                    Text("預設").tag(String?.none)
                    Divider()
                } else if agent.model == nil {
                    Text(models?.isEmpty == true ? "還沒有下載模型" : "還沒有選").tag(String?.none)
                }
                ForEach(models ?? [], id: \.id) { Text($0.name).tag(String?.some($0.id)) }
                // The one chosen earlier, until the list is there, or when it is not in it any more.
                if let chosen = agent.model, models?.contains(where: { $0.id == chosen }) != true {
                    Text(chosen).tag(String?.some(chosen))
                }
            } label: {
                HStack(spacing: 6) {
                    Text("模型")
                    if tools.loading.contains(agent.tool), models == nil { ProgressView().controlSize(.mini) }
                }
            }
        }
    }

    @ViewBuilder
    private func effort(of agent: SortingAgent) -> some View {
        // Until the list of models is there, the one chosen earlier is all there is to show.
        let efforts = efforts(of: agent.tool, model: agent.model) ?? [agent.effort].compactMap { $0 }
        if !efforts.isEmpty {
            Picker(selection: Binding { agent.effort(outOf: efforts) } set: {
                self.agent = SortingAgent(agent.tool, model: agent.model, effort: $0)
            }) {
                ForEach(efforts, id: \.self) { Text($0.name).tag(SortingAgent.Effort?.some($0)) }
            } label: {
                Text("思考強度")
                Text("分類用「低」通常就夠了，越高越慢。")
            }
        }
    }

    private func efforts(of tool: SortingAgent.Tool, model: String?) -> [SortingAgent.Effort]? {
        guard let model else { return tool.efforts }
        return tools.models[tool]?.first { $0.id == model }?.efforts
    }

    private func choose(_ tool: SortingAgent.Tool?, model: String? = nil) {
        guard let tool else { return agent = nil }
        // Ollama has no model of its own to fall back on.
        let model = model ?? (tool == .ollama ? tools.models[.ollama]?.first?.id : nil)
        // The effort stays, as far as the model can make it.
        let effort = (agent ?? SortingAgent(tool)).effort(outOf: efforts(of: tool, model: model) ?? [])
        agent = SortingAgent(tool, model: model, effort: effort)
    }

    private func load() async {
        tools.refresh()
        guard let tool = agent?.tool else { return }
        await tools.loadModels(of: tool)
        if agent == SortingAgent(.ollama) { choose(.ollama) }
    }
}
