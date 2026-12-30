import Foundation
import Testing
@testable import DockitCore

private let categories = [
    DockCategory(id: "web", name: "瀏覽器", symbol: "globe", color: .blue),
    DockCategory(id: "a", name: "Play", symbol: "star", color: .red),
    DockCategory(id: "b", name: "Play", symbol: "star", color: .red),
    DockCategory.other,
]

private let request = SortingRequest(items: [
    .init(id: "safari", name: "Safari", bundleIdentifier: "com.apple.Safari"),
    .init(id: "music", name: "Mu\nsic", bundleIdentifier: "com.apple.Music", declaredCategory: "public.app-category.music"),
    .init(id: "group", name: "Games", members: ["Chess", "Go"]),
], categories: categories)

private let answer = #"{"apps":[{"app":1,"category":"瀏覽器"},{"app":2,"category":"Play"},{"app":3,"category":"Play (2)"}]}"#

@Suite struct SortingRequestTests {
    @Test func asksForEachItemInALineOfItsOwn() {
        let lines = request.prompt.split(separator: "\n").map(String.init)
        #expect(lines.contains("1. Safari (com.apple.Safari)"))
        #expect(lines.contains("2. Mu sic (com.apple.Music; music)"))
        #expect(lines.contains("3. Games (a group that stays together: Chess, Go)"))
        #expect(lines.contains("- Play") && lines.contains("- Play (2)"), "Two categories of one name are told apart")
        #expect(request.prompt.contains("Use \"\(DockCategory.other.name)\" only"))
    }

    @Test func readsTheAnswerAsEachToolWrapsIt() throws {
        let text = String(decoding: try JSONEncoder().encode(answer), as: UTF8.self)
        let replies = [
            answer,
            #"{"is_error":false,"result":\#(text),"structured_output":\#(answer)}"#,
            #"{"status":"SUCCESS","response":\#(text),"structured_output":\#(answer)}"#,
            #"{"model":"m","message":{"role":"assistant","content":\#(text)},"done":true}"#,
        ]
        for reply in replies {
            #expect(try request.places(in: Data(reply.utf8)) == ["safari": "web", "music": "a", "group": "b"])
        }
    }

    @Test func leavesOutWhatWasNotAskedFor() throws {
        let reply = #"{"apps":[{"app":0,"category":"Play"},{"app":4,"category":"Play"},{"app":2,"category":"Nope"},"#
            + #"{"app":1,"category":"Play"},{"app":1,"category":"瀏覽器"}]}"#
        #expect(try request.places(in: Data(reply.utf8)) == ["safari": "a"], "The first answer for an app counts")
    }

