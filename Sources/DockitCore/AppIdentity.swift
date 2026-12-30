import Foundation

/// Which copy of the app this is. A copy built for trying out changes has an identity of its own, so that
/// macOS keeps its permissions, its preferences and its place in the menu bar apart from the released app's.
/// Both arrange the same Dock from the same data, so only one of them may run at a time.
public enum AppIdentity {
    public static let released = "local.docksorter.app"
    public static let development = released + ".dev"

    /// What this copy is called, which is how its user tells it from the other one: "Dockit", or "Dockit Dev".
    public static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Dockit"
    }

    /// The identity of the other copy, or nothing for an app that is neither.
    public static func other(than identifier: String) -> String? {
        switch identifier {
        case released: development
        case development: released
        default: nil
        }
    }

    /// What a development copy takes over from the released app's preferences when it has none of its own:
    /// all but what is about updates, which it does not look for.
    public static func inherited(_ preferences: [String: Any]) -> [String: Any] {
        preferences.filter { !$0.key.hasPrefix("SU") }
    }
}
