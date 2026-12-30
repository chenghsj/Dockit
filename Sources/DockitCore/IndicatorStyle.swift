import Foundation

/// How open apps are marked in the Dock when this app marks them, in place of the Dock's own dots:
/// those come in one look only. The marks are drawn on top of the Dock, while this app runs.
public struct IndicatorStyle: Codable, Equatable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable {
        case dot, bar
    }

    public static let sizeRange = 2.0...8.0
    public static let lengthRange = 0.15...0.8
    public static let opacityRange = 0.2...1.0

    /// Whether this app marks open apps. The Dock's own dots are then off, which waits for "apply"
    /// like all that the Dock itself has to be changed for.
    public var isOwn = false
    public var shape = Shape.dot
    /// Across a dot, or how thick a bar is, in points.
    public var size = 4.0
    /// How long a bar is, relative to an app's place in the Dock.
    public var length = 0.4
    public var opacity = 1.0
    public var tint = DividerStyle.Tint.white

    public init() {}

    /// These looks, for a Dock that is marked as `self` says.
    public func keepingLook(of other: IndicatorStyle) -> IndicatorStyle {
        var style = other
        style.isOwn = isOwn
        return style
    }
}
