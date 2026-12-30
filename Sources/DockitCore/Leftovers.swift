import Foundation

/// What the app has put on this Mac besides itself, for taking all of it away again.
public struct Leftovers: Equatable {
    /// Whose preferences and permissions go: this copy's own, by its identity.
    public let identifiers: [String]
    /// The files and folders that go.
    public let files: [URL]

    /// `identifier` is this copy's identity and `library` the user's Library folder. With `keepsData`,
    /// what the two copies of the app share stays: the folder with the settings, the backups and the small apps
    /// in the Dock. That is for when the other copy is still on this Mac.
    public init(identifier: String, library: URL, folder: DataFolder = .standard, keepsData: Bool) {
        identifiers = [identifier]
        var files = [
            "Preferences/\(identifier).plist", "Caches/\(identifier)", "Caches/\(identifier).sparkle",
            "HTTPStorages/\(identifier)", "HTTPStorages/\(identifier).binarycookies",
            "Saved Application State/\(identifier).savedState", "WebKit/\(identifier)",
        ].map { library.appending(path: $0) }
        if !keepsData {
            // The link at the former place first: it leads to the folder.
            files += [folder.former, folder.current]
            // The small apps in the Dock keep preferences of their own.
            let preferences = library.appending(path: "Preferences")
            let names = (try? FileManager.default.contentsOfDirectory(atPath: preferences.path)) ?? []
            files += names.filter { name in Self.helperPrefixes.contains { name.hasPrefix($0) } }.sorted()
                .map { preferences.appending(path: $0) }
        }
        // Nothing outside the Library, whatever a folder was set to.
        let root = library.standardizedFileURL.path + "/"
        var seen: Set<String> = []
        self.files = files.map(\.standardizedFileURL).filter { $0.path.hasPrefix(root) && $0.path.count > root.count && seen.insert($0.path).inserted }
    }

    private static let helperPrefixes = [DockGroup.identifierPrefix, DockDivider.identifierPrefix, "local.docksorter.launcher."]

    /// Run by `/bin/sh` with `arguments`: waits for the app to end, which would write its preferences back,
    /// then forgets the preferences and the permissions and removes the files.
    public static let script = """
    pid="$1"; shift
    while kill -0 "$pid" 2>/dev/null; do sleep 0.1; done
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do
      /usr/bin/defaults delete "$1" >/dev/null 2>&1
      /usr/bin/tccutil reset All "$1" >/dev/null 2>&1
      shift
    done
    [ $# -gt 0 ] && shift
    for path in "$@"; do /bin/rm -rf -- "$path"; done
    """

    /// What `script` is given: the app's process, the identities, and the files after "--".
    public func arguments(process: Int32) -> [String] {
        [String(process)] + identifiers + ["--"] + files.map(\.path)
    }
}
