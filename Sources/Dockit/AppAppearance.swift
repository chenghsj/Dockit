import AppKit
import Observation
import SwiftUI

/// Whether the window is light or dark, when that is not the system's choice.
///
/// Only the window: what the app shows at the Dock goes with the Dock, which is as light or dark as the system.
enum AppAppearance: String {
    case light, dark

    static let key = "appearance"

    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

/// Whether the system is light or dark now.
///
/// The window is always told one of the two, also when it goes with the system. Told nothing after one of them,
/// SwiftUI gives the window back to the system but leaves what is in it as it was: white texts on white.
@MainActor @Observable
final class SystemAppearance {
    static let shared = SystemAppearance()

    private(set) var colorScheme: ColorScheme
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init() {
        let app = NSApplication.shared
        colorScheme = Self.colorScheme(of: app.effectiveAppearance)
        // The app's own, which the choice for the window does not change.
        observation = app.observe(\.effectiveAppearance) { [weak self] app, _ in
            MainActor.assumeIsolated { self?.colorScheme = Self.colorScheme(of: app.effectiveAppearance) }
        }
    }

    private static func colorScheme(of appearance: NSAppearance) -> ColorScheme {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }
}
