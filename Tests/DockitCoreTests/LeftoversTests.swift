import Foundation
import Testing
@testable import DockitCore

@Suite struct LeftoversTests {
    /// A Library folder with what the app leaves in it, and other apps' things beside that.
    private func library() throws -> URL {
        let library = FileManager.default.temporaryDirectory.appending(path: "leftovers-\(UUID().uuidString)/Library")
        let files = FileManager.default
        for folder in ["Preferences", "Caches/local.docksorter.app", "Caches/local.docksorter.app.sparkle", "Caches/com.other.app",
                       "Application Support/Dockit/Backups", "Application Support/Other"] {
            try files.createDirectory(at: library.appending(path: folder), withIntermediateDirectories: true)
        }
        for name in ["local.docksorter.app.plist", "local.docksorter.app.dev.plist", "local.docksorter.group.A1.plist", "com.other.app.plist"] {
            try Data("x".utf8).write(to: library.appending(path: "Preferences/\(name)"))
        }
        try files.createSymbolicLink(
            at: library.appending(path: "Application Support/DockSorter"),
            withDestinationURL: library.appending(path: "Application Support/Dockit")
        )
        return library
    }

    private func folder(in library: URL) -> DataFolder {
        DataFolder(current: library.appending(path: "Application Support/Dockit"), former: library.appending(path: "Application Support/DockSorter"))
    }

    private func names(_ library: URL, _ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: library.appending(path: folder).path)) ?? []).sorted()
    }

    @Test func allOfTheAppIsTakenAwayAndNothingElse() throws {
        let library = try library()
        defer { try? FileManager.default.removeItem(at: library.deletingLastPathComponent()) }
        let leftovers = Leftovers(identifier: "local.docksorter.app", library: library, folder: folder(in: library), keepsData: false)
        #expect(leftovers.identifiers == ["local.docksorter.app"])
        // No identities here: the real preferences and permissions are not to be touched by a test.
        let cleaner = Process()
        cleaner.executableURL = URL(fileURLWithPath: "/bin/sh")
        // A process that is not there, so there is nothing to wait for.
        cleaner.arguments = ["-c", Leftovers.script, "sh", "999999", "--"] + leftovers.files.map(\.path)
        try cleaner.run()
        cleaner.waitUntilExit()
        #expect(cleaner.terminationStatus == 0)
        // The other copy's preferences and other apps' things stay.
        #expect(names(library, "Preferences") == ["com.other.app.plist", "local.docksorter.app.dev.plist"])
        #expect(names(library, "Caches") == ["com.other.app"])
        #expect(names(library, "Application Support") == ["Other"])
    }

    @Test func whatTheTwoCopiesShareStaysWhileTheOtherIsThere() throws {
        let library = try library()
        defer { try? FileManager.default.removeItem(at: library.deletingLastPathComponent()) }
        let leftovers = Leftovers(identifier: "local.docksorter.app.dev", library: library, folder: folder(in: library), keepsData: true)
        let paths = leftovers.files.map { String($0.path.dropFirst(library.standardizedFileURL.path.count + 1)) }
        #expect(paths.contains("Preferences/local.docksorter.app.dev.plist") && paths.contains("Caches/local.docksorter.app.dev"))
        #expect(!paths.contains { $0.hasPrefix("Application Support") || $0.contains("group") || $0.hasSuffix("docksorter.app.plist") })
        #expect(leftovers.arguments(process: 42).prefix(3) == ["42", "local.docksorter.app.dev", "--"])
    }

    @Test func nothingOutsideTheLibraryIsEverRemoved() {
        let library = URL(fileURLWithPath: "/tmp/nowhere/Library")
        let elsewhere = DataFolder(current: URL(fileURLWithPath: "/Users/Shared/Data"), former: URL(fileURLWithPath: "/tmp/nowhere/Library"))
        let leftovers = Leftovers(identifier: "local.docksorter.app", library: library, folder: elsewhere, keepsData: false)
        #expect(leftovers.files.allSatisfy { $0.path.hasPrefix("/tmp/nowhere/Library/") })
        #expect(!leftovers.files.isEmpty)
    }
}
