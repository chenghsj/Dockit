import Foundation
import Testing
@testable import DockitCore

private func app(_ id: String) -> [String: Any] {
    ["tile-type": "file-tile", "tile-data": [
        "file-label": id, "bundle-identifier": id,
        "file-data": ["_CFURLString": "file:///Applications/\(id).app/", "_CFURLStringType": 15],
    ] as [String: Any]]
}

private func tiles(_ ids: String...) -> [DockTile] { DockTile.tiles(from: ids.map(app)) }

@Suite struct DockPlanTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func divider(_ index: Int) -> DockDivider {
        DockDivider(index: index, style: DividerStyle(), before: .other, in: root.appending(path: "Dividers"))
    }

    /// What stands for the helpers in the signature of a Dock, to compare the two.
    private func signature(_ helpers: [DockPlan.Helper]) -> [String] {
        helpers.map {
            switch $0 {
            case .divider(let divider): "spacer:\(divider.bundleIdentifier)"
            case .group(let group): "group:\(group.bundleIdentifier)"
            case .folder(let folder): "folder:\(folder.id)"
            }
        }
    }

    @Test func aDividerAfterTheFinderIsWrittenAndMade() {
        let first = divider(0)
        let plan = DockPlan(sections: [DockSection(gap: .divider(first), tiles: tiles("a"))])
        #expect(plan.signature == ["spacer:\(first.bundleIdentifier)", "app:a"])
        #expect(signature(plan.helpers) == ["spacer:\(first.bundleIdentifier)"])
        #expect(DockLayout.signature(plan.apps) == plan.signature && plan.folders.isEmpty)
    }

    @Test func aSectionWithoutItemsAddsNothing() {
        let plan = DockPlan(sections: [
            DockSection(gap: .divider(divider(0)), tiles: []), DockSection(gap: .none, tiles: tiles("a")),
            DockSection(gap: .divider(divider(2)), tiles: []), DockSection(gap: .small, tiles: tiles("b")),
        ])
        #expect(plan.signature == ["app:a", "spacer:small-spacer-tile", "app:b"])
        #expect(plan.helpers.isEmpty && plan.apps.count == 3)
        let nothing = DockPlan(sections: [DockSection(gap: .divider(divider(0)), tiles: [])], trailingGap: 2)
        #expect(nothing.apps.isEmpty && nothing.helpers.isEmpty && nothing.signature.isEmpty)
    }

    @Test func theDockHasTheSignatureOfThePlanOnceWritten() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let category = DockCategory(id: "c", name: "C", symbol: "star", color: .red)
        let group = DockGroup(name: "G", color: .red, tiles: tiles("b", "c"), in: root)
        let folder = DockFolder(category: category, tiles: tiles("e"), groups: [.init(name: "H", tiles: tiles("f"))], in: root)
        let (first, second) = (divider(0), divider(1))
        let plan = DockPlan(sections: [
            DockSection(gap: .divider(first), items: [.tile(tiles("a")[0]), .group(group)]),
            // The same app a second time, which the Dock allows.
            DockSection(gap: .divider(second), tiles: tiles("d", "a")),
        ], folders: [folder], trailingGap: 3)
        #expect(signature(plan.helpers) == [
            "spacer:\(first.bundleIdentifier)", "spacer:\(second.bundleIdentifier)", "group:\(group.bundleIdentifier)",
            "folder:\(folder.id)",
        ])
        // A folder is known by the record beside it, which is made with it.
        for (url, inside) in [(group.recordURL, group.tiles), (folder.recordURL, folder.allTiles)] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: inside.map(\.raw), format: .binary, options: 0).write(to: url)
        }
        let downloads: [String: Any] = ["tile-type": "directory-tile", "tile-data": [
            "file-label": "Downloads", "file-data": ["_CFURLString": "file:///Users/me/Downloads/", "_CFURLStringType": 15],
        ] as [String: Any]]
        let dock = DockContents(apps: plan.apps, others: plan.folders + [downloads])
        #expect(dock.signature(folders: root) == plan.signature)
        #expect(plan.signature == [
            "spacer:\(first.bundleIdentifier)", "app:a", "group:\(group.bundleIdentifier)", "spacer:\(second.bundleIdentifier)",
            "app:d", "app:a#1", "spacer:spacer-tile", "spacer:small-spacer-tile", "folder:\(folder.id)",
        ])
    }
}
