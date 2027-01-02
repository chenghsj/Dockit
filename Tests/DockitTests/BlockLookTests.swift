import DockitCore
import Foundation
import Testing
@testable import Dockit

@MainActor @Suite struct BlockLookTests {
    private let mail = URL(fileURLWithPath: "/Applications/Mail.app")
    private let gaps = ["app:a", "spacer:small-spacer-tile", "app:b"]

    private func look(
        splits: Bool = true, isAllowed: Bool = true, corner: Double = DockLook.dockCorner, separatesRunning: Bool = false
    ) -> BlockLook {
        var settings = SorterSettings()
        settings.splitsDock = splits
        settings.blockCorner = corner
        settings.currentRunning = separatesRunning ? .overall : .none
        return BlockLook(settings.look, isAllowed: isAllowed)
    }

    /// A line in front of an app, and the one in front of the running apps.
    private var lines: [DockLine] {
        [DockLine(url: mail, category: .other, style: DividerStyle()),
         DockLine(url: nil, category: .other, style: DividerStyle())]
    }

    @Test func theDockIsOnlyInBlocksWithThePermissionToRecordTheScreen() {
        #expect(look().isOn)
        #expect(!look(isAllowed: false).isOn)
        #expect(!look(splits: false).isOn)
    }

    @Test func withoutBlocksNothingIsCoveredAndEveryLineIsDrawn() {
        for look in [look(splits: false, separatesRunning: true), look(isAllowed: false, corner: 0, separatesRunning: true)] {
            let drawn = look.drawn(lines, showsRecents: false, arrangement: gaps)
            #expect(!drawn.covers && !drawn.splits && !drawn.cutsRecents)
            #expect(drawn.lines.count == 2 && drawn.whole.isEmpty)
            #expect(!look.trimsEdge && !look.roundsEnds && !look.squaresEnds)
            #expect(look.running(showsRecents: false) == .line && !look.cutsAtRunning)
            // With suggested and recent apps the Dock has its own line in front of the running ones.
            let withRecents = look.drawn(lines, showsRecents: true, arrangement: gaps)
            #expect(withRecents.lines.map(\.url) == [mail] && !withRecents.covers && !withRecents.cutsRecents)
        }
    }

    @Test func aDockInBlocksIsCutAtTheRunningAppsAndHasNoLineThere() {
        let look = look(separatesRunning: true)
        #expect(look.cutsAtRunning && look.running(showsRecents: false) == .cut && look.running(showsRecents: true) == .cut)
        let drawn = look.drawn(lines, showsRecents: false, arrangement: gaps)
        #expect(drawn.splits && drawn.lines.map(\.url) == [mail])
        // Not set apart, the running apps have neither a cut nor a line.
        #expect(self.look().running(showsRecents: false) == .nothing)
    }

    @Test func theTwoPlacesAfterTheLastAppAreAsChosen() {
        var settings = SorterSettings()
        settings.splitsDock = true
        // Unless chosen, the running apps are not set apart, and the folders and the Trash are a block of their own.
        #expect(settings.runningSeparator == .none && settings.cutsAtFolders)
        #expect(!BlockLook(settings.look, isAllowed: true).cutsAtRunning && BlockLook(settings.look, isAllowed: true).cutsAtFolders)
        // Set apart, by a gap as wide as those between the other blocks.
        settings.currentRunning = .overall
        settings.blockSpacer = .regular
        #expect(settings.runningSeparator == Separator(.gap, halves: 2))
        // A thin line there leaves them in the block before them, and is drawn in its gap, which is left whole.
        settings.currentRunning = .line
        let line = BlockLook(settings.look, isAllowed: true)
        #expect(settings.runningSeparator == .line && line.running(showsRecents: false) == .line)
        #expect(line.drawn(lines, showsRecents: false, arrangement: gaps).lines.count == 2)
        #expect(line.drawn(lines, showsRecents: true, arrangement: gaps).lines.map(\.url) == [mail], "The Dock's own line does")
        #expect(!line.drawn(lines, showsRecents: true, arrangement: gaps).cutsRecents)
        // A line in front of the folders is the Dock's own, which is then not cut there.
        settings.blockSeparators[DockLook.beforeFolders] = .line
        #expect(!settings.cutsAtFolders && !BlockLook(settings.look, isAllowed: true).cutsAtFolders)
        // A Dock in one piece has its own places, and is cut nowhere.
        settings.splitsDock = false
        #expect(settings.runningSeparator == .none && !settings.cutsAtFolders)
        settings.currentRunning = .gap
        let plain = BlockLook(settings.look, isAllowed: true)
        #expect(settings.runningSeparator == .small && plain.running(showsRecents: false) == .nothing)
        // Without the permission a Dock that was to be in blocks has a line in the gap, which sets nothing apart alone.
        settings.splitsDock = true
        settings.blockSeparators = [:]
        settings.currentRunning = .gap
        #expect(BlockLook(settings.look, isAllowed: false).running(showsRecents: false) == .line && !BlockLook(settings.look, isAllowed: false).cutsAtFolders)
    }

