import Foundation
import Testing
@testable import DockitCore

private func app(_ id: String?, _ label: String) -> [String: Any] {
    var data: [String: Any] = [
        "file-label": label, "book": Data([1, 2, 3]),
        "file-data": ["_CFURLString": "file:///Applications/\(label).app/", "_CFURLStringType": 15],
    ]
    data["bundle-identifier"] = id
    return ["GUID": 7, "tile-type": "file-tile", "tile-data": data]
}

private var spacer: [String: Any] { ["tile-type": "spacer-tile", "tile-data": [String: Any]()] }

private let folder = URL(fileURLWithPath: "/tmp/Divider Folder")
private func divider(_ index: Int) -> DockSection.Gap {
    .divider(DockDivider(index: index, style: DividerStyle(), before: .other, in: folder))
}

@Suite struct LayoutTests {
    @Test func dividersAreSeparateAppsAndAreNotListedAsApps() {
        let tiles = DockTile.tiles(from: [app("a", "A"), app("b", "B"), app("c", "C")])
        let list = DockLayout.compose(tiles.enumerated().map { DockSection(gap: divider($0), tiles: [$1]) })
        #expect(DockLayout.signature(list) == [
            "app:a", "spacer:local.docksorter.divider.thin.1", "app:b", "spacer:local.docksorter.divider.thin.2", "app:c",
        ])
        #expect(DockTile.tiles(from: list).map(\.id) == ["a", "b", "c"])
        let paths = [1, 3].map { list[$0]["tile-data"] as? [String: Any] }.map {
            ($0?["file-data"] as? [String: Any])?["_CFURLString"] as? String
        }
        #expect(paths == [
            "file:///tmp/Divider%20Folder/thin/Divider%201.app/", "file:///tmp/Divider%20Folder/thin/Divider%202.app/",
        ])
    }

    @Test func olderDividersAreStillDividersButNeedReplacing() {
        let list = [app("a", "A"), app("local.docksorter.divider.1", "分隔線"), app("b", "B")]
        #expect(DockTile.tiles(from: list).map(\.id) == ["a", "b"])
        #expect(DockLayout.signature(list) == ["app:a", "spacer:local.docksorter.divider.1", "app:b"])
    }

    @Test func eachDividerLookGetsItsOwnApp() {
        var style = DividerStyle()
        style.tint = .category
        let red = DockCategory(id: "r", name: "R", symbol: "star", color: .red)
        let ids = [red, .other].map { DockDivider(index: 1, style: style, before: $0, in: folder).bundleIdentifier }
        #expect(ids == ["local.docksorter.divider.solid-10-70-60-red.1", "local.docksorter.divider.solid-10-70-60-gray.1"])
        style.tint = .custom("00FF7F")
        style.shape = .dotted
        #expect(DockDivider(index: 2, style: style, before: red, in: folder).bundleIdentifier
            == "local.docksorter.divider.dotted-10-70-60-00FF7F.2")
    }

    @Test func parsingSkipsSpacersAndSeparatesDuplicates() {
        let tiles = DockTile.tiles(from: [app("a", "A"), spacer, app("a", "A"), app(nil, "B")])
        #expect(tiles.map(\.id) == ["a", "a#1", "/Applications/B.app"])
        #expect(tiles.map(\.key) == ["a", "a", "/Applications/B.app"])
    }

    @Test func composePutsSpacersOnlyBetweenNonEmptyGroups() {
        let tiles = DockTile.tiles(from: [app("a", "A"), app("b", "B"), app("c", "C")])
        func order(_ gap: DockSection.Gap) -> [String] {
            let groups = [[], [tiles[2]], [], [tiles[0], tiles[1]], []]
            return DockLayout.signature(DockLayout.compose(groups.map { DockSection(gap: gap, tiles: $0) }))
        }
        #expect(order(.small) == ["app:c", "spacer:small-spacer-tile", "app:a", "app:b"])
        #expect(order(.none) == ["app:c", "app:a", "app:b"])
    }

    @Test func eachSectionHasItsOwnGap() {
        let tiles = DockTile.tiles(from: ["a", "b", "c", "d"].map { app($0, $0) })
        let gaps: [DockSection.Gap] = [.regular, .none, divider(2), .small]
        #expect(DockLayout.signature(DockLayout.compose(zip(gaps, tiles).map { DockSection(gap: $0, tiles: [$1]) }))
            == ["app:a", "app:b", "spacer:local.docksorter.divider.thin.2", "app:c", "spacer:small-spacer-tile", "app:d"])
    }

    @Test func wideGapsAreSeveralSideBySide() {
        let tiles = DockTile.tiles(from: ["a", "b", "c"].map { app($0, $0) })
        let gaps: [DockSection.Gap] = [.none, .blank(halves: 3), .blank(halves: 2)]
        let apps = DockLayout.compose(zip(gaps, tiles).map { DockSection(gap: $0, tiles: [$1]) }, trailingGap: 3)
        #expect(DockLayout.signature(apps) == [
            "app:a", "spacer:spacer-tile", "spacer:small-spacer-tile", "app:b", "spacer:spacer-tile", "app:c",
            "spacer:spacer-tile", "spacer:small-spacer-tile",
        ])
        #expect([Separator.small, .regular, .large].map(\.halves) == [1, 2, 3])
        // After the Finder there is a gap only where one is asked for, and it sets nothing apart.
        let led = DockLayout.compose([DockSection(gap: .blank(halves: 3), tiles: tiles)], leads: true)
        #expect(DockLayout.signature(led) == ["spacer:spacer-tile", "spacer:small-spacer-tile", "app:a", "app:b", "app:c"])
        #expect(DockContents(apps: led).sections(folders: URL(fileURLWithPath: "/none")) == [["a", "b", "c"]])
        // They set apart no more than one gap does, and the last one still closes nothing.
        #expect(DockContents(apps: apps).sections(folders: URL(fileURLWithPath: "/none")) == [["a"], ["b"], ["c"]])
        #expect(DockContents(apps: apps).entries.last?.isGap == true)
        #expect(DockLayout.compose([DockSection(gap: .small, tiles: tiles)], trailingGap: 0).count == 3)
    }

    @Test func composeKeepsOriginalTileData() {
        let original = app("a", "A")
        let result = DockLayout.compose([DockSection(gap: .regular, tiles: DockTile.tiles(from: [original]))])
        #expect(result.count == 1)
        #expect(result[0] as NSDictionary == original as NSDictionary)
    }
}

