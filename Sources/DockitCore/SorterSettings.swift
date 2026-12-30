import Foundation

/// What its user has chosen: which apps go together, in which order, and how the Dock looks with them.
/// The settings of the look are read and changed as if they were here: `settings.splitsDock`.
@dynamicMemberLookup
public struct SorterSettings: Codable, Equatable, Sendable {
    public var categories: [DockCategory] = DockCategory.defaults
    /// Choices made by hand, from tile key to category ID. They win over automatic rules.
    public var assignments: [String: String] = [:]
    /// Categories shown as a folder.
    public var collapsed: Set<String> = []
    public var groups: [AppGroup] = []
    /// From tile key to group ID. Apps outside any group are not listed.
    public var grouped: [String: String] = [:]
    /// Whether quitting takes dividers, groups and folders out of the Dock again.
    public var leavesDockPlain = true
    public var look = DockLook()

    public init() {}

    public subscript<Value>(dynamicMember path: KeyPath<DockLook, Value>) -> Value { look[keyPath: path] }

    public subscript<Value>(dynamicMember path: WritableKeyPath<DockLook, Value>) -> Value {
        get { look[keyPath: path] }
        set { look[keyPath: path] = newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case categories, assignments, collapsed, groups, grouped, leavesDockPlain
    }

    // Files from earlier versions lack newer settings.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        categories = try values.decodeIfPresent([DockCategory].self, forKey: .categories) ?? categories
        assignments = try values.decodeIfPresent([String: String].self, forKey: .assignments) ?? assignments
        collapsed = try values.decodeIfPresent(Set<String>.self, forKey: .collapsed) ?? collapsed
        groups = try values.decodeIfPresent([AppGroup].self, forKey: .groups) ?? groups
        grouped = try values.decodeIfPresent([String: String].self, forKey: .grouped) ?? grouped
        leavesDockPlain = try values.decodeIfPresent(Bool.self, forKey: .leavesDockPlain) ?? leavesDockPlain
        look = try DockLook(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(categories, forKey: .categories)
        try values.encode(assignments, forKey: .assignments)
        try values.encode(collapsed, forKey: .collapsed)
        try values.encode(groups, forKey: .groups)
        try values.encode(grouped, forKey: .grouped)
        try values.encode(leavesDockPlain, forKey: .leavesDockPlain)
        try look.encode(to: encoder)
    }

    /// These settings, with the choices that are not part of an arrangement taken from `current`:
    /// see `DockLook.keepingPreferences`.
    public func keepingPreferences(of current: SorterSettings) -> SorterSettings {
        var settings = self
        settings.leavesDockPlain = current.leavesDockPlain
        settings.look = look.keepingPreferences(of: current.look)
        return settings
    }

    public func categoryID(for tile: DockTile) -> String {
        let candidates = [assignments[tile.key], Categorizer.category(for: AppFacts(tile: tile))]
        return candidates.compactMap { $0 }.first { id in categories.contains { $0.id == id } }
            ?? DockCategory.other.id
    }
}
