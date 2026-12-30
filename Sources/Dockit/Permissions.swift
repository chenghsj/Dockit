import AppKit
import Observation

/// What the user has to allow this app in the system's settings: Accessibility and Screen Recording. Knows
/// whether each is given, asks for it, and notices when it is given while a page that asks for it shows.
///
/// A view that goes by one of the answers is drawn again when another answer comes, whoever asked.
@MainActor @Observable
final class Permissions {
    /// What a permission is needed for. Asking the Dock where its items are and telling it where the pointer is
    /// are both under Accessibility, but the system has a question of its own for each, and nothing says that
    /// the two answers are always the same or change at the same moment. So each use goes by its own question.
    enum Use { case readingDock, tellingDock, recordingScreen }

    static let shared = Permissions(system: SystemPermissions())

    @ObservationIgnored private let system: any PermissionSystem
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var recordingAskedAt = -Double.infinity
    private var given: Set<Use> = []

    /// `pause` is how long `watch` waits between two looks.
    init(system: any PermissionSystem, pause: Duration = .seconds(1)) {
        self.system = system
        self.pause = pause
    }

    /// Whether the Dock says where its items are. The system answers in a few hundredths of a thousandth of a
    /// second, so it is asked every time, and an answer that is taken back counts at once.
    var mayReadDock: Bool {
        look(at: .readingDock)
        return given.contains(.readingDock)
    }

    /// Whether the Dock can be told where the pointer is, as of the last `look`. Asking takes a few thousandths
    /// of a second on the main thread, and this is needed many times a second while a group is open.
    var mayTellDock: Bool { given.contains(.tellingDock) }

    /// Whether the screen can be recorded. Asking takes as long, and this is needed every time the Dock is looked
    /// at. So the answer is kept: for good once it is yes, which is not taken back from a running app, and for
    /// a moment while it is no.
    var mayRecordScreen: Bool {
        if given.contains(.recordingScreen) { return true }
        guard system.now - recordingAskedAt > 2 else { return false }
        recordingAskedAt = system.now
        look(at: .recordingScreen)
        return given.contains(.recordingScreen)
    }

    /// Asks the system now, whatever is kept.
    func look(at use: Use) { note(system.isGiven(use), for: use) }

    /// Looks at once and then every second, until the permission is given or the task is cancelled: for as long
    /// as a page shows that asks for it. It is given in the system's settings, and so while that page is open.
    func watch(_ use: Use) async {
        look(at: use)
        while !given.contains(use) {
            do { try await Task.sleep(for: pause) } catch { return }
            look(at: use)
        }
    }

    /// Shows the system's own request, and nothing where the system shows it no more.
    @discardableResult
    func request(_ use: Use) -> Bool {
        let isGiven = system.request(use)
        // Whether the screen can be recorded is for `mayRecordScreen` to find out.
        if use != .recordingScreen { note(isGiven, for: use) }
        return isGiven
    }

    /// Shows the system's request, and its list in System Settings while the permission is not given: the request
    /// puts the app in that list, but often does not show, or only once.
    func ask(for use: Use) {
        if !request(use) { system.openSettings(for: use) }
    }

    /// Only what is another answer than before is a change to those who go by it.
    private func note(_ isGiven: Bool, for use: Use) {
        guard isGiven != given.contains(use) else { return }
        if isGiven { given.insert(use) } else { given.remove(use) }
    }
}

/// Who gives the permissions: the system, or a stand-in for it in tests, which are never to show a request.
@MainActor
protocol PermissionSystem {
    /// The seconds since the system started.
    var now: TimeInterval { get }
    func isGiven(_ use: Permissions.Use) -> Bool
    /// Shows the request, and answers whether the permission is given already.
    func request(_ use: Permissions.Use) -> Bool
    /// Opens the list that the permission is given in.
    func openSettings(for use: Permissions.Use)
}

private struct SystemPermissions: PermissionSystem {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func isGiven(_ use: Permissions.Use) -> Bool {
        switch use {
        case .readingDock: AXIsProcessTrusted()
        case .tellingDock: CGPreflightPostEventAccess()
        case .recordingScreen: CGPreflightScreenCaptureAccess()
        }
    }

    func request(_ use: Permissions.Use) -> Bool {
        switch use {
        case .readingDock: requestAccessibility()
        case .tellingDock: requestAccessibility() || CGRequestPostEventAccess()
        case .recordingScreen: CGRequestScreenCaptureAccess()
        }
    }

    private func requestAccessibility() -> Bool {
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        return AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    func openSettings(for use: Permissions.Use) {
        let list = use == .recordingScreen ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(list)") else { return }
        // Brought to the front, or it opens unseen on another desktop.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration) { settings, _ in
            guard let settings else { return }
            Task { @MainActor in
                NSApp.yieldActivation(to: settings)
                settings.activate(from: .current, options: [.activateAllWindows])
            }
        }
    }
}
