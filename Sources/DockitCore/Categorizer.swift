import Foundation

/// What the categorizer looks at. Kept separate from `Bundle` so rules can be tested.
public struct AppFacts {
    public var bundleIdentifier: String?
    public var name: String
    public var declaredCategory: String?
    public var isBrowser: Bool

    public init(bundleIdentifier: String?, name: String, declaredCategory: String? = nil, isBrowser: Bool = false) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.declaredCategory = declaredCategory
        self.isBrowser = isBrowser
    }

    public init(tile: DockTile) {
        let info = tile.url.flatMap { Bundle(url: $0)?.infoDictionary } ?? [:]
        self.init(
            bundleIdentifier: tile.bundleIdentifier ?? info["CFBundleIdentifier"] as? String,
            name: tile.label,
            declaredCategory: info["LSApplicationCategoryType"] as? String,
            isBrowser: Self.looksLikeBrowser(info)
        )
    }

    /// Browsers open both web links and HTML files. Other link handlers rarely claim both.
    static func looksLikeBrowser(_ info: [String: Any]) -> Bool {
        let schemes = (info["CFBundleURLTypes"] as? [[String: Any]] ?? [])
            .flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            .map { $0.lowercased() }
        guard schemes.contains("http"), schemes.contains("https") else { return false }
        return (info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []).contains { type in
            let types = type["LSItemContentTypes"] as? [String] ?? []
            let extensions = type["CFBundleTypeExtensions"] as? [String] ?? []
            return types.contains("public.html") || extensions.contains("html")
        }
    }
}

public enum Categorizer {
    /// Returns the ID of one of `DockCategory.defaults`.
    public static func category(for app: AppFacts) -> String {
        if let id = app.bundleIdentifier?.lowercased() {
            if let match = known[id] { return match }
            if let match = knownPrefixes.first(where: { id.hasPrefix($0.0) }) { return match.1 }
        }
        let declared = declaredCategory(app.declaredCategory)
        // Many browsers and other apps call themselves "productivity", so check for better evidence first.
        if let declared, declared != "productivity" { return declared }
        if app.isBrowser { return "browser" }
        return keywordCategory(app.name) ?? declared ?? DockCategory.other.id
    }

    private static func declaredCategory(_ value: String?) -> String? {
        guard let value, let name = value.split(separator: ".").last.map(String.init) else { return nil }
        if name.hasSuffix("games") { return "entertainment" }
        return switch name {
        case "developer-tools": "development"
        case "business", "productivity", "education", "reference": "productivity"
        case "graphics-design", "photography", "video": "creative"
        case "entertainment", "music", "sports", "news", "books", "magazines-newspapers": "entertainment"
        case "social-networking": "communication"
        case "finance": "finance"
        case "healthcare-fitness", "medical", "lifestyle", "travel", "weather", "food-drink", "shopping": "lifestyle"
        case "utilities": "utilities"
        default: nil
        }
    }

    private static func keywordCategory(_ name: String) -> String? {
        let name = name.lowercased()
        let words = Set(name.split { !$0.isLetter }.map(String.init))
        for (category, latin, chinese) in keywords {
            if !words.isDisjoint(with: latin) || chinese.contains(where: name.contains) { return category }
        }
        return nil
    }

    private static let keywords: [(String, Set<String>, [String])] = [
        ("finance", ["trading", "trader", "bank", "stocks", "wallet", "crypto", "finance"],
         ["證券", "銀行", "股票", "投資", "記帳"]),
        ("communication", ["mail", "chat", "messenger", "meet", "meeting"], ["郵件", "訊息", "會議"]),
        ("ai", ["ai", "gpt", "llm", "copilot"], []),
        ("entertainment", ["game", "games", "music", "player"], ["遊戲", "音樂"]),
    ]

    /// Lowercased bundle identifiers whose declared category is missing or misleading.
    private static let known: [String: String] = {
        let groups: [String: [String]] = [
            "browser": [
                "com.apple.safari", "com.google.chrome", "company.thebrowser.browser", "company.thebrowser.dia",
            ],
            "communication": [
                "com.apple.mail", "com.apple.mobilesms", "com.apple.facetime", "com.apple.mobilephone",
                "com.apple.addressbook", "com.tinyspeck.slackmacgap", "com.microsoft.teams2",
                "com.microsoft.outlook", "us.zoom.xos", "com.readdle.smartemail-mac",
                "com.superhuman.electron", "net.whatsapp.whatsapp", "ru.keepcoder.telegram",
            ],
            "ai": [
                "com.openai.chat", "com.openai.codex", "com.openai.atlas", "com.google.geminimacos",
                "com.meta.endo", "com.electron.ollama", "ai.elementlabs.lmstudio", "ai.perplexity.mac",
                "com.apple.siri.launcher", "com.apple.campo", "com.anysphere.sand",
            ],
            "development": [
                "com.apple.terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.warp-stable",
                "net.kovidgoyal.kitty", "com.github.githubclient", "com.github.githubapp",
                "com.todesktop.230313mzl4w4u92", "dev.zed.zed", "com.jlcodes.cockpit-tools", "dev.herdr.app",
                "com.postmanlabs.mac",
            ],
            "productivity": [
                "com.google.drivefs", "com.getdropbox.dropbox", "com.apple.journal", "com.apple.helpviewer",
            ],
            "creative": ["org.blenderfoundation.blender", "com.apple.photos", "com.imobie.focusee"],
            "entertainment": [
                "com.colliderli.iina", "org.videolan.vlc", "com.apple.tv", "com.apple.quicktimeplayerx",
                "com.apple.podcasts", "com.valvesoftware.steam",
            ],
            "finance": ["com.apple.stocks"],
            "lifestyle": ["com.apple.weather", "com.apple.home", "com.apple.findmy"],
            "utilities": [
                "com.raycast.macos", "com.runningwithcrayons.alfred", "com.hegenberg.bettertouchtool",
                "com.tw93.moleapp", "com.apple.passwords", "com.apple.screencontinuity",
                "com.apple.calculator", "com.apple.clock", "com.apple.diskutility", "com.apple.magnifier",
            ],
        ]
        return Dictionary(uniqueKeysWithValues: groups.flatMap { category, ids in ids.map { ($0, category) } })
    }()

    private static let knownPrefixes: [(String, String)] = [
        ("com.anthropic.", "ai"),
        ("com.apple.dt.", "development"),
        ("com.jetbrains.", "development"),
        ("com.adobe.", "creative"),
        ("com.google.drivefs.shortcuts.", "productivity"),
    ]
}
