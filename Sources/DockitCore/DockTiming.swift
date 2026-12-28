import Foundation

/// How the Dock hides and comes back, and whether it marks open apps. Nil values leave the choice to macOS.
public struct DockTiming: Codable, Equatable, Sendable {
    public static let systemDelay = 0.2
    public static let systemDuration = 0.5

    public var hides: Bool
    /// Seconds the pointer waits at the edge before the Dock appears.
    public var delay: Double?
    /// Length of the sliding animation. Zero turns it off.
    public var duration: Double?
    /// The dots under open apps. Nil in backups from before this was kept.
    public var showsIndicators: Bool?

    public init(hides: Bool = false, delay: Double? = nil, duration: Double? = nil, showsIndicators: Bool? = nil) {
        self.showsIndicators = showsIndicators
        self.hides = hides
        self.delay = delay
        self.duration = duration
    }
}
