import AppKit
import DockitCore
import ServiceManagement

/// Takes the app off this Mac, with what it has put there: its items in the Dock, its settings and backups,
/// its preferences, the permissions it was given and the app itself.
@MainActor
enum Uninstaller {
    /// Not offered to a copy that works on a scratch copy of the Dock: its data is not where the app's is.
    static var isOffered: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["DOCKIT_DOMAIN"] == nil && environment["DOCKIT_DATA_DIR"] == nil && Bundle.main.bundleIdentifier != nil
    }

    /// The other copy of the app, when it is on this Mac: the released app for a copy built to try things out,
    /// and the other way round. Both arrange the same Dock from the same data, which then has to stay: the other
    /// copy arranges the Dock again from it when it is opened next.
    static var otherCopy: String? {
        guard let identifier = Bundle.main.bundleIdentifier, let other = AppIdentity.other(than: identifier),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: other) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static var leftovers: Leftovers? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        return Leftovers(identifier: identifier, library: URL.libraryDirectory, folder: .inUse, keepsData: otherCopy != nil)
    }

    static func run(_ model: DockModel) async {
        guard isOffered, let leftovers else { return }
        // The Dock first, while the small apps in it are still there to be told from the others. Also where the other
        // copy stays: that one may not be opened for long, or ever.
        await model.makeDockPlain(always: true)
        try? await SMAppService.mainApp.unregister()
        // The rest once this copy has ended: until then it would write its preferences back.
        let cleaner = Process()
        cleaner.executableURL = URL(fileURLWithPath: "/bin/sh")
        cleaner.arguments = ["-c", Leftovers.script, "sh"] + leftovers.arguments(process: ProcessInfo.processInfo.processIdentifier)
        try? cleaner.run()
        // From a disk image or a folder that cannot be written to, the app stays where it is.
        try? FileManager.default.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)
        AppDelegate.leavesDockArranged = true
        NSApp.terminate(nil)
    }
}