@Suite struct CategorizerTests {
    @Test(arguments: [
        ("com.anthropic.claudefordesktop", "Claude", "developer-tools", false, "ai"),
        ("com.apple.mail", "郵件", "productivity", false, "communication"),
        ("com.apple.Terminal", "終端機", "utilities", false, "development"),
        ("org.mozilla.firefox", "Firefox", "productivity", true, "browser"),
        ("com.t3tools.t3code", "T3 Code", "developer-tools", true, "development"),
        ("local.cheng.fubon-trading-launcher", "Fubon Trading", nil, false, "finance"),
        ("x.chess", "Chess", "board-games", false, "entertainment"),
        ("x.notes", "Notes", "productivity", false, "productivity"),
        ("x.unknown", "Maintainer", nil, false, "other"),
    ] as [(String, String, String?, Bool, String)])
    func picksCategory(id: String, name: String, declared: String?, browser: Bool, expected: String) {
        let facts = AppFacts(
            bundleIdentifier: id, name: name,
            declaredCategory: declared.map { "public.app-category.\($0)" }, isBrowser: browser
        )
        #expect(Categorizer.category(for: facts) == expected)
    }

    @Test func manualChoiceWinsAndMissingCategoryFallsBack() {
        let tile = DockTile.tiles(from: [app("com.anthropic.x", "X")])[0]
        var settings = SorterSettings()
        settings.assignments["com.anthropic.x"] = "finance"
        #expect(settings.categoryID(for: tile) == "finance")
        settings.categories.removeAll { $0.id == "finance" }
        #expect(settings.categoryID(for: tile) == "ai")
        settings.categories.removeAll { $0.id == "ai" }
        #expect(settings.categoryID(for: tile) == "other")
    }
}

private var downloads: [String: Any] {
    ["tile-type": "directory-tile", "tile-data": [
        "file-label": "Downloads", "file-data": ["_CFURLString": "file:///Users/me/Downloads/", "_CFURLStringType": 15],
    ] as [String: Any]]
}

