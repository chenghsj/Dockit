import Foundation

/// Dividers, groups and folders that were made for an earlier arrangement and that nothing can bring back.
public struct UnusedFiles: Equatable, Sendable {
    public let urls: [URL]
    /// In bytes, as they take up on the disk.
    public let size: Int

    public var isEmpty: Bool { urls.isEmpty }
    public static let none = UnusedFiles(urls: [], size: 0)
}

extension Storage {
    /// What neither `dock`, which is the Dock as it is now, nor any backup refers to.
    public func unusedFiles(dock: DockContents, folder: DataFolder = .inUse) -> UnusedFiles {
        let files = FileManager.default
        var used = Self.paths(in: folder.updated(dock.apps + dock.others))
        // Every list in the folder counts, also those this version does not know about.
        let lists = [directory, directory.appending(path: "Backups")].flatMap {
            (try? files.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? []
        }.filter { $0.pathExtension == "plist" }
        for list in lists {
            // A list that cannot be read may refer to anything, so nothing is unused then.
            guard let data = try? Data(contentsOf: list),
                  let contents = try? PropertyListSerialization.propertyList(from: data, format: nil) else {
                return .none
            }
            // Backups from before the data folder got its current name refer to the former one.
            used.formUnion(Self.paths(in: folder.updated(contents)))
        }
        func children(_ url: URL) -> [URL] {
            (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        }
        // Dividers are kept by look, one folder for each. Earlier versions kept them all together.
        let dividers = children(dividerDirectory).flatMap { $0.pathExtension == "app" ? [$0] : children($0) }
        let unused = (dividers + children(folderDirectory)).filter { candidate in
            let path = candidate.standardizedFileURL.path
            return !candidate.lastPathComponent.hasPrefix(".")
                && !used.contains { $0 == path || $0.hasPrefix(path + "/") }
        }
        return UnusedFiles(urls: unused, size: unused.reduce(0) { $0 + Self.size(of: $1) })
    }

    /// Returns how many could not be removed.
    @discardableResult
    public func remove(_ unused: UnusedFiles) -> Int {
        unused.urls.count { (try? FileManager.default.removeItem(at: $0)) == nil }
    }

    /// The paths of all files that a property list mentions.
    private static func paths(in value: Any) -> Set<String> {
        switch value {
        case let string as String:
            let url = string.hasPrefix("file:") ? URL(string: string) : string.hasPrefix("/") ? URL(fileURLWithPath: string) : nil
            return url.map { [$0.standardizedFileURL.path] } ?? []
        case let list as [Any]: return list.reduce(into: []) { $0.formUnion(paths(in: $1)) }
        case let values as [String: Any]: return values.values.reduce(into: []) { $0.formUnion(paths(in: $1)) }
        default: return []
        }
    }

    private static func size(of url: URL) -> Int {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        return all.compactMap { $0 as? URL }.reduce(0) { total, file in
            let values = try? file.resourceValues(forKeys: keys)
            return total + (values?.isRegularFile == true ? values?.totalFileAllocatedSize ?? 0 : 0)
        }
    }
}
