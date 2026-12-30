import Foundation

/// The Dock's own settings that a popup goes by, and what the Dock takes for one that was never set.
/// The groups' apps do not have `DockPreferences`.
enum DockSetting {
    private static let domain = "com.apple.dock"

    private static func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, domain as CFString) }

    /// Has the system look for changes. Without it, the settings are as they were found before.
    static func synchronize() { CFPreferencesAppSynchronize(domain as CFString) }

    static var tileSize: Double { value("tilesize") as? Double ?? 64 }
    /// Whether items grow under the pointer, and to which size.
    static var isMagnified: Bool { value("magnification") as? Bool ?? false }
    static var largestSize: Double? { value("largesize") as? Double }
    static var side: DockEdge.Side {
        switch value("orientation") as? String {
        case "left": .left
        case "right": .right
        default: .bottom
        }
    }
    /// Whether open apps have a dot under them.
    static var showsIndicators: Bool { value("show-process-indicators") as? Bool ?? true }
}