@Suite struct FolderTests {
    @Test func pathDependsOnContents() {
        let tiles = DockTile.tiles(from: [app("a", "A"), app("b", "B")])
        var category = DockCategory(id: "x", name: "A/V: 影音", symbol: "film", color: .red)
        let first = DockFolder(category: category, tiles: tiles, in: folder)
        #expect(first.url.lastPathComponent == "A-V- 影音")
        #expect(first.id == DockFolder(category: category, tiles: tiles, in: folder).id)
        #expect(first.id != DockFolder(category: category, tiles: tiles.reversed(), in: folder).id)
        let grouped = DockFolder(category: category, tiles: [tiles[0]], groups: [.init(name: "G", tiles: [tiles[1]])], in: folder)
        #expect(first.id != grouped.id)
        #expect(grouped.allTiles.map(\.id) == ["a", "b"])
        category.name = "影音"
        #expect(first.id != DockFolder(category: category, tiles: tiles, in: folder).id)
    }

    @Test func otherFoldersAreLeftAlone() {
        let contents = DockContents(apps: [app("a", "A")], others: [downloads])
        #expect(contents.foreignOthers(folders: folder).count == 1)
        #expect(contents.signature(folders: folder) == ["app:a"])
    }
}

@Suite struct PersistenceTests {
    @Test func readsSettingsAndBackupsFromEarlierVersions() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let backups = directory.appending(path: "Backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        try Data(#"{"spacer":"small","assignments":{"a":"ai"},"categories":[{"id":"ai","name":"AI","symbol":"star","color":"red"}]}"#.utf8)
            .write(to: directory.appending(path: "settings.json"))
        try PropertyListSerialization.data(fromPropertyList: [app("a", "A")], format: .binary, options: 0)
            .write(to: backups.appending(path: "1000.000.plist"))
        let storage = Storage(directory: directory)
        #expect(storage.loadSettings().assignments == ["a": "ai"])
        #expect(storage.loadSettings().categories.map(\.id) == ["ai", "other"])
        let old = try storage.load(#require(storage.backups().first))
        #expect(old.apps.count == 1 && old.others == nil)
    }

    @Test func preferencesRoundTripInScratchDomain() throws {
        let domain = "local.docksorter.tests.\(UUID().uuidString)"
        defer { deleteDomain(domain) }
        let preferences = DockPreferences(domain: domain)
        #expect(throws: DockError.self) { try preferences.read() }
        let list = [app("a", "A"), spacer, app("b", "B")]
        try preferences.write(DockContents(apps: list, others: [downloads]))
        #expect(try preferences.read().apps as NSArray == list as NSArray)
        #expect(try preferences.read().others as NSArray == [downloads] as NSArray)
    }

    @Test func backupsKeepTheNewestTwentyAndRestoreExactly() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        for index in 0..<23 {
            try storage.backUp(DockContents(apps: [app("\(index)", "A")], others: [downloads]), date: Date(timeIntervalSince1970: Double(1000 + index)))
        }
        let backups = storage.backups()
        #expect(backups.count == 20)
        #expect(try storage.load(backups[0]).apps as NSArray == [app("22", "A")] as NSArray)
    }

    @Test func originalOutlivesOtherBackups() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        #expect(storage.original == nil)
        for index in 0..<25 {
            try storage.backUp(DockContents(apps: [app("\(index)", "A")], others: [downloads]), date: Date(timeIntervalSince1970: Double(1000 + index)))
        }
        #expect(try storage.load(#require(storage.original)).apps as NSArray == [app("0", "A")] as NSArray)

