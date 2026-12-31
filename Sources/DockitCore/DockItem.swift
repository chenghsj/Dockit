import Foundation

/// One item as the Dock keeps it in its settings. Only this knows how the Dock writes one.
public struct DockItem {
    /// What the Dock shows it as.
    public enum Kind: Equatable {
        /// On the right side of the Dock this can also be a file.
        case app
        /// `folder` is shown with its own icon, `stack` as a pile of what is in it.
        case folder, stack
        case web
        /// An empty place, as wide as so many halves of an item. Nil where only the Dock knows how wide.
        case gap(halves: Int?)
        case other
    }

    /// The small apps that this app puts in the Dock.
    public enum Helper {
        case divider, group
    }

    /// As it was read. It is written back untouched, so bookmarks and any keys this app does not know about survive.
    public let raw: [String: Any]
    private let data: [String: Any]

    public init(_ raw: [String: Any]) {
        self.raw = raw
        data = raw["tile-data"] as? [String: Any] ?? [:]
    }

    private var type: String? { raw["tile-type"] as? String }

    public var kind: Kind {
        switch type {
        case "file-tile": .app
        case "directory-tile": data["displayas"] as? Int == 1 ? .folder : .stack
        case "url-tile": .web
        case "small-spacer-tile": .gap(halves: 1)
        case "spacer-tile": .gap(halves: 2)
        case let type?: type.hasSuffix("spacer-tile") ? .gap(halves: nil) : .other
        case nil: .other
        }
    }

    /// Told by the identifier alone, whatever the kind is. Folders made by this app are told by where they are:
    /// see `DockFolder.parse`.
    public var helper: Helper? {
        guard let identifier else { return nil }
        if identifier.hasPrefix(DockDivider.identifierPrefix) { return .divider }
        return identifier.hasPrefix(DockGroup.identifierPrefix) ? .group : nil
    }

    /// Whether it only sets apart what is on both sides of it.
    var isSpacer: Bool { isGap || helper == .divider }

    var isGap: Bool {
        if case .gap = kind { true } else { false }
    }

    /// Where the app, folder or file is. The Dock writes an address, but a plain path is one as well. It can also
    /// be on the web. Not in its standard form, which is for who compares two of them.
    public var address: URL? {
        guard let string = (data["file-data"] as? [String: Any])?["_CFURLString"] as? String else { return nil }
        return string.hasPrefix("/") ? URL(fileURLWithPath: string) : URL(string: string)
    }

    public var identifier: String? { data["bundle-identifier"] as? String }

    public var name: String? { data["file-label"] as? String }

    /// What stands for it in the signature of a Dock, which is also kept on disk. Nil for an app, whose place
    /// among equal ones counts too.
    var signature: String? {
        switch helper {
        // The identifier includes the look, so a new look counts as a difference.
        case .divider: "spacer:\(identifier ?? "")"
        case .group: "group:\(identifier ?? "")"
        case nil: isGap ? "spacer:\(type ?? "")" : nil
        }
    }

    /// Whether that is what stands for a gap or divider.
    static func isSpacer(signature: String) -> Bool { signature.hasPrefix("spacer:") }

    // MARK: New ones

    /// The Dock fills in the rest, such as the bookmark, when it reads it.
    public static func app(at url: URL, name: String, identifier: String?) -> DockItem {
        var data: [String: Any] = ["file-label": name, "file-type": 41, "file-data": fileData(url)]
        data["bundle-identifier"] = identifier
        return made("file-tile", data)
    }

    public static func folder(at url: URL, name: String) -> DockItem {
        made("directory-tile", [
            "arrangement": 1, // By name
            "displayas": 1, // As a folder, which shows our icon
            "showas": 2, // As a grid
            "preferreditemsize": -1,
            "file-label": name,
            "file-type": 2,
            "file-data": fileData(url),
        ])
    }

    /// The Dock has gaps as wide as an item and half as wide. Wider ones are several side by side,
    /// with the half one last.
    public static func gaps(halves: Int) -> [DockItem] {
        (0..<max(halves, 0) / 2).map { _ in made("spacer-tile", [:]) } + (halves % 2 == 1 ? [made("small-spacer-tile", [:])] : [])
    }

    /// The same item for an app that is elsewhere by now. The bookmark leads to where it was, so that goes.
    func moved(to url: URL, name: String) -> DockItem {
        var data = data
        data["file-data"] = Self.fileData(url)
        data["file-label"] = name
        data["book"] = nil
        var raw = raw
        raw["tile-data"] = data
        return DockItem(raw)
    }

    private static func made(_ type: String, _ data: [String: Any]) -> DockItem {
        DockItem(["GUID": Int(UInt32.random(in: 1...UInt32.max)), "tile-type": type, "tile-data": data])
    }

    /// An app is a folder too, and the Dock writes those with a slash at the end, whether they are there or not.
    /// One that has the slash already stays letter for letter: made again from its path, some signs in it would be
    /// written another way.
    private static func fileData(_ url: URL) -> [String: Any] {
        let url = url.hasDirectoryPath ? url : URL(filePath: url.path, directoryHint: .isDirectory)
        return ["_CFURLString": url.absoluteString, "_CFURLStringType": 15]
    }
}
