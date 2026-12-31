import Foundation

public struct DockCategory: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var symbol: String
    public var color: CategoryColor

    public init(id: String = UUID().uuidString, name: String, symbol: String, color: CategoryColor) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.color = color
    }

    /// Whether its user made it. The rules put apps only in the others, which this app comes with.
    public var isOwn: Bool { !Self.defaults.contains { $0.id == id } }

    /// Always present, so every app has somewhere to go.
    public static let other = DockCategory(id: "other", name: localized("其他"), symbol: "square.grid.2x2", color: .gray)

    public static let defaults: [DockCategory] = [
        .init(id: "browser", name: localized("瀏覽器"), symbol: "globe", color: .blue),
        .init(id: "communication", name: localized("通訊"), symbol: "bubble.left.and.bubble.right", color: .green),
        .init(id: "productivity", name: localized("工作"), symbol: "checklist", color: .orange),
        .init(id: "ai", name: "AI", symbol: "sparkles", color: .purple),
        .init(id: "development", name: localized("開發"), symbol: "hammer", color: .indigo),
        .init(id: "creative", name: localized("創作"), symbol: "paintbrush", color: .pink),
        .init(id: "entertainment", name: localized("娛樂"), symbol: "play.circle", color: .red),
        .init(id: "finance", name: localized("理財"), symbol: "chart.line.uptrend.xyaxis", color: .mint),
        .init(id: "lifestyle", name: localized("生活"), symbol: "leaf", color: .teal),
        .init(id: "utilities", name: localized("工具"), symbol: "wrench.and.screwdriver", color: .brown),
        other,
    ]
}

public enum CategoryColor: String, Codable, CaseIterable, Sendable {
    case blue, teal, mint, green, orange, red, pink, purple, indigo, brown, gray
}
