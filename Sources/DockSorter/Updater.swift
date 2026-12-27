import Foundation
import Observation
import Sparkle

/// Looks for new versions of this app and installs them.
@MainActor @Observable
final class Updater {
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    private(set) var canCheck = false

    /// Whether this copy of the app knows where new versions are published.
    /// A copy that was built without that, or that runs on a scratch copy of the Dock, never updates itself.
    var isAvailable: Bool { controller != nil }

    var checksAutomatically: Bool {
        didSet { controller?.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    init() {
        let knowsFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        let isScratch = ProcessInfo.processInfo.environment["DOCK_SORTER_DOMAIN"] != nil
        controller = knowsFeed && !isScratch
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil) : nil
        checksAutomatically = controller?.updater.automaticallyChecksForUpdates ?? false
        observation = controller?.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            let canCheck = change.newValue ?? false
            Task { @MainActor in self?.canCheck = canCheck }
        }
    }

    func check() {
        controller?.checkForUpdates(nil)
    }
}