    @Test func theGapInFrontOfTheRunningAppsIsMissedWhereItIsWanted() {
        let without = ["app:a", "spacer:small-spacer-tile", "app:b"]
        func lacks(_ look: BlockLook, _ arrangement: [String]) -> Bool {
            look.drawn(lines, showsRecents: false, arrangement: arrangement).lacksRunningGap
        }
        #expect(lacks(look(separatesRunning: true), without) && !lacks(look(separatesRunning: true), without + ["spacer:spacer-tile"]))
        #expect(!lacks(look(), without) && !lacks(look(splits: false, separatesRunning: true), without))
        // Nothing is known of the Dock yet.
        #expect(!lacks(look(separatesRunning: true), []))
    }

    @Test func aGapWithAThinLineInItIsLeftWhole() {
        let drawn = look().drawn(lines, showsRecents: false, arrangement: gaps)
        #expect(drawn.whole == [mail.path])
    }

    @Test func onlyADockWithGapsIsInPieces() {
        // A divider that is an app is no gap.
        let dividers = ["app:a", "spacer:local.docksorter.divider.thin.0", "group:local.docksorter.group.x", "app:b"]
        let drawn = look(separatesRunning: true).drawn(lines, showsRecents: false, arrangement: dividers)
        #expect(!drawn.splits && !drawn.cutsRecents)
        // In one piece none of the lines has a gap to be left whole in. The one in front of the running apps
        // is not drawn: a gap goes there in a Dock in blocks, unless a line is chosen.
        #expect(drawn.lines.map(\.url) == [mail] && drawn.whole.isEmpty)
        // Its edge is covered all the same.
        #expect(drawn.covers)
        #expect(look().drawn([], showsRecents: false, arrangement: ["app:a", "spacer:spacer-tile"]).splits)
    }

    @Test func theDocksOwnLineAtTheRecentAppsIsCutWhenTheRunningAppsAreSetApart() {
        let apart = look(separatesRunning: true).drawn(lines, showsRecents: true, arrangement: ["app:a"])
        // That line is a place to cut at, so the Dock is in pieces without a gap of its own.
        #expect(apart.cutsRecents && apart.splits && apart.lines.map(\.url) == [mail])
        let together = look().drawn(lines, showsRecents: true, arrangement: ["app:a"])
        #expect(!together.cutsRecents && !together.splits)
        #expect(!look(separatesRunning: true).drawn(lines, showsRecents: false, arrangement: ["app:a"]).cutsRecents)
    }

    @Test func cornersAsRoundAsTheDocksOwnOrRounderAreMadeAtItsEnds() {
        let own = DockLook.dockCorner
        #expect(look(corner: own).roundsEnds && !look(corner: own).squaresEnds)
        #expect(look(corner: 0.5).roundsEnds && !look(corner: 0.5).squaresEnds)
    }

    @Test func cornersLessRoundThanTheDocksOwnTakeMoreOfItsBarAtTheEnds() {
        #expect(look(corner: 0.25).squaresEnds && !look(corner: 0.25).roundsEnds)
        #expect(look(corner: 0).squaresEnds && !look(corner: 0).roundsEnds)
        // The edge is covered whatever the corners are.
        #expect(look(corner: 0).trimsEdge && look(corner: 0).drawn([], showsRecents: false, arrangement: []).covers)
    }

    @Test func theShapeOfTheBlocksIsAsInTheSettings() {
        var settings = SorterSettings()
        settings.blockPadding = 0.4
        settings.blockCorner = 0.1
        let look = BlockLook(settings.look, isAllowed: true)
        #expect(look.padding == 0.4 && look.corner == 0.1)
        // Also while the Dock is in one piece: the preview asks what they would be.
        #expect(!look.isOn)
    }
}
