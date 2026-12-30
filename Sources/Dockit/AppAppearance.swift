import SwiftUI

/// Whether the window is light or dark, when that is not the system's choice.
///
/// Only the window: what the app shows at the Dock goes with the Dock, which is as light or dark as the system.
enum AppAppearance: String {
    case light, dark

    static let key = "appearance"

    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}
