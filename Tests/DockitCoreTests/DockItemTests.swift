import Foundation
import Testing
@testable import DockitCore

/// An app in the Dock, for tests that are not about how the Dock writes it.
func dockApp(_ id: String?, _ name: String) -> [String: Any] {
    DockItem.app(at: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory), name: name, identifier: id).raw
}

func dockApp(_ id: String) -> [String: Any] { dockApp(id, id) }

/// What a user keeps on the right side of the Dock. Made once, as each new one has another GUID.
nonisolated(unsafe) let downloads = DockItem.folder(at: URL(filePath: "/Users/me/Downloads", directoryHint: .isDirectory), name: "Downloads").raw

/// An item with this address, as the Dock or another tool writes it.
private func item(_ type: String?, at address: String?, _ more: [String: Any] = [:]) -> [String: Any] {
    var data = more
    if let address { data["file-data"] = ["_CFURLString": address, "_CFURLStringType": 15] as [String: Any] }
    var raw: [String: Any] = ["GUID": 7, "tile-data": data]
    raw["tile-type"] = type
    return raw
}

private let mail = "file:///Applications/Mail.app/"

/// What an item of the Dock is taken for.
struct Recognised {
    let raw: [String: Any]
    let kind: DockItem.Kind
    var helper: DockItem.Helper?
    var signature: String?
    /// What the app part of the Dock has there.
    var entry = DockEntry.item(nil)

    static var all: [Recognised] { [
        Recognised(raw: item("file-tile", at: mail, ["bundle-identifier": "a"]), kind: .app, entry: .item(URL(string: mail))),
        Recognised(raw: item("directory-tile", at: mail, ["displayas": 1]), kind: .folder, entry: .item(URL(string: mail))),
        Recognised(raw: item("directory-tile", at: mail, ["displayas": 0]), kind: .stack, entry: .item(URL(string: mail))),
        Recognised(raw: item("directory-tile", at: mail), kind: .stack, entry: .item(URL(string: mail))),
        Recognised(raw: item("url-tile", at: nil), kind: .web),
        Recognised(raw: item("small-spacer-tile", at: nil), kind: .gap(halves: 1), signature: "spacer:small-spacer-tile", entry: .smallSpacer),
        Recognised(raw: item("spacer-tile", at: nil), kind: .gap(halves: 2), signature: "spacer:spacer-tile", entry: .spacer),
        // How wide these are only the Dock knows.
        Recognised(raw: item("flex-spacer-tile", at: nil), kind: .gap(halves: nil), signature: "spacer:flex-spacer-tile"),
        Recognised(raw: item("new-spacer-tile", at: nil), kind: .gap(halves: nil), signature: "spacer:new-spacer-tile"),
        Recognised(raw: item("file-tile", at: nil, ["bundle-identifier": "local.docksorter.divider.thin.2"]), kind: .app,
                   helper: .divider, signature: "spacer:local.docksorter.divider.thin.2"),
        // From an early version.
        Recognised(raw: item("file-tile", at: nil, ["bundle-identifier": "local.docksorter.divider.1"]), kind: .app,
                   helper: .divider, signature: "spacer:local.docksorter.divider.1"),
        Recognised(raw: item("file-tile", at: nil, ["bundle-identifier": "local.docksorter.group.ab"]), kind: .app,
                   helper: .group, signature: "group:local.docksorter.group.ab"),
        // A gap stays as wide as it is, whatever it is called.
        Recognised(raw: item("small-spacer-tile", at: nil, ["bundle-identifier": "local.docksorter.divider.1"]), kind: .gap(halves: 1),
                   helper: .divider, signature: "spacer:local.docksorter.divider.1", entry: .smallSpacer),
        Recognised(raw: item("strange-tile", at: nil), kind: .other),
        Recognised(raw: item(nil, at: nil), kind: .other),
        Recognised(raw: [:], kind: .other),
    ] }
}

@Suite struct DockItemTests {
    @Test(arguments: Recognised.all.indices)
    func whatTheDockWritesIsRecognised(index: Int) {
        let expected = Recognised.all[index]
        let item = DockItem(expected.raw)
        #expect(item.kind == expected.kind && item.helper == expected.helper && item.signature == expected.signature)
        #expect(DockContents(apps: [expected.raw]).entries == [expected.entry])
        // Gaps, dividers and groups are no apps.
        #expect(DockTile.tiles(from: [expected.raw]).isEmpty == (expected.signature != nil))
    }

    @Test(arguments: [
        (mail, "/Applications/Mail.app"), ("file:///Applications/My%20App.app/", "/Applications/My App.app"),
        ("file:///Applications/My App.app/", "/Applications/My App.app"),
        ("file:///Applications/%E5%B7%A5%E4%BD%9C.app/", "/Applications/工作.app"),
        ("file:///Applications/工作.app/", "/Applications/工作.app"),
        ("/Applications/Mail.app/", "/Applications/Mail.app"), ("/Applications/My App.app/", "/Applications/My App.app"),
        ("/Applications/工作.app/", "/Applications/工作.app"), ("/Applications/C# Why?.app/", "/Applications/C# Why?.app"),
        // In a plain path these stand for themselves.
        ("/Applications/My%20App.app/", "/Applications/My%20App.app"), ("//Applications/Mail.app/", "/Applications/Mail.app"),
    ])
    func anAddressIsAPathOrAURL(address: String, path: String) throws {
        let url = try #require(DockItem(item("file-tile", at: address)).address)
        #expect(url.isFileURL && url.standardizedFileURL.path == path)
    }

