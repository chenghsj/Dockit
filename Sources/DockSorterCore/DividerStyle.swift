import Foundation

/// How dividers look. Sizes are in points on a Dock of ordinary size.
public struct DividerStyle: Codable, Equatable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable {
        case solid, dashed, dotted, dot
    }

    public enum Tint: Codable, Equatable, Hashable, Sendable {
        case gray, white, black
        /// The color of the category that follows.
        case category
        /// Red, green and blue as six hexadecimal digits.
        case custom(String)
    }

    public static let thicknessRange = 1.0...8.0
    public static let lengthRange = 0.2...1.0
    public static let opacityRange = 0.1...1.0

    public var shape = Shape.solid
    public var thickness = 1.0
    /// Relative to an app icon.
    public var length = 0.7
    public var opacity = 0.6
    public var tint = Tint.gray

    public init() {}

    /// Names the look, so that each one gets apps of its own. macOS caches icons per app.
    public func look(for category: DockCategory) -> String {
        if self == DividerStyle() { return "thin" }
        let color = switch tint {
        case .gray: "gray"
        case .white: "white"
        case .black: "black"
        case .category: category.color.rawValue
        case .custom(let hex): hex
        }
        return [shape.rawValue, String(Int((thickness * 10).rounded())), String(Int((length * 100).rounded())),
                String(Int((opacity * 100).rounded())), color].joined(separator: "-")
    }
}
