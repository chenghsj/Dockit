import Foundation

/// What is behind a group's icon: a colour and how much of it shows.
/// Kept as one text in `AppGroup.background`, such as "blue@50", so that older settings still read.
public struct GroupShade: Equatable, Sendable {
    public static let opacities = [1.0, 0.75, 0.5, 0.25]

    /// "white", "gray", "dark", "black", "clear" or the name of a category colour. Nil follows the category.
    public var name: String?
    /// From 0 to 1. Says nothing for "clear", which shows no colour at all.
    public var opacity: Double

    public init(name: String?, opacity: Double = 1) {
        self.name = name
        self.opacity = min(max(opacity, 0), 1)
    }

    public init(_ stored: String?) {
        let parts = (stored ?? "").split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        let name = parts.first.map(String.init) ?? ""
        let percent = parts.count > 1 ? Double(parts[1]) : nil
        self.init(name: name.isEmpty ? nil : name, opacity: (percent ?? 100) / 100)
    }

    public var stored: String? {
        guard opacity < 1, name != "clear" else { return name }
        return "\(name ?? "")@\(Int((opacity * 100).rounded()))"
    }
}
