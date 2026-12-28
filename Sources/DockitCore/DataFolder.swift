import Foundation

/// Where settings, backups and the small apps made for the Dock are kept, and how they got there
/// from the folder that earlier versions used under the app's former name.
public struct DataFolder: Sendable {
    public let current: URL
    public let former: URL

    public static let standard = DataFolder(
        current: URL.applicationSupportDirectory.appending(path: "Dockit"),
        former: URL.applicationSupportDirectory.appending(path: "DockSorter")
    )

    /// The standard one, or one that changes no paths where the move did not work and the former folder stays in use.
    /// Read once, after `adopt`.
    public static let inUse = standard.isAdopted ? standard : DataFolder(current: standard.former, former: standard.former)

    public init(current: URL, former: URL) {
        self.current = current.standardizedFileURL
        self.former = former.standardizedFileURL
    }

    /// Moves the former folder to the current place, once. A link stays at the former place, because the Dock
    /// and the backups still refer to the apps in it by that path until the Dock is next arranged.
    public func adopt() {
        let files = FileManager.default
        let isLink = (try? files.destinationOfSymbolicLink(atPath: former.path)) != nil
        guard !isLink, files.fileExists(atPath: former.path), !files.fileExists(atPath: current.path) else { return }
        do {
            try files.moveItem(at: former, to: current)
            try files.createSymbolicLink(at: former, withDestinationURL: current)
        } catch {
            // Half done would leave the Dock without its apps, so the folder goes back.
            if !files.fileExists(atPath: former.path) { try? files.moveItem(at: current, to: former) }
        }
    }

    /// Whether the data is in the current place, and not still in the former one.
    public var isAdopted: Bool {
        !FileManager.default.fileExists(atPath: former.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: former.path)) != nil
    }

    /// A property list as read from the Dock or a backup, with paths into the former folder changed to the
    /// current one. Everything that compares paths then sees one and the same place.
    public func updated(_ value: Any) -> Any {
        switch value {
        case let string as String: updated(string)
        case let list as [Any]: list.map(updated)
        case let values as [String: Any]: values.mapValues(updated)
        default: value
        }
    }

    public func updated(_ text: String) -> String {
        guard text.hasPrefix("file:") || text.hasPrefix("/") else { return text }
        var text = text
        for (old, new) in [
            (former.path(percentEncoded: true), current.path(percentEncoded: true)),
            (former.path(percentEncoded: false), current.path(percentEncoded: false)),
        ] {
            let (old, new) = (Self.withSlash(old), Self.withSlash(new))
            if let range = text.range(of: old) { text.replaceSubrange(range, with: new) }
        }
        return text
    }

    private static func withSlash(_ path: String) -> String { path.hasSuffix("/") ? path : path + "/" }
}
