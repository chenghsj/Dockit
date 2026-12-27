import DockSorterCore
import Foundation

/// SF Symbols that come with macOS, with Apple's own categories and search words.
struct SymbolCatalog: Sendable {
    struct Category: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
    }

    static let common = Category(id: "common", name: localized("常用"))
    static let all = Category(id: "all", name: localized("全部"))
    static let commonSymbols = [
        "folder", "globe", "bubble.left.and.bubble.right", "envelope", "checklist", "calendar", "briefcase",
        "doc.text", "sparkles", "hammer", "terminal", "paintbrush", "camera", "film", "music.note", "play.circle",
        "gamecontroller", "chart.line.uptrend.xyaxis", "cart", "book", "graduationcap", "leaf", "house", "heart",
        "airplane", "wrench.and.screwdriver", "star", "square.grid.2x2", "person.2", "phone", "video", "photo",
        "newspaper", "creditcard", "dollarsign.circle", "lock", "gearshape", "cpu", "cloud", "bolt", "flame",
        "fork.knife", "cup.and.saucer", "car", "map", "figure.run", "pawprint", "gift",
    ]

    static let shared = SymbolCatalog(
        folder: URL(filePath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources")
    )

    let categories: [Category]
    private let names: [String]
    private let words: [String: [String]]
    private let members: [String: Set<String>]

    /// Falls back to the common symbols if a future macOS moves the catalog.
    init(folder: URL) {
        func load<T>(_ name: String, as type: T.Type) -> T? {
            (try? Data(contentsOf: folder.appending(path: name)))
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? T }
        }
        // Restricted symbols may only stand for one Apple product or feature.
        let restricted = load("symbol_restrictions.strings", as: [String: String].self) ?? [:]
        // Variants for other scripts look the same in this app.
        let scripts: Set<Substring> = ["ar", "hi", "he", "zh", "ja", "ko", "th", "bn", "gu", "kn", "ml", "mr", "or",
                                       "pa", "ta", "te", "km", "my", "sat", "mni", "si", "el", "ru", "rtl"]
        let order = load("symbol_order.plist", as: [String].self) ?? []
        names = order.isEmpty ? Self.commonSymbols : order.filter { name in
            restricted[name] == nil && !(name.split(separator: ".").last.map(scripts.contains) ?? false)
        }
        words = load("symbol_search.plist", as: [String: [String]].self) ?? [:]
        var members: [String: Set<String>] = [:]
        for (name, keys) in load("symbol_categories.plist", as: [String: [String]].self) ?? [:] {
            for key in keys { members[key, default: []].insert(name) }
        }
        self.members = members
        let known = (load("categories.plist", as: [[String: String]].self) ?? []).compactMap { $0["key"] }
        categories = [Self.common, Self.all] + known.compactMap { key in
            guard members[key] != nil, let name = Self.categoryNames[key] else { return nil }
            return Category(id: key, name: localized(name))
        }
    }

    /// A search looks through every category.
    func symbols(in category: Category, matching search: String) -> [String] {
        let tokens = search.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.isEmpty else {
            let terms = tokens.map { token in [token] + Self.translations(of: token) }
            return names.filter { name in
                let parts = name.split(separator: ".").map(String.init)
                let keywords = words[name] ?? words[parts.dropLast().joined(separator: ".")] ?? []
                return terms.allSatisfy { options in
                    options.contains { term in
                        name.hasPrefix(term) || parts.contains { $0.hasPrefix(term) }
                            || keywords.contains { $0.lowercased().hasPrefix(term) }
                    }
                }
            }
        }
        if category == Self.common { return Self.commonSymbols }
        if category == Self.all { return names }
        return names.filter { members[category.id]?.contains($0) ?? false }
    }

    private static func translations(of token: String) -> [String] {
        guard token.contains(where: { !$0.isASCII }) else { return [] }
        return chinese.filter { $0.key.contains(token) || token.contains($0.key) }.flatMap(\.value)
    }

    private static let categoryNames = [
        "communication": "通訊", "weather": "天氣", "maps": "地圖", "objectsandtools": "物件與工具", "devices": "裝置",
        "cameraandphotos": "相機與照片", "gaming": "遊戲", "connectivity": "連線", "transportation": "交通",
        "automotive": "汽車", "accessibility": "輔助使用", "privacyandsecurity": "隱私與安全", "human": "人物",
        "home": "居家", "fitness": "健身", "nature": "自然", "editing": "編輯", "textformatting": "文字格式",
        "media": "媒體", "keyboard": "鍵盤", "commerce": "商務", "time": "時間", "health": "健康", "shapes": "形狀",
        "arrows": "箭頭", "indices": "編號", "math": "數學",
    ]

    /// Apple's search words are in English only.
    private static let chinese: [String: [String]] = [
        "音樂": ["music", "headphones", "guitars", "pianokeys"], "影片": ["video", "film", "movie"],
        "電影": ["film", "movie", "popcorn"], "電視": ["tv"], "播放": ["play"], "遊戲": ["game", "gamecontroller", "dice"],
        "照片": ["photo", "camera"], "相機": ["camera"], "麥克風": ["mic"], "喇叭": ["speaker"], "耳機": ["headphones"],
        "房子": ["house", "home"], "家": ["house", "home"], "建築": ["building"], "公司": ["building", "briefcase"],
        "工作": ["briefcase", "work"], "學校": ["graduationcap", "school"], "學習": ["book", "graduationcap", "education"],
        "書": ["book"], "閱讀": ["book", "eyeglasses", "reading"], "筆記": ["note", "pencil"], "筆": ["pencil", "pen"],
        "文件": ["doc", "document"], "資料夾": ["folder"], "資料": ["folder", "cylinder", "database"], "日曆": ["calendar"],
        "行事曆": ["calendar"], "時間": ["clock", "time"], "時鐘": ["clock"], "鬧鐘": ["alarm"], "計時": ["timer"],
        "郵件": ["envelope", "mail"], "信": ["envelope", "mail"], "訊息": ["message", "bubble"], "聊天": ["message", "bubble"],
        "電話": ["phone"], "人": ["person", "figure"], "朋友": ["person.2", "person"], "家庭": ["figure.2", "house"],
        "愛心": ["heart"], "心": ["heart"], "星": ["star"], "旗": ["flag"], "書籤": ["bookmark"], "標籤": ["tag"],
        "圖釘": ["pin"], "禮物": ["gift"], "購物": ["cart", "bag", "shopping"], "商店": ["storefront", "cart", "bag"],
        "錢": ["dollarsign", "banknote", "money"], "理財": ["chart", "banknote", "dollarsign"], "股票": ["chart"],
        "圖表": ["chart"], "信用卡": ["creditcard"], "銀行": ["building.columns", "bank", "banknote"],
        "天氣": ["cloud", "sun", "weather"], "太陽": ["sun"], "月亮": ["moon"], "雲": ["cloud"], "雨": ["rain", "umbrella"],
        "雪": ["snow", "snowflake"], "火": ["flame", "fire"], "水": ["drop", "water"], "閃電": ["bolt"], "電": ["bolt", "battery"],
        "樹": ["tree"], "葉": ["leaf"], "花": ["camera.macro", "flower"], "動物": ["pawprint", "animal", "cat", "dog"],
        "貓": ["cat"], "狗": ["dog"], "鳥": ["bird"], "魚": ["fish"], "地球": ["globe", "earth"], "網路": ["network", "globe", "wifi"],
        "瀏覽器": ["safari", "globe", "macwindow"], "地圖": ["map"], "位置": ["location", "mappin"], "旅行": ["airplane", "suitcase"],
        "飛機": ["airplane"], "車": ["car", "bus", "bicycle"], "火車": ["tram", "train"], "腳踏車": ["bicycle"], "船": ["ferry", "sailboat"],
        "運動": ["figure", "sports", "dumbbell"], "健身": ["dumbbell", "figure"], "跑步": ["running", "figure.run"],
        "健康": ["heart", "cross", "health"], "藥": ["pills", "medicine"], "醫": ["stethoscope", "cross", "medical"],
        "食物": ["fork", "food", "carrot"], "餐": ["fork", "food"], "咖啡": ["cup.and.saucer", "coffee", "mug"], "蛋糕": ["birthday"],
        "工具": ["wrench", "hammer", "screwdriver"], "設定": ["gear", "slider"], "齒輪": ["gear"], "鑰匙": ["key"],
        "鎖": ["lock"], "安全": ["shield", "lock"], "隱私": ["hand.raised", "lock"], "電腦": ["desktopcomputer", "laptopcomputer", "computer"],
        "筆電": ["laptopcomputer"], "手機": ["iphone", "smartphone"], "手錶": ["applewatch", "watch"], "鍵盤": ["keyboard"],
        "滑鼠": ["computermouse"], "印表機": ["printer"], "晶片": ["cpu", "memorychip"], "程式": ["terminal", "curlybraces", "chevron.left.forwardslash"],
        "開發": ["hammer", "terminal", "curlybraces"], "終端機": ["terminal"], "機器人": ["robot", "sparkles"], "智慧": ["brain", "sparkles"],
        "大腦": ["brain"], "魔法": ["wand", "sparkles"], "燈": ["lightbulb", "lamp"], "想法": ["lightbulb"], "設計": ["paintbrush", "paintpalette", "ruler"],
        "畫": ["paintbrush", "scribble"], "顏色": ["paintpalette", "swatchpalette"], "剪刀": ["scissors"], "放大鏡": ["magnifyingglass"],
        "搜尋": ["magnifyingglass", "search"], "垃圾桶": ["trash"], "下載": ["arrow.down", "download"], "上傳": ["arrow.up", "upload"],
        "分享": ["square.and.arrow.up", "share"], "連結": ["link"], "箭頭": ["arrow"], "勾": ["checkmark"], "加": ["plus"],
        "眼睛": ["eye"], "手": ["hand"], "新聞": ["newspaper"], "通知": ["bell"], "鈴": ["bell"], "箱": ["shippingbox", "archivebox"],
        "圓": ["circle"], "方": ["square"], "三角": ["triangle"], "皇冠": ["crown"], "獎": ["trophy", "medal", "rosette"], "拼圖": ["puzzlepiece"],
    ]
}
