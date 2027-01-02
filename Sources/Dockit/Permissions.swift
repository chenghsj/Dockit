import AppKit
import DockitCore
import Observation

/// What the user has to allow this app in the system's settings: Accessibility and Screen Recording. Knows
/// whether each is given, asks for it, and notices when it is given while a page that asks for it shows.
/// Nothing is asked for by itself: the system's request has no word about what it is for.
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
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var recordingAskedAt = -Double.infinity
    private var given: Set<Use> = []
    /// Whether the app could record the screen if it were opened now, as of the last look by `watchRecording`.
    private var recordsOnceReopened = false
    /// Which apps the system lets this one control, as of the last `look`.
    private var reach = Reach.none

    /// `pause` is how long `watch` waits between two looks, and `patience` how long `ask` waits for the request.
    init(system: any PermissionSystem, pause: Duration = .seconds(1), patience: Duration = .seconds(0.8)) {
        self.system = system
        self.pause = pause
        self.patience = patience
    }

    /// Whether the Dock says where its items are. The system answers in a few hundredths of a thousandth of a
    /// second, so it is asked every time, and an answer that is taken back counts at once.
    var mayReadDock: Bool {
        look(at: .readingDock)
        return given.contains(.readingDock)
    }

    /// The same as of the last `look`, for views: asking while one is drawn could have it drawn again.
    var readsDock: Bool { given.contains(.readingDock) }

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

    /// From macOS 27.3 on, Accessibility can be given for some apps only.
    enum Reach { case none, some, all }

    /// How a permission stands, for the one place that shows it.
    enum Standing {
        case missing
        /// For some apps only: not for the Dock, or not for telling it where the pointer is.
        case partly
        /// Given, and not all of it counts before the app is opened again.
        case needsReopening
        case given
    }

    /// Reading the Dock counts at once. Telling it where the pointer is does not: a running app goes on
    /// hearing no, for as long as it runs (macOS 27.3).
    var accessibility: Standing {
        switch (readsDock, mayTellDock) {
        case (true, true): .given
        case _ where reach == .all: .needsReopening
        case (true, _): .partly
        // Whatever the other answer is, which may be from before the permission was taken back.
        case (false, _): reach == .some ? .partly : .missing
        }
    }

    /// The system may only let the app record once it is opened again, and until then tells it no more than that
    /// it may not.
    var recording: Standing {
        if mayRecordScreen { return .given }
        return recordsOnceReopened ? .needsReopening : .missing
    }

    /// Asks the system now, whatever is kept.
    func look(at use: Use) {
        let readDock = readsDock
        note(system.isGiven(use), for: use)
        // Taken back. The other one is under the same switch, and nobody may ask for it for long.
        if readDock, !readsDock, mayTellDock { note(system.isGiven(.tellingDock), for: .tellingDock) }
        guard use != .recordingScreen else { return }
        let reach = system.reach
        if reach != self.reach { self.reach = reach }
    }

    /// Looks at once and then every second, until the permission is given or the task is cancelled: for as long
    /// as a page shows that asks for it. It is given in the system's settings, and so while that page is open.
    func watch(_ use: Use) async {
        look(at: use)
        while !given.contains(use) {
            do { try await Task.sleep(for: pause) } catch { return }
            look(at: use)
        }
    }

    /// Finds out whether the permission to record was given, which this running app is not told, until it counts or
    /// the task is cancelled. That takes a program of its own each time. So it is asked at once, and then only
    /// while the system's settings are open, where it is given and taken back, and once more after they closed.
    func watchRecording() async {
        var wereOpen = true
        while !mayRecordScreen {
            let areOpen = system.settingsAreOpen
            if areOpen || wereOpen {
                let answer = await system.recordsOnceReopened()
                if answer != recordsOnceReopened { recordsOnceReopened = answer }
            }
            wereOpen = areOpen
            do { try await Task.sleep(for: pause) } catch { return }
        }
    }

    /// Shows the system's own request, and nothing where the system shows it no more.
    @discardableResult
    func request(_ use: Use) -> Bool {
        let isGiven = system.request(use)
        // Whether the screen can be recorded is for `mayRecordScreen` to find out.
        if use == .recordingScreen { return isGiven }
        // Not by what the request says: for telling the Dock it is a yes as soon as Accessibility is allowed, also
        // while this app cannot do it yet. The button then did nothing at all.
        look(at: use)
        return given.contains(use)
    }

    /// Shows the system's request, or its list in System Settings where no request shows: it puts the app in that
    /// list, but often does not show, or only once. Never both, as the request has a button for the list itself.
    /// Nothing tells whether it shows but its window, a moment later. One that is still there from before does
    /// not count: it may be behind other windows, and the button would seem to do nothing.
    @discardableResult
    func ask(for use: Use) -> Task<Void, Never>? {
        opening?.cancel()
        let before = system.requestWindows
        guard !request(use) else { return nil }
        let task = Task {
            let end = ContinuousClock.now + patience
            repeat {
                if !system.requestWindows.isSubset(of: before) { return }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            } while ContinuousClock.now < end
            system.openSettings(for: use)
        }
        opening = task
        return task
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
    /// Which apps this one may control, be the Dock among them or not.
    var reach: Permissions.Reach { get }
    /// Shows the request, and answers whether the permission is given already.
    func request(_ use: Permissions.Use) -> Bool
    /// Whether the app could record the screen if it were opened now.
    func recordsOnceReopened() async -> Bool
    var settingsAreOpen: Bool { get }
    /// The windows of requests that are on the screen, of any app.
    var requestWindows: Set<CGWindowID> { get }
    /// Opens the list that the permission is given in.
    func openSettings(for use: Permissions.Use)
}

