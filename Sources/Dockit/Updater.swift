import AppKit
import Observation
import Sparkle

/// Looks for new versions of this app and installs them.
@MainActor @Observable
final class Updater {
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    /// The controller does not keep it.
    @ObservationIgnored private let windows = UpdateWindows()
    private(set) var canCheck = false

    /// Whether this copy of the app knows where new versions are published.
    /// A copy that was built without that, or that runs on a scratch copy of the Dock, never updates itself.
    var isAvailable: Bool { controller != nil }

    /// When it last looked for a new version. Changes along with `canCheck`, which is off while it looks.
    var lastCheck: Date? {
        _ = canCheck
        return controller?.updater.lastUpdateCheckDate
    }

    var checksAutomatically: Bool {
        didSet { controller?.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    init() {
        let knowsFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        let isScratch = ProcessInfo.processInfo.environment["DOCKIT_DOMAIN"] != nil
        controller = knowsFeed && !isScratch
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: windows, userDriverDelegate: nil) : nil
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

/// Brings Sparkle's window back in front when the new version is ready to install. Looking for a version puts
/// the app in front, but the download takes a while, and whoever went to another app meanwhile never saw
/// the button that installs: an app that is only in the menu bar has no Dock icon to find its window by.
private final class UpdateWindows: NSObject, SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        DispatchQueue.main.async {
            // None while a version downloads without asking, which is not to interrupt anyone.
            let sparkle = Bundle(for: SPUUpdater.self)
            let shown = NSApp.windows.filter { window in
                window.isVisible && window.windowController.map { Bundle(for: type(of: $0)) == sparkle } == true
            }
            guard !shown.isEmpty else { return }
            AppDelegate.comeForward()
            shown.forEach { $0.makeKeyAndOrderFront(nil) }
        }
    }
}
