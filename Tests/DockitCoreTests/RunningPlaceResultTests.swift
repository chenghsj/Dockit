import Testing
@testable import DockitCore

@Suite struct RunningPlaceResultTests {
    private func place(_ choice: RunningChoice, _ spacer: Separator, splits: Bool, recents: Bool, maySplit: Bool = true) -> RunningPlace {
        var look = DockLook()
        look.splitsDock = splits
        (look.currentSpacer, look.currentRunning) = (spacer, choice)
        return look.runningPlace(showsRecents: recents, maySplit: maySplit)
    }

    @Test func inOnePieceItIsAsChosen() {
        for maySplit in [true, false] {
            func place(_ choice: RunningChoice, _ spacer: Separator) -> RunningPlace {
                self.place(choice, spacer, splits: false, recents: false, maySplit: maySplit)
            }
            #expect(place(.line, .large) == RunningPlace(mark: .line, halves: 1))
            #expect(place(.overall, Separator(.line, halves: 3)) == RunningPlace(mark: .line, halves: 3))
            #expect(place(.overall, .divider) == RunningPlace(mark: .line, halves: 1))
            #expect(place(.gap, .regular) == RunningPlace(mark: .nothing, halves: 2))
            #expect(place(.none, .regular) == RunningPlace(mark: .nothing, halves: 0))
        }
    }

    @Test func inBlocksAGapIsWhereTheDockIsCut() {
        #expect(place(.gap, .regular, splits: true, recents: false) == RunningPlace(mark: .cut, halves: 2))
        #expect(place(.line, .regular, splits: true, recents: false) == RunningPlace(mark: .line, halves: 1))
        #expect(place(.none, .regular, splits: true, recents: false) == RunningPlace(mark: .nothing, halves: 0))
        // Not allowed to be in blocks, the gap has a line, or nothing would be set apart.
        #expect(place(.gap, .regular, splits: true, recents: false, maySplit: false) == RunningPlace(mark: .line, halves: 2))
    }

    @Test func withSuggestedAndRecentAppsTheDocksOwnLineDoes() {
        for maySplit in [true, false] {
            for choice in [RunningChoice.overall, .line, .gap, .none] {
                #expect(place(choice, .regular, splits: false, recents: true, maySplit: maySplit) == RunningPlace(mark: .docksLine, halves: 0))
            }
            for choice in [RunningChoice.line, .none] {
                #expect(place(choice, .regular, splits: true, recents: true, maySplit: maySplit) == RunningPlace(mark: .docksLine, halves: 0))
            }
        }
        // Cut along with that line, whose place is half an item wide.
        #expect(place(.gap, .large, splits: true, recents: true) == RunningPlace(mark: .cut, halves: Separator.large.halves - 1))
        #expect(place(.gap, .small, splits: true, recents: true) == RunningPlace(mark: .cut, halves: 0))
        #expect(place(.gap, .large, splits: true, recents: true, maySplit: false) == RunningPlace(mark: .docksLine, halves: Separator.large.halves - 1))
    }
}
