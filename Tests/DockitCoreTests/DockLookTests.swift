import Foundation
import Testing
@testable import DockitCore

@Suite struct DockLookTests {
    /// Every setting other than it is to begin with. All but the two for the running apps are as version 0.3.3 wrote
    /// them, and what those come to is there under the names of that version too.
    private let released = """
        {"assignments": {"k": "a"},
         "blockCorner": 0.4,
         "blockPadding": 0.6,
         "blockRunning": "overall",
         "blockSeparators": {"@finder": "divider", "@running": "small"},
         "blockSeparatorsNow": {"@finder": {"halves": 2, "kind": "divider", "position": 0.5},
                                "@running": {"halves": 1, "kind": "gap", "position": 0.5}},
         "blockSpacer": "large",
         "blockSpacerNow": {"halves": 4, "kind": "gap", "position": 0.5},
         "categories": [{"color": "red", "id": "a", "name": "A", "symbol": "star"}, {"color": "gray", "id": "other", "name": "其他", "symbol": "square.grid.2x2"}],
         "collapsed": ["a"],
         "dividerStyle": {"length": 0.7, "opacity": 0.35, "shape": "solid", "thickness": 1, "tint": {"custom": {"_0": "445566"}}},
         "dockColor": "112233",
         "dockOpacity": 0.7,
         "grouped": {"k": "g"},
         "groups": [{"category": "a", "id": "g", "name": "G"}],
         "indicator": {"isOwn": true, "length": 0.4, "opacity": 1, "shape": "bar", "size": 6, "tint": {"white": {}}},
         "leavesDockPlain": false,
         "running": "line",
         "separatesRunning": true,
         "separators": {"@running": "line", "a": "large"},
         "separatorsNow": {"@running": {"halves": 1, "kind": "line", "position": 0.5}, "a": {"halves": 3, "kind": "gap", "position": 0.5}},
         "spacer": "line",
         "spacerNow": {"halves": 5, "kind": "line", "position": 0.25},
         "splitsDock": true}
        """

    @Test func theFileIsAsTheReleasedVersionHasIt() throws {
        let settings = try JSONDecoder().decode(SorterSettings.self, from: Data(released.utf8))
        #expect(settings.blockPadding == 0.6 && settings.dockColor == "112233" && settings.indicator.isOwn)
        #expect(settings.spacer == Separator(.line, halves: 5, position: 0.25) && settings.blockSpacer.halves == 4)
        #expect(settings.running == .line && settings.blockRunning == .overall && settings.runningSeparator.halves == 4)
        #expect(settings.separators.keys.sorted() == ["a"] && settings.blockSeparators.keys.sorted() == ["@finder"])
        #expect(settings.look.changes(from: DockLook()) == [.separators, .lines, .blocks, .blockShape, .colour, .marks])
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? NSDictionary
        #expect(try written == JSONSerialization.jsonObject(with: Data(released.utf8)) as? NSDictionary)
    }

    @Test func aColourThatIsNotSetIsNotInTheFile() throws {
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SorterSettings())) as? [String: Any]
        #expect(written?["dockOpacity"] != nil && written?.keys.contains("dockColor") == false)
    }

    /// Left out of the table, a setting would be lost on saving and never wait for "apply", with nothing to say so.
    @Test func everySettingIsInTheTable() throws {
        let look = try JSONDecoder().decode(SorterSettings.self, from: Data(released.utf8)).look
        let standard = Dictionary(uniqueKeysWithValues: Mirror(reflecting: DockLook()).children.map { ($0.label, "\($0.value)") })
        for (label, value) in Mirror(reflecting: look).children {
            #expect(standard[label] != "\(value)", "\(label ?? "") is not in the file above, so this test says nothing about it")
        }
        #expect(DockLook.settings.count == standard.count)
    }

    @Test func anEarlierArrangementLeavesWhatIsNoPartOfItAlone() throws {
        let current = try JSONDecoder().decode(SorterSettings.self, from: Data(released.utf8))
        let kept = SorterSettings().keepingPreferences(of: current)
        #expect(!kept.leavesDockPlain && kept.look.changes(from: current.look) == [.separators, .lines, .blocks, .marks])
        #expect(kept.indicator == IndicatorStyle().keepingLook(of: current.indicator), "Who marks open apps goes with the arrangement")
    }
}
