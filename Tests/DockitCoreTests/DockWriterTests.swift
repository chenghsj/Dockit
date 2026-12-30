import Foundation
import Testing
@testable import DockitCore

/// Stands in for the Dock and its preferences, and can fail in the ways the real one does.
private final class DockStandIn: DockStore {
    var contents: DockContents
    var steps: [String] = []
    var failsToWrite = false
    /// Whether it writes back what it had when it is restarted, as the Dock does at times.
    var forgets = false
    private var before: DockContents?

    init(_ contents: DockContents) { self.contents = contents }

    func read() throws -> DockContents {
        steps.append("read")
        return contents
    }

    func write(_ contents: DockContents) throws {
        steps.append("write")
        if failsToWrite { throw DockError.writeFailed }
        before = self.contents
        self.contents = contents
    }

    func restartDock() throws {
        steps.append("restart")
        if forgets, let before { contents = before }
    }
}

@MainActor @Suite final class DockWriterTests {
    private let directory: URL
    private let storage: Storage
    private let dock = DockStandIn(DockContents(apps: ["a", "b"].map { dockApp($0) }, others: [downloads], timing: DockTiming()))
    private let writer: DockWriter
    /// The Dock as it is at first.
    private let known = ["app:a", "app:b"]
    private let plan = DockPlan(sections: ["b", "a"].map { DockSection(gap: .small, tiles: DockTile.tiles(from: [dockApp($0)])) })
    /// What an earlier "apply" left behind, to see whether it is replaced.
    private let earlier = ["app:earlier"]

