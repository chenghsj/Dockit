import Foundation
import Observation

/// Whether the blocks that were applied are shown right now. Turning them off ends the recording of the screen at
/// once, and nothing of the Dock itself changes, so this does not wait for "apply": protected films, as those of
/// Netflix, do not play while the screen is recorded.
///
/// Ending the recording from the system's own menu turns them off too. A recording that came back by itself
/// could not be got rid of.
@MainActor @Observable
final class BlockSwitch {
    static let shared = BlockSwitch(defaults: .standard)
    private static let key = "hidesBlocks"

    @ObservationIgnored private let defaults: UserDefaults
    var isOn: Bool {
        didSet { defaults.set(!isOn, forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isOn = !defaults.bool(forKey: Self.key)
    }
}

extension DockModel {
    /// Whether blocks that were applied may be shown. Once they are turned off in the settings they are gone before
    /// "apply" too, which is otherwise waited for: whoever turns them off does not expect to be recorded any longer.
    var maySplitDock: Bool { settings.splitsDock && BlockSwitch.shared.isOn }
}
