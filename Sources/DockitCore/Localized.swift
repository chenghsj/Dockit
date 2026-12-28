import Foundation

/// The text in the user's language. The texts in the code are Traditional Chinese, and are also the keys.
/// For a text with values in it, use `String(localized:)`.
public func localized(_ text: String) -> String {
    Bundle.main.localizedString(forKey: text, value: text, table: nil)
}
