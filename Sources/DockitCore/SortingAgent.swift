import Foundation

/// An AI tool on this Mac that can sort the apps, the model it is to use, and how hard that is to think.
public struct SortingAgent: Hashable, Sendable {
    /// Commands that their user has signed in to, and Ollama, which has models on this Mac.
    public enum Tool: String, CaseIterable, Sendable {
        case claude, codex, antigravity = "agy", ollama

        public var name: String {
            switch self {
            case .claude: "Claude"
            case .codex: "Codex"
            case .antigravity: "Antigravity"
            case .ollama: "Ollama"
            }
        }

        /// Where its command is, if it is installed.
        public var command: URL? { SortingAgent.find(rawValue) }

        /// The efforts to choose from while the model is left to the tool. Whichever it is can make these.
        public var efforts: [Effort] {
            switch self {
            case .claude: Effort.claude
            case .codex, .antigravity: [.low, .medium, .high]
            case .ollama: []
            }
        }
    }

    /// From the least to the most. What else a tool has goes beyond thinking, such as handing work on to others.
    public enum Effort: String, CaseIterable, Sendable {
        case none, minimal, low, medium, high, xhigh, max

        static let claude: [Effort] = [.low, .medium, .high, .xhigh, .max]

        public var name: String {
            switch self {
            case .none: localized("無")
            case .minimal: localized("極低")
            case .low: localized("低")
            case .medium: localized("中")
            case .high: localized("高")
            case .xhigh: localized("極高")
            case .max: localized("最高")
            }
        }
    }

    public struct Model: Hashable, Sendable {
        /// What the tool calls it.
        public let id: String
        public let name: String
        /// Those it can make, from the least. None if there is nothing to choose.
        public var efforts: [Effort] = []
    }

    public var tool: Tool
    /// Nothing leaves it to the tool, which Ollama does not do.
    public var model: String?
    /// Nothing is low where the tool can be told, which is enough for this.
    public var effort: Effort?

    public init(_ tool: Tool, model: String? = nil, effort: Effort? = nil) {
        self.tool = tool
        self.model = model
        self.effort = effort
    }

    /// The effort out of these that is closest to the chosen one without being more, or else the least.
    public func effort(outOf efforts: [Effort]) -> Effort? {
        let order = Effort.allCases
        let wanted = order.firstIndex(of: effort ?? .low)!
        return efforts.last { order.firstIndex(of: $0)! <= wanted } ?? efforts.first
    }

    public var name: String { model.map { "\(tool.name) (\($0))" } ?? tool.name }

    /// Asks which category each item belongs in: from the ID of an item to the ID of a category.
    public func sort(_ request: SortingRequest) async throws -> [String: String] {
        // Loading a large model takes a while, and so does thinking hard.
        let limit = Duration.seconds(600)
        if tool == .ollama {
            guard let model else { throw SortingError.noModel }
            return try await Self.within(limit) { try await Ollama.sort(request, model: model) }
        }
        guard let command = tool.command else { throw SortingError.notInstalled }
        return try await Self.within(limit) { try await run(command, request) }
    }

    static func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask(operation: work)
            group.addTask {
                try await Task.sleep(for: limit)
                throw SortingError.tooSlow
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}

/// Kept in the preferences, to offer the one used last.
extension SortingAgent: RawRepresentable {
    public init?(rawValue: String) {
        let halves = rawValue.split(separator: "#", maxSplits: 1).map(String.init)
        // The name of a model may have a colon in it as well.
        let parts = (halves.first ?? "").split(separator: ":", maxSplits: 1).map(String.init)
        guard let tool = parts.first.flatMap(Tool.init) else { return nil }
        self.init(tool, model: parts.count > 1 ? parts[1] : nil, effort: halves.count > 1 ? Effort(rawValue: halves[1]) : nil)
    }

    /// Such as "codex:gpt-6#high".
    public var rawValue: String { tool.rawValue + (model.map { ":" + $0 } ?? "") + (effort.map { "#" + $0.rawValue } ?? "") }
}

// MARK: Models

extension SortingAgent.Tool {
    /// The models to choose from, or nothing if the tool does not say.
    public func models() async -> [SortingAgent.Model]? {
        switch self {
        case .claude:
            // It has no list of them, but each of these names stands for the latest of its kind.
            ["haiku", "sonnet", "opus", "fable"].map { .init(id: $0, name: $0.capitalized, efforts: SortingAgent.Effort.claude) }
        case .codex: await output(of: ["debug", "models"]).flatMap(SortingAgent.codexModels)
        case .antigravity: await output(of: ["models"]).flatMap(SortingAgent.antigravityModels)
        case .ollama: await Ollama.models()?.map { .init(id: $0, name: $0) }
        }
    }

