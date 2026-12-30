import CoreGraphics
import DockPopup
import DockitCore
import Foundation
import Testing
@testable import Dockit

private let apps = [("com.apple.Safari", "Safari"), ("com.apple.mail", "Mail"), ("com.apple.dt.Xcode", "Xcode"), ("com.apple.TV", "TV")]

extension DockPieces {
    /// What is in each piece, in words.
    var contents: [[String]] {
        pieces.map { piece in
            (piece.hasFinder ? ["Finder"] : []) + piece.categories.map(\.id)
                + (piece.hasRunning ? ["running"] : []) + (piece.hasFolders ? ["folders"] : [])
        }
    }

    /// The categories that are together, for a model as it would be with the permission to record the screen.
    @MainActor static func categories(_ model: DockModel) -> [[String]] {
        DockPieces(model.arrangement, look: BlockLook(model.settings.look, isAllowed: true)).pieces.map { $0.categories.map(\.id) }
            .filter { !$0.isEmpty }
    }
}

@MainActor @Suite struct DockPiecesTests {
    /// A Dock with an app in each of the first `count` categories.
    private func pieces(count: Int = 4, isAllowed: Bool = true, _ change: (inout SorterSettings) -> Void = { _ in }) -> DockPieces {
        var settings = SorterSettings()
        settings.splitsDock = true
        change(&settings)
        let arrangement = Arrangement(tiles: DockTile.tiles(from: apps.prefix(count).map(Fixture.tile)), settings: settings)
        return DockPieces(arrangement, look: BlockLook(settings.look, isAllowed: isAllowed))
    }

    /// How wide the gaps are that it is cut at.
    private func halves(_ pieces: DockPieces) -> [Int?] { pieces.pieces.map { $0.cut?.halves } }

    @Test func aDockInOnePieceIsNeverCut() {
        let whole = [["Finder", "browser", "communication", "development", "entertainment", "running", "folders"]]
        let gaps = { (settings: inout SorterSettings) in
            settings.currentSpacer = .regular
            settings.currentSeparators[DockLook.afterFinder] = .small
            settings.separatesRunning = true
        }
        #expect(pieces { $0.splitsDock = false; gaps(&$0) }.contents == whole)
        // Nor is one that was to be in blocks and may not be.
        let held = pieces(isAllowed: false, gaps)
        #expect(held.contents == whole && held.pieces[0].cut == nil && !held.isCut(before: "development"))
    }

    @Test func aBlockBeginsAtEachGap() {
        let blocks = pieces()
        #expect(blocks.contents == [["Finder", "browser"], ["communication"], ["development"], ["entertainment", "running"], ["folders"]])
        // The place of the Dock's own line in front of the folders is about as long as a small gap.
        #expect(halves(blocks) == [nil, 1, 1, 1, 1])
        #expect(!blocks.isCut(before: "browser") && blocks.isCut(before: "communication") && !blocks.isCut(before: "other"))
        #expect(blocks.pieces.map(\.id) == [.block(0), .block(1), .block(2), .block(3), .folders])
    }

    @Test func onlyAGapCutsAndEachIsAsWideAsChosen() {
        // Nothing, a divider that is an app, and a gap with a thin line in it are within a block.
        for separator in [Separator.none, .divider, Separator(.line, halves: 3)] {
            let blocks = pieces {
                $0.currentSpacer = .large
                $0.currentSeparators["development"] = separator
            }
            #expect(blocks.contents.prefix(2) == [["Finder", "browser"], ["communication", "development"]])
            #expect(!blocks.isCut(before: "development") && halves(blocks) == [nil, 3, 3, 1])
        }
        let one = pieces {
            $0.currentSpacer = .divider
            $0.currentSeparators["development"] = Separator(.gap, halves: 5)
        }
        #expect(one.contents == [["Finder", "browser", "communication"], ["development", "entertainment", "running"], ["folders"]])
        #expect(halves(one) == [nil, 5, 1])
    }

    @Test func aGapAfterTheFinderLeavesItAPieceOfItsOwn() {
        let blocks = pieces(count: 2) { $0.currentSeparators[DockLook.afterFinder] = .regular }
        #expect(blocks.contents == [["Finder"], ["browser"], ["communication", "running"], ["folders"]])
        #expect(halves(blocks) == [nil, 2, 1, 1] && blocks.isCut(before: "browser"))
        // The blocks with apps keep their numbers.
        #expect(blocks.pieces.map(\.id) == [.finder, .block(0), .block(1), .folders])
        #expect(pieces(count: 2) { $0.currentSeparators[DockLook.afterFinder] = .line }.contents.first == ["Finder", "browser"])
    }