    @Test(arguments: [
        (#"{"is_error":true,"result":"Not logged in"}"#, SortingError.failed("Not logged in")),
        (#"{"status":"ERROR","response":"","error":"authentication failed"}"#, .failed("authentication failed")),
        (#"{"error":"model 'x' not found"}"#, .failed("model 'x' not found")),
        (#"{"apps":[]}"#, .unreadable), ("Sure! Here you go", .unreadable), ("", .unreadable),
    ])
    func saysWhatWentWrong(reply: String, expected: SortingError) {
        #expect(throws: expected) { try request.places(in: Data(reply.utf8)) }
    }
}

@Suite struct SortingAgentTests {
    /// A folder with a command in it that is a shell script.
    private func command(_ script: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "tool")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    @Test func isKeptByName() {
        for agent in [SortingAgent(.claude), .init(.codex, model: "gpt-6", effort: .high), .init(.antigravity, effort: .max), .init(.ollama, model: "qwen2.5:7b")] {
            #expect(SortingAgent(rawValue: agent.rawValue) == agent)
        }
        #expect(SortingAgent(rawValue: "") == nil && SortingAgent(rawValue: "gpt") == nil)
    }

    @Test func findsACommandInTheFirstFolderThatHasIt() throws {
        let tool = try command("true")
        defer { try? FileManager.default.removeItem(at: tool.deletingLastPathComponent()) }
        let folders = [URL(filePath: "/nowhere"), tool.deletingLastPathComponent()]
        #expect(SortingAgent.find("tool", in: folders)?.path == tool.path)
        #expect(SortingAgent.find("other", in: folders) == nil)
    }

    @Test func runsACommandAndReadsWhatItSays() async throws {
        let good = try command("cat > /dev/null; echo '\(answer)'; echo working >&2")
        let bad = try command("echo first >&2; echo 'Error: Not logged in.' >&2; exit 1")
        defer { for tool in [good, bad] { try? FileManager.default.removeItem(at: tool.deletingLastPathComponent()) } }
        // Several at once do not get in each other's way.
        try await withThrowingTaskGroup(of: [String: String].self) { group in
            for _ in 0..<8 { group.addTask { try await SortingAgent(.codex).run(good, request) } }
            for try await places in group { #expect(places["music"] == "a") }
        }
        await #expect(throws: SortingError.failed("Error: Not logged in.")) { try await SortingAgent(.codex).run(bad, request) }
    }

    @Test func givesTheQuestionAsInputAndStopsWhenCancelled() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = try await SortingAgent.run(URL(filePath: "/bin/cat"), [], input: "question", in: folder)
        #expect(String(decoding: result.output, as: UTF8.self) == "question" && result.status == 0)

        let start = ContinuousClock.now
        let task = Task { try await SortingAgent.run(URL(filePath: "/bin/sleep"), ["20"], input: "", in: folder) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func asksForTheChosenModel() {
        func value(_ name: String, _ agent: SortingAgent) -> String? {
            let arguments = agent.arguments(prompt: "", schema: "{}", schemaFile: URL(filePath: "/s"))
            return arguments.firstIndex(of: name).map { arguments[$0 + 1] }
        }
        func model(_ agent: SortingAgent) -> String? { value("--model", agent) }
        func effort(_ agent: SortingAgent) -> String? { value("--effort", agent) }
        #expect(model(.init(.claude)) == nil && model(.init(.claude, model: "opus")) == "opus")
        #expect(model(.init(.codex)) == nil && model(.init(.codex, model: "gpt-6")) == "gpt-6")
        #expect(model(.init(.antigravity)) == nil && model(.init(.antigravity, model: "boss")) == "boss")
        for tool in [SortingAgent.Tool.claude, .codex, .antigravity] {
            #expect(effort(.init(tool)) == "low" && effort(.init(tool, effort: .high)) == "high")
        }
        #expect(effort(.init(.codex, model: "gpt-6", effort: .max)) == "max")
        // Here it is part of the name of the model.
        let neon = SortingAgent(.antigravity, model: "neon", effort: .xhigh)
        #expect(model(neon) == "neon-xhigh" && effort(neon) == nil)
    }

    @Test func keepsTheEffortAsFarAsAModelCanMakeIt() {
        let agent = SortingAgent(.codex, effort: .xhigh)
        #expect(agent.effort(outOf: [.low, .xhigh, .max]) == .xhigh)
        #expect(agent.effort(outOf: [.low, .medium, .high]) == .high)
        #expect(SortingAgent(.codex).effort(outOf: [.medium, .high]) == .medium, "The least, when all are more")
        #expect(agent.effort(outOf: []) == nil)
    }

    @Test func listsTheModelsOfEachTool() {
        let codex = #"{"models":[{"slug":"a","display_name":"A","visibility":"list","supported_reasoning_levels":[{"effort":"high"},{"effort":"low"},{"effort":"ultra"}]},{"slug":"b","visibility":"hide"},{"slug":"c"}]}"#
        #expect(SortingAgent.codexModels(in: Data(codex.utf8))?.map(\.name) == ["A", "c"])
        #expect(SortingAgent.codexModels(in: Data(codex.utf8))?.map(\.efforts) == [[.low, .high], []])
        #expect(SortingAgent.codexModels(in: Data()) == nil)

        let antigravity = "neon-high\tNeon (High)\nneon-xhigh\tNeon (XHigh)\nneon-low\tNeon (Low)\nboss-neon\tBoss (Neon)\n"
            + "opus-5-medium\tOpus 5 (Medium)\nopus-5-high\tOpus 5 (High)\n"
        let models = SortingAgent.antigravityModels(in: Data(antigravity.utf8))
        #expect(models?.map(\.id) == ["neon", "boss-neon", "opus-5"])
        #expect(models?.map(\.efforts) == [[.low, .high, .xhigh], [], [.medium, .high]])
        #expect(models?.map(\.name) == ["Neon", "Boss (Neon)", "Opus 5"])
        #expect(SortingAgent.antigravityModels(in: Data("Please sign in\n".utf8)) == nil)
    }

    @Test func listsTheModelsThatAnswerQuestions() {
        let list = #"{"models":[{"name":"a","capabilities":["completion"]},{"name":"b","capabilities":["embedding"]},{"name":"c"}]}"#
        #expect(Ollama.models(in: Data(list.utf8)) == ["a", "c"])
        #expect(Ollama.models(in: Data("no".utf8)) == nil)
    }
}
