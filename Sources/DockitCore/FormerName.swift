import Foundation

/// The file name this app had before it was called Dockit. An update replaces what is in the app,
/// but leaves its file name as it was.
public enum FormerName {
    static let former = "DockSorter.app"
    static let current = "Dockit.app"
    static let bundleIdentifier = "local.docksorter.app"

    /// Gives the app at `app` its current name and returns where it is now, or nothing where it stays as it is:
    /// it has another name, there already is a Dockit next to it, or it may not be changed.
    public static func rename(_ app: URL) -> URL? {
        guard app.lastPathComponent == former else { return nil }
        let renamed = renamed(app)
        // Fails, and changes nothing, where something has that name already.
        guard (try? FileManager.default.moveItem(at: app, to: renamed)) != nil else { return nil }
        return renamed
    }

    /// Items for the Dock, with this app's own pointing to where it is after `rename`.
    /// The Dock's bookmark for it is from before the update that replaced the app, and leads nowhere.
    static func updated(_ apps: [[String: Any]]) -> [[String: Any]] {
        apps.map { item in
            guard var data = item["tile-data"] as? [String: Any],
                  data["bundle-identifier"] as? String == bundleIdentifier,
                  let string = (data["file-data"] as? [String: Any])?["_CFURLString"] as? String,
                  let url = string.hasPrefix("/") ? URL(fileURLWithPath: string) : URL(string: string),
                  url.isFileURL, url.lastPathComponent == former,
                  !FileManager.default.fileExists(atPath: url.path),
                  FileManager.default.fileExists(atPath: renamed(url).path) else { return item }
            data["file-data"] = ["_CFURLString": renamed(url).absoluteString, "_CFURLStringType": 15] as [String: Any]
            data["file-label"] = "Dockit"
            data["book"] = nil
            var item = item
            item["tile-data"] = data
            return item
        }
    }

    private static func renamed(_ app: URL) -> URL {
        app.deletingLastPathComponent().appending(path: current, directoryHint: .isDirectory)
    }
}

extension DockPreferences {
    /// Makes the Dock show this app under its current name, if it still has the former one.
    public func adoptCurrentName() throws {
        let contents = try read()
        guard (FormerName.updated(contents.apps) as NSArray) != (contents.apps as NSArray) else { return }
        try write(contents)
        try restartDock()
    }
}
