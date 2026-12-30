import AppKit
import DockitCore
import Testing
@testable import Dockit

@MainActor @Suite struct FolderSharesTests {
    /// As other tools write it: a path, and not the address the Dock makes of it.
    private func folder(_ path: String) -> [String: Any] {
        ["tile-type": "directory-tile", "tile-data": [
            "displayas": 1, "file-data": ["_CFURLString": path, "_CFURLStringType": 0] as [String: Any],
        ] as [String: Any]]
    }

    @Test(arguments: [("/none/C# Work", "/none/C"), ("/none/My%20Files", "/none/My Files"), ("/none/Why?", "/none/Why")])
    func eachFolderHasItsOwnShare(one: String, other: String) {
        let known: [String: CGFloat] = [one: 0.9, other: 0.5]
        #expect(DockWatcher.folderShares(of: [folder(one), folder(other)], known: known) == known)
        #expect(DockWatcher.folderShares(of: [folder(one)], known: known) == [one: 0.9])
    }
}