        // Coming from a version that kept no original, the oldest backup takes its place.
        try FileManager.default.removeItem(at: directory.appending(path: "original.plist"))
        storage.adoptOriginal()
        #expect(try storage.load(#require(storage.original)).apps as NSArray == [app("5", "A")] as NSArray)
    }

    @Test func settingsRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        #expect(storage.loadSettings() == SorterSettings())
        var settings = SorterSettings()
        settings.assignments = ["a": "ai"]
        settings.spacer = .regular
        settings.groups = [AppGroup(name: "G", category: "ai")]
        settings.grouped = ["a": settings.groups[0].id]
        settings.separators = ["ai": .none]
        settings.splitsDock = true
        settings.blockSpacer = .large
        settings.blockSeparators = ["ai": .divider, SorterSettings.afterFinder: .small]
        settings.blockPadding = 0.3
        settings.blockCorner = 0.45
        try storage.save(settings)
        #expect(storage.loadSettings() == settings)
        // Going back to an earlier arrangement leaves what does not wait for "apply" as it is.
        // The Dock's gaps depend on whether it is in blocks and how far they are apart, so those do wait.
        let kept = SorterSettings().keepingPreferences(of: settings)
        #expect(kept.blockPadding == 0.3 && kept.blockCorner == 0.45)
        #expect(!kept.splitsDock && kept.blockSpacer == .small)
    }

    @Test func separatorsHaveAWidthAndAPlaceForTheirLine() throws {
        // What a kind has no choice in is as it has to be.
        #expect(Separator(.gap, halves: 9).halves == 6 && Separator(.gap, halves: 0).halves == 1)
        #expect(Separator(.divider, halves: 5, position: 0.2) == .divider && Separator.divider.halves == 2)
        #expect(Separator(.none, halves: 3) == .none && Separator.none.halves == 0)
        #expect(Separator(.line, halves: 3, position: 1.4).position == 1 && Separator(.gap, position: 0.1).position == 0.5)
        #expect(Separator(.line, halves: 2).isGap && Separator.small.isGap && !Separator.divider.isGap && !Separator.none.isGap)

        var settings = SorterSettings()
        settings.spacer = Separator(.line, halves: 3, position: 0.25)
        settings.separators = ["ai": Separator(.gap, halves: 5), "browser": .divider]
        settings.blockSpacer = Separator(.gap, halves: 4)
        settings.blockSeparators = [SorterSettings.afterFinder: Separator(.gap, halves: 2)]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(SorterSettings.self, from: data) == settings)

        // Earlier versions read the same file and know six words. They find the closest of those.
        let written = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(written["spacer"] as? String == "line" && written["blockSpacer"] as? String == "large")
        #expect(written["separators"] as? [String: String] == ["ai": "large", "browser": "divider"])
        #expect(written["blockSeparators"] as? [String: String] == [SorterSettings.afterFinder: "regular"])
        // What an earlier version then saves has only those words, and is read as it says.
        let earlier = written.filter { !$0.key.hasSuffix("Now") }
        let read = try JSONDecoder().decode(SorterSettings.self, from: JSONSerialization.data(withJSONObject: earlier))
        #expect(read.spacer == .line && read.separators == ["ai": .large, "browser": .divider])
        #expect(read.blockSpacer == .large && read.blockSeparators == [SorterSettings.afterFinder: .regular])
        // A word that is none of the six is no setting.
        #expect(throws: (any Error).self) { try JSONDecoder().decode(SorterSettings.self, from: Data(#"{"spacer": "huge"}"#.utf8)) }
    }

    @Test func aDockInBlocksKeepsItsLookFromEarlierSettings() throws {
        // All its gaps were as wide as one setting said, thin lines too. Lines that are apps and places
        // with nothing stayed as they were.
        let earlier = """
            {"spacer": "line", "separators": {"ai": "small", "browser": "divider", "development": "none"},
             "splitsDock": true, "blockDistance": "medium"}
            """
        let settings = try JSONDecoder().decode(SorterSettings.self, from: Data(earlier.utf8))
        #expect(settings.blockSpacer == .regular)
        #expect(settings.blockSeparators == ["ai": .regular, "browser": .divider, "development": .none])
        // A Dock in one piece has what it had.
        #expect(settings.spacer == .line && settings.separators["ai"] == .small)
        #expect(settings.currentSpacer == .regular && settings.currentSeparators["ai"] == .regular)
        // Once saved, the two are apart for good.
        var changed = settings
        changed.currentSpacer = .large
        let saved = try JSONDecoder().decode(SorterSettings.self, from: JSONEncoder().encode(changed))
        #expect(saved == changed && saved.spacer == .line && saved.blockSpacer == .large)
        // Without the setting, the gaps were small.
        let plain = try JSONDecoder().decode(SorterSettings.self, from: Data(#"{"spacer": "regular"}"#.utf8))
        #expect(plain.blockSpacer == .small && plain.blockSeparators.isEmpty)
    }
}

/// cfprefsd leaves an empty file behind when a domain is deleted, so remove that too.
private func deleteDomain(_ domain: String) {
    let process = try? Process.run(URL(fileURLWithPath: "/usr/bin/defaults"), arguments: ["delete", domain])
    process?.waitUntilExit()
    try? FileManager.default.removeItem(at: .libraryDirectory.appending(path: "Preferences/\(domain).plist"))
}

@Suite struct RepeatedAppTests {
    @Test func anAppInTheDockTwiceCountsOnce() {
        func app(_ id: String) -> [String: Any] {
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": id, "file-label": id,
                                                     "file-data": ["_CFURLString": "file:///Applications/\(id).app/", "_CFURLStringType": 15]]]
        }
        let contents = DockContents(apps: [app("a"), app("b"), app("a")], others: [])
        #expect(contents.tiles(folders: URL(fileURLWithPath: "/tmp/none")).map(\.id) == ["a", "b"])
    }
}

