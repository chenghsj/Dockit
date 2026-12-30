import Foundation
import Observation

/// The texts of the language the app shows itself in. An app gets its language as it opens, so texts in
/// a language that is chosen later have to be asked for where they are kept.
///
/// Whatever asks for a text while it works out what to show depends on the language by that, and is worked
/// out again when another one is chosen: no more of a window changes than its texts.
public final class Localization: Observable, @unchecked Sendable {
    public static let shared = Localization()
    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var kept: Bundle?

    /// Nil for the language the app was opened in.
    public var bundle: Bundle? {
        get {
            registrar.access(self, keyPath: \.bundle)
            return lock.withLock { kept }
        }
        set {
            registrar.withMutation(of: self, keyPath: \.bundle) { lock.withLock { kept = newValue } }
        }
    }
}

extension Bundle {
    /// Where the texts of the language on the screen are: for `String(localized:bundle:)`.
    public static var shown: Bundle { Localization.shared.bundle ?? .main }
}

/// The text in the user's language. The texts in the code are Traditional Chinese, and are also the keys.
/// For a text with values in it, use `String(localized:bundle:)` with `Bundle.shown`.
public func localized(_ text: String) -> String {
    Bundle.shown.localizedString(forKey: text, value: text, table: nil)
}
