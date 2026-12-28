import Foundation

public struct InstalledApp: Sendable {
    public let url: URL
    public let bundleIdentifier: String?
    public let name: String
}

public enum InstalledApps {
    public static let folders = [
        URL(filePath: "/Applications", directoryHint: .isDirectory),
        URL(filePath: "/System/Applications", directoryHint: .isDirectory),
        URL.homeDirectory.appending(path: "Applications", directoryHint: .isDirectory),
    ]

    /// Lists apps in the folders and their subfolders, such as Utilities.
    public static func scan(_ folders: [URL] = folders, depth: Int = 2) -> [InstalledApp] {
        folders.flatMap { folder -> [InstalledApp] in
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
            )) ?? []
            return contents.flatMap { url -> [InstalledApp] in
                if url.pathExtension == "app" { return app(at: url).map { [$0] } ?? [] }
                let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                return isFolder && depth > 1 ? scan([url], depth: depth - 1) : []
            }
        }
    }

    private static func app(at url: URL) -> InstalledApp? {
        guard let bundle = Bundle(url: url), bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true
        else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return InstalledApp(
            url: url, bundleIdentifier: bundle.bundleIdentifier,
            name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        )
    }
}

extension DockTile {
    /// A new Dock entry. The Dock fills in the rest, such as the bookmark, when it reads it.
    public init(app: InstalledApp) {
        let url = URL(filePath: app.url.path, directoryHint: .isDirectory)
        var data: [String: Any] = [
            "file-label": app.name,
            "file-type": 41,
            "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15] as [String: Any],
        ]
        data["bundle-identifier"] = app.bundleIdentifier
        let raw: [String: Any] = [
            "GUID": Int(UInt32.random(in: 1...UInt32.max)), "tile-type": "file-tile", "tile-data": data,
        ]
        let key = app.bundleIdentifier ?? url.path
        self.init(id: key, key: key, label: app.name, bundleIdentifier: app.bundleIdentifier, url: url, raw: raw)
    }
}