    @Test func anAddressCanBeOnTheWebOrMissing() {
        let web = DockItem(item("directory-tile", at: "https://example.com/a%20b")).address
        #expect(web == URL(string: "https://example.com/a%20b") && web?.isFileURL == false)
        // The kind makes no difference to where an address and a name are read.
        let link = item("url-tile", at: "https://example.com/a", ["file-label": "Example"])
        let tile = DockTile.tiles(from: [link]).first
        #expect(tile?.url == URL(string: "https://example.com/a") && tile?.label == "Example")
        #expect(DockContents(apps: [link]).entries == [.item(URL(string: "https://example.com/a"))])
        #expect(DockItem(item("file-tile", at: nil)).address == nil && DockItem(item("file-tile", at: "")).address == nil)
    }

    @Test func aNewItemIsReadAsWhatItWasMadeAs() {
        let url = URL(filePath: "/Applications/C# 工作.app", directoryHint: .isDirectory)
        let app = DockItem.app(at: url, name: "Work", identifier: "a")
        #expect(app.kind == .app && app.address == url && app.name == "Work" && app.identifier == "a")
        #expect(DockItem.app(at: url, name: "Work", identifier: nil).identifier == nil)
        let folder = DockItem.folder(at: url, name: "Work")
        #expect(folder.kind == .folder && folder.address == url && folder.name == "Work")
        // With the slash of a folder, also for one that is not there, and otherwise as it was given.
        let bare = URL(filePath: "/none/Work.app", directoryHint: .notDirectory)
        for made in [DockItem.app(at: bare, name: "Work", identifier: nil), .folder(at: bare, name: "Work"), app.moved(to: bare, name: "Work")] {
            #expect(made.address?.absoluteString == "file:///none/Work.app/")
        }
        for string in ["file:///none/A%3B%20%C3%A9.app/", "file:///none/A;%20e%CC%81.app/"] {
            #expect(URL(string: string).flatMap { DockItem.app(at: $0, name: "A", identifier: nil).address?.absoluteString } == string)
        }
        #expect(DockItem.gaps(halves: 5).map(\.kind) == [.gap(halves: 2), .gap(halves: 2), .gap(halves: 1)])
        #expect(DockItem.gaps(halves: 0).isEmpty && DockItem.gaps(halves: -1).isEmpty)
    }

    @Test func aNewItemIsWrittenAsTheDockWritesIt() throws {
        let url = URL(filePath: "/none/My Work.app", directoryHint: .isDirectory)
        let address: [String: Any] = ["_CFURLString": "file:///none/My%20Work.app/", "_CFURLStringType": 15]
        let app: [String: Any] = ["file-label": "Work", "file-type": 41, "file-data": address]
        let expected: [(made: DockItem, type: String, data: [String: Any])] = [
            (.app(at: url, name: "Work", identifier: "a"), "file-tile", app.merging(["bundle-identifier": "a"]) { $1 }),
            (.app(at: url, name: "Work", identifier: nil), "file-tile", app),
            // By name, as a folder, which shows our icon, and opened as a grid.
            (.folder(at: url, name: "Work"), "directory-tile", [
                "arrangement": 1, "displayas": 1, "showas": 2, "preferreditemsize": -1,
                "file-label": "Work", "file-type": 2, "file-data": address,
            ]),
            (DockItem.gaps(halves: 2)[0], "spacer-tile", [:]), (DockItem.gaps(halves: 1)[0], "small-spacer-tile", [:]),
        ]
        for (made, type, data) in expected {
            var raw = made.raw
            // Another one each time, so only its range can be told.
            let number = try #require(raw.removeValue(forKey: "GUID") as? Int)
            #expect((1...Int(UInt32.max)).contains(number))
            #expect(raw as NSDictionary == ["tile-type": type, "tile-data": data] as NSDictionary)
        }
    }

    @Test func anItemKeepsWhatIsNotKnownHere() throws {
        var raw = item("file-tile", at: mail, ["bundle-identifier": "a", "book": Data([1]), "new key": 1])
        raw["another"] = "x"
        #expect(DockItem(raw).raw as NSDictionary == raw as NSDictionary)
        let url = URL(filePath: "/Applications/Post.app", directoryHint: .isDirectory)
        let moved = DockItem(raw).moved(to: url, name: "Post")
        #expect(moved.address == url && moved.name == "Post" && moved.identifier == "a" && moved.kind == .app)
        // Only the bookmark goes, which leads to where it was.
        #expect(moved.raw as NSDictionary == {
            var expected = item("file-tile", at: url.absoluteString, ["bundle-identifier": "a", "file-label": "Post", "new key": 1])
            expected["another"] = "x"
            return expected
        }() as NSDictionary)
    }

    @Test(arguments: ["Work", "My Work", "工作", "C# Why? 100%20"])
    func aFolderWithAPlainPathIsStillOurs(name: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "abcd")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let inside = [item("file-tile", at: "file:///Applications/A.app/", ["bundle-identifier": "a"])]
        try PropertyListSerialization.data(fromPropertyList: inside, format: .binary, options: 0)
            .write(to: home.appending(path: "apps.plist"))
        for address in [home.path + "/" + name + "/", home.appending(path: name, directoryHint: .isDirectory).absoluteString] {
            let dock = DockContents(apps: [], others: [item("directory-tile", at: address)])
            #expect(dock.hasHelpers(folders: root) && dock.foreignOthers(folders: root).isEmpty)
            #expect(dock.signature(folders: root) == ["folder:abcd"])
            #expect(dock.tiles(folders: root).map(\.id) == ["a"])
        }
    }
}
