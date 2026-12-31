import CoreGraphics
import Foundation
import Testing
@testable import Dockit

/// A Dock that comes by itself is only told from one that leaves by where it goes.
@Suite struct DockAloneTests {
    private static let length: CGFloat = 80

    /// Notes these places, one every 60th of a second, and gives what came of each.
    private func note(_ places: [CGFloat?], isKept: Bool = false, in alone: inout DockAlone, from start: TimeInterval) -> [Bool] {
        places.enumerated().map { index, away in
            alone.note(away: away, length: Self.length, isKept: isKept, at: start + Double(index) / 60)
            return alone.isOut
        }
    }

    @Test func aDockThatComesByItselfIsOutUntilItSetsOffAgain() {
        var alone = DockAlone()
        #expect(note([80, 80, 60, 30, 5, 5, 0], in: &alone, from: 10) == [false, false, true, true, true, true, true])
        #expect(note(Array(repeating: 0, count: 60), in: &alone, from: 10.2).allSatisfy { $0 })
        // It slows down at the end, and may be found at the same place twice.
        #expect(note([4, 40, 79, 79, 80], in: &alone, from: 11.2) == [false, false, false, false, false])
    }

    @Test func aDockThatThePointerLeavesIsNotOutByItself() {
        var alone = DockAlone()
        _ = note([80, 40, 0, 0, 0, 0, 0, 0, 0, 0], isKept: true, in: &alone, from: 10)
        #expect(!alone.isOut)
        #expect(note([0, 0, 10, 60, 80], in: &alone, from: 10.2).allSatisfy { !$0 })
    }

    @Test func aDockThatStaysOnceThePointerHasLeftIsOutByItself() {
        var alone = DockAlone()
        _ = note([nil, 0], isKept: true, in: &alone, from: 10)
        let found = note(Array(repeating: 0, count: 10), in: &alone, from: 10.1)
        #expect(found.first == false && found.last == true)
        // And is right away when the pointer has only come and gone, though it was not followed meanwhile.
        _ = note(Array(repeating: nil, count: 60), isKept: true, in: &alone, from: 11)
        #expect(note([nil, 0, 0], in: &alone, from: 12).allSatisfy { $0 })
    }

    @Test func aDockThatNothingIsKnownOfIsNotOut() {
        var alone = DockAlone()
        #expect(note([nil, nil], in: &alone, from: 10) == [false, false])
        _ = note([80, 40, 0], in: &alone, from: 11)
        #expect(alone.isOut)
        #expect(note(Array(repeating: nil, count: 10), in: &alone, from: 11.05).last == false)
    }
}