private struct SystemPermissions: PermissionSystem {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func isGiven(_ use: Permissions.Use) -> Bool {
        switch use {
        case .readingDock: readsDock
        case .tellingDock: CGPreflightPostEventAccess()
        case .recordingScreen: CGPreflightScreenCaptureAccess()
        }
    }

    var reach: Permissions.Reach {
        guard AXIsProcessTrusted() else { return .none }
        guard #available(macOS 27.3, *) else { return .all }
        return isTrusted(for: kAXTrustedCheckTargetAllApplications) ? .all : .some
    }

    /// `AXIsProcessTrusted` says yes where the permission is for any app at all.
    private var readsDock: Bool {
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        return isTrusted(for: DockPreferences.systemDomain as CFString)
    }

    @available(macOS 27.3, *)
    private func isTrusted(for app: CFString) -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: app] as CFDictionary)
    }

    func request(_ use: Permissions.Use) -> Bool {
        switch use {
        case .readingDock: requestAccessibility()
        case .tellingDock: requestAccessibility() || CGRequestPostEventAccess()
        case .recordingScreen: CGRequestScreenCaptureAccess()
        }
    }

    /// The answer stays the same for as long as a program runs, and a new one started by this app counts as it.
    func recordsOnceReopened() async -> Bool {
        let question = Process()
        question.executableURL = Bundle.main.executableURL
        question.environment = ProcessInfo.processInfo.environment.merging([Launch.asksToRecord: "1"]) { $1 }
        return await withCheckedContinuation { answer in
            question.terminationHandler = { answer.resume(returning: $0.terminationStatus == Launch.mayRecord) }
            do { try question.run() } catch { answer.resume(returning: false) }
        }
    }

    var settingsAreOpen: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").isEmpty
    }

    /// A process of the system's own shows them, and who owns a window may be asked without a permission.
    var requestWindows: Set<CGWindowID> {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return Set(all.compactMap {
            $0[kCGWindowOwnerName] as? String == "universalAccessAuthWarn" ? $0[kCGWindowNumber] as? CGWindowID : nil
        })
    }

    private func requestAccessibility() -> Bool {
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": true]
        // For all of them: telling the Dock where the pointer is takes more than the Dock alone.
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = kAXTrustedCheckTargetAllApplications
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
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