    init() throws {
        let dock = dock
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        storage = Storage(directory: directory)
        writer = DockWriter(store: dock, storage: storage) { dock.steps.append("wait \($0)") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try PropertyListEncoder().encode(earlier).write(to: directory.appending(path: "applied.plist"))
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    /// Read as earlier versions do: people have these files.
    private var applied: [String]? {
        get throws {
            try PropertyListDecoder().decode([String].self, from: Data(contentsOf: directory.appending(path: "applied.plist")))
        }
    }
    private var plain: [String: Any]? {
        (try? Data(contentsOf: directory.appending(path: "plain-dock.plist"))).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
    }
    private var signature: [String] { dock.contents.signature(folders: storage.folderDirectory) }
    private var checked: [String] { ["read", "write", "restart", "wait \(Duration.seconds(1.5))", "read"] }

    /// Makes the Dock one that was arranged here, with a gap to take out.
    private func arrange() async -> [String] {
        #expect(await writer.apply(plan, over: known, settings: nil, backsUp: false) == .success)
        dock.steps = []
        return signature
    }

    // MARK: Apply

    @Test func applyingBacksUpWritesAndRemembersTheArrangement() async throws {
        var settings = SorterSettings()
        settings.spacer = .large
        var timing = DockTiming()
        timing.hides = true
        #expect(await writer.apply(plan, timing: timing, over: known, settings: settings) == .success)
        #expect(dock.steps == checked)
        #expect(signature == plan.signature && dock.contents.timing == timing)
        #expect(dock.contents.others as NSArray == [downloads] as NSArray, "What its user keeps there stays")

        #expect(storage.backups().count == 1)
        let backup = try storage.load(#require(storage.backups().first))
        #expect(DockLayout.signature(backup.apps) == known && backup.settings == settings && backup.timing == DockTiming())
        #expect(try applied == plan.signature && plain == nil)
    }

    @Test func applyingWithoutABackupMakesNone() async throws {
        #expect(await writer.apply(plan, over: known, settings: nil, backsUp: false) == .success)
        #expect(storage.backups().isEmpty && storage.original == nil)
        #expect(try applied == plan.signature)
    }

    @Test func aDockThatChangedMeanwhileIsLeftAlone() async throws {
        dock.contents.apps.append(dockApp("c"))
        #expect(await writer.apply(plan, over: known, settings: nil) == .failure(.changedMeanwhile))
        #expect(dock.steps == ["read"] && signature == ["app:a", "app:b", "app:c"])
        #expect(storage.backups().isEmpty)
        #expect(try applied == earlier && plain == nil)
    }

    @Test func aDockThatDoesNotKeepTheArrangementIsNoticed() async throws {
        dock.forgets = true
        #expect(await writer.apply(plan, over: known, settings: nil) == .failure(.notKept))
        #expect(dock.steps == checked && signature == known)
        #expect(storage.backups().count == 1, "To go back to")
        #expect(try applied == earlier && plain == nil)
    }

    @Test func aWriteThatFailsStopsThere() async throws {
        dock.failsToWrite = true
        #expect(await writer.apply(plan, over: known, settings: nil) == .failure(.writeFailed))
        #expect(dock.steps == ["read", "write"] && signature == known)
        #expect(storage.backups().count == 1, "Made before writing")
        #expect(try applied == earlier && plain == nil)
    }

    @Test func nothingIsWrittenWithoutTheBackup() async throws {
        // A file where the folder for backups goes.
        try Data().write(to: directory.appending(path: "Backups"))
        guard case .failure(.other(let description)) = await writer.apply(plan, over: known, settings: nil) else {
            Issue.record("It should say what the system says")
            return
        }
        #expect(!description.isEmpty && DockError.other(description).localizedDescription == description)
        #expect(dock.steps == ["read"] && signature == known)
        #expect(try applied == earlier)
    }

    // MARK: Restore

    @Test func restoringBacksUpButIsNoArrangement() async throws {
        let outcome = await writer.restore(apps: [dockApp("b")], others: [], timing: nil, over: known, settings: nil)
        #expect(outcome == .success && dock.steps == checked)
        #expect(signature == ["app:b"] && dock.contents.others.isEmpty)
        #expect(storage.backups().count == 1)
        #expect(try applied == earlier)
        // An early backup, without the right side.
        dock.contents.others = [downloads]
        #expect(await writer.restore(apps: [dockApp("a")], others: nil, timing: nil, over: ["app:b"], settings: nil) == .success)
        #expect(signature == ["app:a"] && dock.contents.others.count == 1)
        #expect(try applied == earlier)
    }

    @Test func restoringAnArrangementMakesItThisAppsAgain() async throws {
        // Gaps only, so nothing in the Dock says whose they are.
        let apps = [dockApp("b"), DockItem.gaps(halves: 1)[0].raw, dockApp("a")]
        let outcome = await writer.restore(apps: apps, others: [], timing: nil, over: known, settings: nil, isArrangement: true)
        #expect(outcome == .success)
        #expect(try applied == signature)
        #expect(await writer.makePlain(over: signature) == .success)
        #expect(signature == ["app:b", "app:a"])
    }

    @Test func aRestoredDockThatWasNeverArrangedIsNotMadePlain() async throws {
        let apps = [dockApp("b"), DockItem.gaps(halves: 1)[0].raw, dockApp("a")]
        #expect(await writer.restore(apps: apps, others: [], timing: nil, over: known, settings: nil) == .success)
        let restored = signature
        #expect(await writer.makePlain(over: restored) == nil)
        #expect(signature == restored && plain == nil)
    }

    // MARK: Plain, and arranged again

    @Test func aDockMadePlainCanBeArrangedAgain() async throws {
        let arranged = await arrange()
        #expect(await writer.makePlain(over: arranged) == .success)
        // It does not wait for the Dock.
        #expect(dock.steps == ["read", "read", "write", "restart"])
        #expect(signature == ["app:b", "app:a"] && storage.backups().isEmpty)
        #expect(plain?["plain"] as? [String] == signature && writer.hasPlainRecord)
        #expect((plain?["apps"] as? [[String: Any]]).map(DockLayout.signature) == arranged)
        #expect((plain?["others"] as? [[String: Any]])?.count == 1)
        #expect(try applied == arranged)

        let before = try #require(writer.beforePlain)
        dock.steps = []
        try PropertyListEncoder().encode(earlier).write(to: directory.appending(path: "applied.plist"))
        #expect(await writer.arrangeAgain(before, over: signature) == .success)
        #expect(dock.steps == checked && signature == arranged && storage.backups().isEmpty)
        #expect(try applied == arranged)
        #expect(writer.hasPlainRecord, "Until it is no longer wanted")
        writer.forgetPlain()
        #expect(!writer.hasPlainRecord && writer.beforePlain == nil)
    }

    @Test func aDockThatIsNotArrangedAgainCanBeLater() async throws {
        let arranged = await arrange()
        #expect(await writer.makePlain(over: arranged) == .success)
        try PropertyListEncoder().encode(earlier).write(to: directory.appending(path: "applied.plist"))
        let before = try #require(writer.beforePlain)
        dock.forgets = true
        #expect(await writer.arrangeAgain(before, over: signature) == .failure(.notKept))
        #expect(try applied == earlier && writer.hasPlainRecord)
    }

    @Test func aDockThatCouldNotBeMadePlainLeavesNoRecordOfIt() async throws {
        let arranged = await arrange()
        dock.failsToWrite = true
        #expect(await writer.makePlain(over: arranged) == .failure(.writeFailed))
        #expect(plain == nil && signature == arranged)
        dock.failsToWrite = false
        #expect(await writer.makePlain(over: known) == .failure(.changedMeanwhile))
        #expect(plain == nil && signature == arranged)
        #expect(try applied == arranged)
    }

    @Test func aDockThatWasNeverArrangedIsNotMadePlain() async throws {
        // A gap that its user put there.
        dock.contents.apps.insert(DockItem.gaps(halves: 1)[0].raw, at: 1)
        #expect(await writer.makePlain(over: signature) == nil)
        #expect(dock.steps == ["read"] && plain == nil)
        // Arranged here, but with nothing to take out.
        dock.contents.apps.remove(at: 1)
        try PropertyListEncoder().encode(known).write(to: directory.appending(path: "applied.plist"))
        #expect(await writer.makePlain(over: known) == nil)
        #expect(plain == nil && !dock.steps.contains("write"))
    }
}
