import Foundation

/// Apps kept together inside a category. Groups do not contain other groups.
public struct AppGroup: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    /// The ID of the category it is in.
    public var category: String
    /// The colour behind its icon: "white", "gray", "dark", "black" or the name of a category colour.
    /// Nil follows the category.
    public var background: String?

    public init(id: String = UUID().uuidString, name: String, category: String, background: String? = nil) {
        self.background = background
        self.id = id
        self.name = name
        self.category = category
    }
}