    @Test func theRunningAppsAndTheFoldersAreApartWhereChosen() {
        // As wide as the gaps between the categories.
        let both = pieces(count: 1) { $0.separatesRunning = true; $0.currentSpacer = .large }
        #expect(both.contents == [["Finder", "browser"], ["running"], ["folders"]] && halves(both) == [nil, 3, 1])
        #expect(both.pieces.map(\.cut?.place) == [nil, .end(.running), .end(.folders)])
        let running = pieces(count: 1) {
            $0.separatesRunning = true
            $0.currentSeparators[DockLook.beforeFolders] = .line
        }
        #expect(running.contents == [["Finder", "browser"], ["running", "folders"]])
        let neither = pieces(count: 1) {
            $0.separatesRunning = true
            $0.currentSeparators[DockLook.beforeRunning] = .line
            $0.currentSeparators[DockLook.beforeFolders] = .line
        }
        #expect(neither.contents == [["Finder", "browser", "running", "folders"]])
    }

    @Test func onlyCategoriesWithAppsInTheDockItselfAreInIt() {
        #expect(pieces(count: 0).contents == [["Finder", "running"], ["folders"]])
        // One that is a folder is among the folders, and the next one takes its place after the Finder.
        let blocks = pieces(count: 3) {
            $0.collapsed = ["browser"]
            $0.currentSeparators[DockLook.afterFinder] = .small
        }
        #expect(blocks.contents == [["Finder"], ["communication"], ["development", "running"], ["folders"]])
    }
}

@MainActor @Suite struct BlockRoomTests {
    /// What the settings say is what the Dock is cut to, where its items are 48 points long.
    @Test func whatStaysOpenIsWhatTheDockIsCutTo() throws {
        for halves in Separator.widths {
            for padding in [0, 0.185, 0.4, 0.5, 0.9, 1] {
                let gap = 24 * CGFloat(halves)
                let measure = DockMeasure(start: 100, length: 200 + gap, thickness: 64, places: [
                    .init(kind: .item(nil), start: 108, length: 48), .init(kind: .spacer, start: 156, length: gap),
                    .init(kind: .item(nil), start: 156 + gap, length: 48),
                ])
                let geometry = DockGeometry(measure: measure, endsWithGap: false, screen: CGRect(x: 0, y: 0, width: 1920, height: 1080))
                let cut = try #require(geometry.cuts(inset: geometry.inset(taking: padding)).first)
                #expect(abs(cut.width - 48 * BlockRoom.open(of: halves, padding: padding)) < 0.001, "\(halves) halves, \(padding)")
            }
        }
        #expect(BlockRoom.open(of: 2, padding: 0) == 1 && BlockRoom.open(of: 2, padding: 0.25) == 0.75)
    }

    private func sketch(_ size: CGFloat, padding: Double, corner: Double = DockLook.dockCorner, splits: Bool = true) -> BlockRoom.Sketch {
        var look = DockLook()
        (look.splitsDock, look.blockPadding, look.blockCorner) = (splits, padding, corner)
        return BlockRoom.Sketch(look: BlockLook(look, isAllowed: true), size: size)
    }

    /// The preview was drawn by eye: these are its numbers.
    @Test func thePreviewIsDrawnAsItWasMade() {
        #expect([1, 2, 3].map(sketch(44, padding: 0).blank) == [18, 40, 62])
        #expect([1, 2, 3].map(sketch(32, padding: 0).blank) == [12, 28, 44])
        #expect([1, 2, 3].map(sketch(24, padding: 0).blank) == [8, 20, 32])
        for (size, ends) in [(44, [11, 11, 13, 19]), (32, [10, 11, 10, 18]), (24, [8, 11, 8, 14])] as [(CGFloat, [CGFloat])] {
            let (half, all) = (sketch(size, padding: 0.5), sketch(size, padding: 1))
            #expect([half.end(at: 1), half.end(at: 2), all.end(at: 1), all.end(at: 2)] == ends)
            // Without any padding there is a little at every gap, and what a block takes, the gap has less.
            #expect(sketch(size, padding: 0).end(at: 1) == 3 && sketch(size, padding: 0).side(at: 1) == 3)
            #expect(all.side(at: 2) == 6 - all.end(at: 2))
        }
    }

    @Test func theEndsOfTheDockAreAsNearAsACutWhereTheyAreMade() {
        #expect(sketch(44, padding: 0).end(at: nil) == 3 && sketch(44, padding: 0.5).end(at: nil) == 11)
        #expect(sketch(44, padding: 1).end(at: nil) == 12, "No more than the Dock has")
        // The Dock's own ends stay with corners that are less round, and in one piece.
        #expect(sketch(44, padding: 0, corner: 0.1).end(at: nil) == 12 && sketch(44, padding: 0, splits: false).end(at: nil) == 12)
    }
}