@Suite struct UnusedFilesTests {
    @Test func onlyWhatNeitherTheDockNorABackupRefersToIsUnused() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        func make(_ path: String) throws -> URL {
            let url = directory.appending(path: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(count: 5000).write(to: url.appending(path: "program"))
            return url
        }
        func tile(_ url: URL) -> [String: Any] {
            ["tile-type": "file-tile", "tile-data": ["file-data": ["_CFURLString": url.absoluteString]]]
        }
        let inDock = try make("Folders/aaaa/Group.app")
        let inBackup = try make("Folders/bbbb/工作 區.app")
        let folder = try make("Folders/cccc/Folder")
        let old = try make("Folders/dddd/Old.app")
        let divider = try make("Dividers/thin/Divider 1.app")
        let oldDivider = try make("Dividers/thin/Divider 2.app")
        let earlyDivider = try make("Dividers/Divider 3.app")
        try storage.backUp(DockContents(apps: [tile(inBackup), tile(divider)], others: [tile(folder)]))

        let dock = DockContents(apps: [tile(inDock), app("a", "A")], others: [downloads])
        let unused = storage.unusedFiles(dock: dock)
        let names = Set(unused.urls.map(\.lastPathComponent))
        #expect(names == ["dddd", "Divider 2.app", "Divider 3.app"])
        #expect(unused.size >= 15000)

        #expect(storage.remove(unused) == 0)
        let files = FileManager.default
        #expect(!files.fileExists(atPath: old.path) && !files.fileExists(atPath: oldDivider.path)
            && !files.fileExists(atPath: earlyDivider.path))
        #expect(files.fileExists(atPath: inDock.path) && files.fileExists(atPath: inBackup.path)
            && files.fileExists(atPath: folder.path) && files.fileExists(atPath: divider.path))
        #expect(storage.unusedFiles(dock: dock).isEmpty)
    }

    @Test func nothingIsUnusedWhileABackupCannotBeRead() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = Storage(directory: directory)
        try FileManager.default.createDirectory(at: directory.appending(path: "Folders/dddd"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appending(path: "Backups"), withIntermediateDirectories: true)
        try Data("not a list".utf8).write(to: directory.appending(path: "Backups/1000.000.plist"))
        #expect(storage.unusedFiles(dock: DockContents(apps: [])).isEmpty)
    }
}

@Suite struct DataFolderTests {
    @Test func theAppTakesItsCurrentName() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let former = root.appending(path: "DockSorter.app", directoryHint: .isDirectory)
        let current = root.appending(path: "Dockit.app", directoryHint: .isDirectory)
        try files.createDirectory(at: former, withIntermediateDirectories: true)
        func item(_ identifier: String) -> [String: Any] {
            ["tile-data": [
                "bundle-identifier": identifier, "file-label": "DockSorter", "book": Data([1]),
                "file-data": ["_CFURLString": former.absoluteString, "_CFURLStringType": 15] as [String: Any],
            ] as [String: Any]]
        }
        let own = item("local.docksorter.app"), other = item("other")
        #expect(FormerName.updated([own]) as NSArray == [own] as NSArray)

        #expect(FormerName.rename(former)?.path == current.path)
        #expect(files.fileExists(atPath: current.path) && !files.fileExists(atPath: former.path))
        let updated = FormerName.updated([own, other])
        let data = try #require(updated[0]["tile-data"] as? [String: Any])
        #expect((data["file-data"] as? [String: Any])?["_CFURLString"] as? String == current.absoluteString)
        #expect(data["file-label"] as? String == "Dockit")
        #expect(data["book"] == nil)
        #expect(updated[1] as NSDictionary == other as NSDictionary)