    private func output(of arguments: [String]) async -> Data? {
        guard let command else { return nil }
        let result = try? await SortingAgent.within(.seconds(20)) {
            try await SortingAgent.inFolder {
                try await SortingAgent.run(command, arguments, input: "", in: $0)
            }
        }
        return result?.status == 0 ? result?.output : nil
    }
}

extension SortingAgent {
    static func codexModels(in list: Data) -> [Model]? {
        struct List: Decodable {
            struct Model: Decodable {
                struct Level: Decodable { let effort: String }
                let slug: String
                let display_name: String?
                /// Some are for Codex itself.
                let visibility: String?
                let supported_reasoning_levels: [Level]?
            }
            let models: [Model]
        }
        return (try? JSONDecoder().decode(List.self, from: list))?.models
            .filter { $0.visibility ?? "list" == "list" }.map { model in
                let levels = Set((model.supported_reasoning_levels ?? []).map(\.effort))
                return Model(id: model.slug, name: model.display_name ?? model.slug,
                             efforts: Effort.allCases.filter { levels.contains($0.rawValue) })
            }
    }

    /// A line for each: what it is called, a tab, and its name. A model is in the list once for each effort it can
    /// make, as "neon-low" and "Neon (Low)", which makes one model here.
    static func antigravityModels(in list: Data) -> [Model]? {
        var models: [Model] = []
        for line in String(decoding: list, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t").map(String.init)
            guard parts.count == 2 else { continue }
            guard let effort = Effort.allCases.first(where: { parts[0].hasSuffix("-" + $0.rawValue) }) else {
                models.append(Model(id: parts[0], name: parts[1]))
                continue
            }
            let id = String(parts[0].dropLast(effort.rawValue.count + 1))
            if let index = models.firstIndex(where: { $0.id == id }) {
                let efforts = models[index].efforts + [effort]
                models[index].efforts = Effort.allCases.filter(efforts.contains)
            } else {
                models.append(Model(id: id, name: parts[1].replacing(/\ \([^()]*\)$/, with: ""), efforts: [effort]))
            }
        }
        return models.isEmpty ? nil : models
    }
}

// MARK: Commands

extension SortingAgent {
    /// Where commands are usually installed. An app opened from the Finder is not given the PATH that its
    /// user's shell has.
    static let folders: [URL] = {
        let home = URL.homeDirectory
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { URL(filePath: String($0)) }
        let own = [".local/bin", ".claude/local", ".bun/bin", ".volta/bin", ".npm-global/bin", "Library/pnpm",
                   ".local/share/mise/shims", ".asdf/shims"].map { home.appending(path: $0) }
        let shared = ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(filePath: $0) }
        // Each version of Node installed with nvm has commands of its own. The newest first.
        let node = home.appending(path: ".nvm/versions/node")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: node.path)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { node.appending(path: "\($0)/bin") }
        return path + own + shared + versions
    }()

    static func find(_ command: String, in folders: [URL] = folders) -> URL? {
        folders.lazy.map { $0.appending(path: command) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// None of them may use tools, read the settings made for other work, or keep the conversation, as far as
    /// each of them has a way to say so.
    func arguments(prompt: String, schema: String, schemaFile: URL) -> [String] {
        let chosen = model.map { ["--model", $0] } ?? []
        let effort = (self.effort ?? .low).rawValue
        return switch tool {
        case .claude:
            ["-p"] + chosen + ["--effort", effort, "--output-format", "json", "--json-schema", schema,
             "--system-prompt", "You sort apps into categories.", "--tools", "", "--strict-mcp-config", "--safe-mode",
             "--disable-slash-commands", "--no-session-persistence"]
        case .codex:
            ["exec"] + chosen + ["--effort", effort, "--output-schema", schemaFile.path, "--sandbox", "read-only",
             "--web-search", "disabled", "--no-subagents", "--ignore-user-config", "--ignore-rules",
             "--skip-git-repo-check", "--ephemeral", "--color", "never", "-"]
        case .antigravity:
            // The name of a model ends with how much effort it is to make.
            (model.map { ["--model", $0 + (self.effort.map { "-" + $0.rawValue } ?? "")] } ?? ["--effort", effort])
                + ["--output-format", "json", "--json-schema", schema, "--sandbox", "--disable-slash-commands", "-p", prompt]
        case .ollama: []
        }
    }

    /// Where they are run. Always the same empty folder, as some of them remember each one they were run in.
    private static let workplace = FileManager.default.temporaryDirectory.appending(path: "Dockit-sorting", directoryHint: .isDirectory)

    /// Gives the work a folder of its own for its files, and takes it away afterwards.
    static func inFolder<T>(_ work: (URL) async throws -> T) async throws -> T {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "Dockit-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await work(folder)
    }

    func run(_ command: URL, _ request: SortingRequest) async throws -> [String: String] {
        let schema = try JSONSerialization.data(withJSONObject: request.schema, options: .sortedKeys)
        let prompt = request.prompt
        let result = try await Self.inFolder { folder in
            let schemaFile = folder.appending(path: "schema.json")
            try schema.write(to: schemaFile)
            let arguments = arguments(prompt: prompt, schema: String(decoding: schema, as: UTF8.self), schemaFile: schemaFile)
            return try await Self.run(command, arguments, input: prompt, in: folder)
        }
        do {
            return try request.places(in: result.output)
        } catch SortingError.unreadable where result.status != 0 {
            throw Self.lastLine(of: result.errors).map(SortingError.failed) ?? SortingError.unreadable
        }
    }

    /// Runs a command to its end, with its files in `folder`. Cancelling stops it.
    static func run(_ tool: URL, _ arguments: [String], input: String, in folder: URL) async throws
        -> (output: Data, errors: String, status: Int32) {
        // Files and not pipes, which would have to be emptied while it runs.
        let files = ["input", "output", "errors"].map { folder.appending(path: $0) }
        try Data(input.utf8).write(to: files[0])
        for file in files.dropFirst() { try Data().write(to: file) }
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        try FileManager.default.createDirectory(at: workplace, withIntermediateDirectories: true)
        process.currentDirectoryURL = workplace
        // A command written in JavaScript needs the Node that is installed beside it.
        var environment = ProcessInfo.processInfo.environment
        let path = [tool.deletingLastPathComponent()] + folders
        environment["PATH"] = (path.map(\.path) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        process.environment = environment
        process.standardInput = try FileHandle(forReadingFrom: files[0])
        process.standardOutput = try FileHandle(forWritingTo: files[1])
        process.standardError = try FileHandle(forWritingTo: files[2])
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in continuation.resume() }
                do {
                    try process.run()
                    // Cancelled before there was anything to stop.
                    if Task.isCancelled { stop(process) }
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            stop(process)
        }
        try Task.checkCancellation()
        return (try Data(contentsOf: files[1]), try String(decoding: Data(contentsOf: files[2]), as: UTF8.self),
                process.terminationStatus)
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    /// What a command says went wrong comes last.
    static func lastLine(of text: String) -> String? {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
    }
}

// MARK: Ollama

/// The models that Ollama runs on this Mac, through the server it has for them.
public enum Ollama {
    public static let appIdentifier = "com.electron.ollama"
    private static let server = URL(string: "http://127.0.0.1:11434/api/")!

    /// The models that can answer a question, or nothing while Ollama is not running.
    public static func models() async -> [String]? {
        var request = URLRequest(url: server.appending(path: "tags"))
        request.timeoutInterval = 2
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return models(in: data)
    }

    static func models(in data: Data) -> [String]? {
        struct List: Decodable {
            struct Model: Decodable {
                let name: String
                /// Earlier versions do not say.
                let capabilities: [String]?
            }
            let models: [Model]
        }
        return (try? JSONDecoder().decode(List.self, from: data))?.models
            .filter { $0.capabilities?.contains("completion") ?? true }.map(\.name)
    }

    static func sort(_ request: SortingRequest, model: String) async throws -> [String: String] {
        let body: [String: Any] = [
            "model": model, "stream": false, "think": false, "format": request.schema,
            // The same question gets the same answer, and has room for a long Dock.
            "options": ["temperature": 0, "num_ctx": 8192],
            "messages": [["role": "user", "content": request.prompt]],
        ]
        var call = URLRequest(url: server.appending(path: "chat"))
        call.httpMethod = "POST"
        call.httpBody = try JSONSerialization.data(withJSONObject: body)
        // It says nothing until it is done.
        call.timeoutInterval = 600
        do {
            return try request.places(in: try await URLSession.shared.data(for: call).0)
        } catch let error as URLError where error.code == .cannotConnectToHost {
            throw SortingError.notRunning
        }
    }
}
