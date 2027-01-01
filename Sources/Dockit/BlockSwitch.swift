import Foundation
import Observation

/// Whether the blocks that were applied are shown right now. Ending the recording of the screen from the system's own
/// menu turns them off, until they are asked for again in the window: a recording that came back by itself could not
/// be got rid of. Nothing of the Dock itself changes, so neither waits for "apply".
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