        #expect(FormerName.rename(current) == nil)
        // Another copy that has the name already is not touched.
        try files.createDirectory(at: former, withIntermediateDirectories: true)
        #expect(FormerName.rename(former) == nil)
        #expect(files.fileExists(atPath: former.path))
    }

    @Test func theFormerFolderMovesAndItsPathsStillWork() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let folder = DataFolder(current: root.appending(path: "New Name"), former: root.appending(path: "Old Name"))
        let app = folder.former.appending(path: "Folders/Work.app")
        try files.createDirectory(at: app, withIntermediateDirectories: true)
        #expect(!folder.isAdopted)
        folder.adopt()
        #expect(folder.isAdopted)
        #expect(files.fileExists(atPath: folder.current.appending(path: "Folders/Work.app").path))
        // The Dock still has the former path, which leads to the same app.
        #expect(files.fileExists(atPath: app.path))
        folder.adopt()
        #expect(try files.destinationOfSymbolicLink(atPath: folder.former.path) == folder.current.path)

        let tile: [String: Any] = ["tile-data": [
            "file-data": ["_CFURLString": app.absoluteString, "_CFURLStringType": 15],
            "path": app.path, "label": "Old Name", "book": Data([1]),
        ] as [String: Any]]
        let data = try #require((folder.updated([tile]) as? [[String: Any]])?.first?["tile-data"] as? [String: Any])
        let string = try #require((data["file-data"] as? [String: Any])?["_CFURLString"] as? String)
        #expect(URL(string: string)?.standardizedFileURL.path == folder.current.appending(path: "Folders/Work.app").path)
        #expect(data["path"] as? String == folder.current.appending(path: "Folders/Work.app").path)
        #expect(data["label"] as? String == "Old Name" && data["book"] as? Data == Data([1]))
        #expect(folder.updated("/Applications/Old Name.app") == "/Applications/Old Name.app")
    }
}

@Suite struct DockSlideTests {
    @Test func theDockSlidesInAsItWasMeasured() {
        // With the setting the Dock comes with, the slide takes a fifth of a second, a moment after the Dock is there.
        let setting = DockTiming.systemDuration
        func away(_ time: TimeInterval) -> Double { DockSlide.away(arrivingFor: time, duration: setting) }
        #expect(away(0) == 1 && away(DockSlide.delay) == 1)
        #expect(away(DockSlide.delay + 0.2) == 0 && away(1) == 0)
        // Heights of the bar, of 79 points, in the pictures after it set off, 60 a second.
        let measured: [(frame: Double, height: Double)] = [(1.4, 5), (2.4, 13), (3.4, 22), (5.4, 37), (6.4, 47), (7.4, 56), (8.4, 64), (9.4, 71), (11.4, 78)]
        for (frame, height) in measured {
            #expect(abs((1 - away(DockSlide.delay + frame / 60)) * 79 - height) < 3)
        }
        // Never back the way it came.
        let steps = (0...60).map { away(Double($0) / 240) }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 >= $1 })
        // A longer setting is a longer slide, and none at all is no slide.
        #expect(DockSlide.away(arrivingFor: 0.2, duration: 1) > 0.4 && DockSlide.away(arrivingFor: 0, duration: 0) == 0)
    }

    @Test func theDockLeavesAsItCameTheOtherWayRound() {
        let setting = DockTiming.systemDuration
        func gone(_ time: TimeInterval) -> Double { DockSlide.away(leavingFor: time, duration: setting) }
        #expect(gone(0) == 0 && gone(DockSlide.delay + 0.2) == 1 && gone(1) == 1)
        for time in stride(from: 0.0, through: 0.2, by: 0.02) {
            let coming = DockSlide.away(arrivingFor: DockSlide.delay + 0.2 - time, duration: setting)
            #expect(abs(gone(DockSlide.delay + time) - coming) < 0.0001)
        }
        // It sets off slowly: after a third of the time it has gone less than a third of the way.
        #expect(gone(DockSlide.delay + 0.2 / 3) < 0.3)
        #expect(DockSlide.away(leavingFor: 0, duration: 0) == 1)
    }
}

@Suite struct AppIdentityTests {
    @Test func theReleasedAppAndADevelopmentCopyAreEachOthersOther() {
        #expect(AppIdentity.other(than: AppIdentity.released) == AppIdentity.development)
        #expect(AppIdentity.other(than: AppIdentity.development) == AppIdentity.released)
        #expect(AppIdentity.other(than: "local.docksorter.group.1") == nil)
    }

    @Test func aDevelopmentCopyTakesOverAllButWhatIsAboutUpdates() {
        let kept = AppIdentity.inherited(["showsMenuBarIcon": false, "SULastCheckTime": Date(), "SUHasLaunchedBefore": true])
        #expect(kept.keys.sorted() == ["showsMenuBarIcon"])
    }
}
