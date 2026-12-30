import AppKit
import DockitCore

/// The language this app shows itself in, when that is not the system's. It is the setting macOS itself keeps
/// for an app, under Language & Region in System Settings, so a choice made there shows here and the other way round.
///
/// An app gets its language as it opens. What this app shows itself takes up another language at once all the
/// same: see `shown`. What the system shows for it does not, until the app is opened again.
@MainActor @Observable
final class AppLanguage {
    static let shared = AppLanguage()

    /// The languages the app has texts in, each by its own name.
    static let all = [
        ("en", "English"), ("zh-Hant", "繁體中文"), ("zh-Hans", "简体中文"), ("ja", "日本語"), ("ko", "한국어"),
        ("fr", "Français"), ("de", "Deutsch"), ("es", "Español"),
    ]
    private static let key = "AppleLanguages"
    /// The language the app was opened in, which its menus and the system's dialogs keep.
    private static let opened = Bundle.main.preferredLocalizations.first

    /// The language the texts on the screen are in now. SwiftUI takes its own texts from the language of
    /// `locale`, and all others are asked for as they are shown: see `Localization`.
    private(set) var shown = AppLanguage.opened ?? "zh-Hant"
    var locale: Locale { Locale(identifier: shown) }

    /// Nil for the system's language.
    var chosen: String? {
        get {
            _ = shown
            // Only what is kept for this app: asked plainly, the system's own languages answer too.
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
            guard let first = (own?[Self.key] as? [String])?.first else { return nil }
            // The system may have added a region, as in "zh-Hant-TW".
            return Self.all.map(\.0).first { first == $0 || first.hasPrefix($0 + "-") } ?? first
        }
        set {
            if let newValue {
                UserDefaults.standard.set([newValue], forKey: Self.key)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.key)
            }
            let wanted = newValue.map { [$0] } ?? Self.systemLanguages
            let language = Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: wanted).first
                ?? shown
            // The texts of the language the app was opened in are the ones it has anyway.
            Localization.shared.bundle = language == Self.opened ? nil
                : Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
            shown = language
        }
    }

    /// What the system is set to, whatever is kept for this app.
    private static var systemLanguages: [String] {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[key] as? [String] ?? Locale.preferredLanguages
    }

    /// Whether the menu bar and the system's dialogs are still in another language than the rest,
    /// which they are until the app is opened again.
    var waits: Bool { shown != Self.opened }

    /// Opens the app again, which is when all of it is in the chosen language: macOS gives an app its language
    /// as it opens, and the menu bar, the system's dialogs and the windows for new versions keep it until the
    /// app ends. The Dock stays as it is meanwhile, and is not taken apart and arranged again.
    static func reopen() {
        let again = Process()
        again.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Only once this copy is gone: a second copy would bring this one forward and end.
        again.arguments = [
            "-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.1; done; open \"$1\"",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
        ]
        guard (try? again.run()) != nil else { return }
        AppDelegate.leavesDockArranged = true
        NSApp.terminate(nil)
    }
}
