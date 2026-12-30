import AppKit

/// Who shows a group's popup now: Dockit, while the pointer is over the group, or the group's own app after
/// a click on it. The two are programs of their own, and this is all that they know of each other.
///
/// Whether a popup is shown is read from the list of windows, which is also right after the other program
/// has crashed. It tells that there is a popup, and not of which group.
@MainActor
public enum ShownPopups {
    /// Dockit, and the copy built for development, which has an identity and preferences of its own.
    /// The same as in `AppIdentity`, which the groups' apps do not have.
    nonisolated static let dockit = ["local.docksorter.app", "local.docksorter.app.dev"]
    /// What the identities of all of Dockit's programs begin with.
    nonisolated private static let family = "local.docksorter."
    /// Set in Dockit's preferences while it can keep the Dock from showing the name of an open group.
    private static let namesKey = "hidesGroupNames"
    /// Sent to every app as a group's own app shows its popup, and again as the popup closes.
    /// The object is the bundle identifier of the group's app.
    private static let didOpen = Notification.Name("local.docksorter.popup.opened")
    private static let didClose = Notification.Name("local.docksorter.popup.closed")

    // MARK: The windows

    /// A popup that is closing is given this, to tell it from one that is open.
    /// Read back as a number of less precision, so the two are compared with room between them.
    nonisolated static let closingAlpha = 0.9

    /// Has the other programs find the window as an open popup.
    static func markOpen(_ window: NSWindow) { window.level = .popUpMenu }

    /// Has the other programs take the window for gone, while it still fades away.
    static func markClosing(_ window: NSWindow) { window.alphaValue = closingAlpha }

    /// Who wants to know of a popup, which is also whose popups count.
    enum Asker {
        /// A group's own app, about Dockit.
        case group
        /// Dockit, about every other program of its own: the groups' apps, and the other copy of Dockit.
        case dockit

        fileprivate func counts(_ owner: String) -> Bool {
            switch self {
            case .group: ShownPopups.dockit.contains(owner)
            case .dockit: owner.hasPrefix(ShownPopups.family)
            }
        }
    }

    /// Whether Dockit itself shows a popup, as it does while the pointer is over a group.
    static var isShownByDockit: Bool { isShown(to: .group) }

    /// Whether another program already shows a popup, so that a second one does not cover it.
    public static var isShownByAnotherApp: Bool { isShown(to: .dockit) }

    private static func isShown(to asker: Asker) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return isShown(to: asker, in: windows, own: ProcessInfo.processInfo.processIdentifier) {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    }

    /// `windows` is as the system lists them, `own` the process that asks, and `owner` tells a process's identity.
    nonisolated static func isShown(
        to asker: Asker, in windows: [[CFString: Any]], own: pid_t, owner: (pid_t) -> String?
    ) -> Bool {
        windows.contains { window in
            // One that is fading away does not count.
            guard window[kCGWindowLayer] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)),
                  window[kCGWindowAlpha] as? Double ?? 1 > (1 + closingAlpha) / 2,
                  let pid = window[kCGWindowOwnerPID] as? pid_t, pid != own else { return false }
            return owner(pid).map(asker.counts) ?? false
        }
    }

    // MARK: The names

    /// Whether a group's app has to leave room for the name that the Dock shows. Not while Dockit is running
    /// and takes the name away as the popup opens.
    static var leavesNameRoom: Bool {
        leavesNameRoom { identifier in
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else { return false }
            CFPreferencesAppSynchronize(identifier as CFString)
            return CFPreferencesCopyAppValue(namesKey as CFString, identifier as CFString) as? Bool == true
        }
    }

    nonisolated static func leavesNameRoom(unlessKeptAwayBy keepsAway: (String) -> Bool) -> Bool {
        !dockit.contains(where: keepsAway)
    }

    /// Dockit's word for the groups' apps, on whether their popups have to leave room for the name.
    public static func say(keepsNamesAway: Bool) {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: namesKey) != keepsNamesAway { defaults.set(keepsNamesAway, forKey: namesKey) }
    }

    // MARK: The groups' own apps

    /// To be said by a group's app as its popup comes and as it goes.
    static func opened() { post(didOpen) }
    static func closed() { post(didClose) }

    private static func post(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(
            name, object: Bundle.main.bundleIdentifier, userInfo: nil, deliverImmediately: true
        )
    }

    /// The groups whose own apps show their popups now, by bundle identifier, as far as was heard. From one group
    /// to the next there are two for a moment, and which of them is heard of first is not certain.
    struct OpenGroups {
        enum Word {
            case opened, closed
            /// An app has ended, whichever it is.
            case ended
        }

        private(set) var all: Set<String> = []

        /// Whether the word is about a group. Most apps that end are none.
        mutating func hear(_ word: Word, from app: String) -> Bool {
            switch word {
            case .opened: all.insert(app)
            case .closed: all.remove(app)
            case .ended: return all.remove(app) != nil
            }
            return true
        }
    }

    /// Tells Dockit which groups are open by a click, with every word that comes of one of them, for as long as
    /// Dockit runs.
    public static func listen(_ heard: @escaping @MainActor (Set<String>) -> Void) {
        final class Known { var groups = OpenGroups() }
        let known = Known()
        let hear: @MainActor (OpenGroups.Word, String) -> Void = { word, app in
            if known.groups.hear(word, from: app) { heard(known.groups.all) }
        }
        for (name, word) in [(didOpen, OpenGroups.Word.opened), (didClose, .closed)] {
            _ = DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { note in
                let group = note.object as? String ?? ""
                MainActor.assumeIsolated { hear(word, group) }
            }
        }
        // A group's app that ends without a word, as when it crashes, no longer shows anything.
        _ = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let app = app?.bundleIdentifier else { return }
            MainActor.assumeIsolated { hear(.ended, app) }
        }
    }
}
