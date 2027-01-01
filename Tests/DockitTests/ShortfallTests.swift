import DockPopup
import Foundation
import Testing
@testable import Dockit

@MainActor @Suite struct BlockSwitchTests {
    @Test func blocksThatWereTurnedOffStaySoWhenTheAppIsOpenedAgain() throws {
        let name = "local.docksorter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let blocks = BlockSwitch(defaults: defaults)
        #expect(blocks.isOn)
        blocks.isOn = false
        #expect(!BlockSwitch(defaults: defaults).isOn)
        blocks.isOn = true
        #expect(BlockSwitch(defaults: defaults).isOn)
    }
}

/// What the window says the Dock does not have. A Dock that hides and is otherwise a plain one is the case that
/// went unsaid: all of it shows once the pointer is there, and nothing while all windows are side by side.
@MainActor @Suite struct ShortfallTests {
    private func lack(
        isAllowed: Bool = false, side: DockEdge.Side = .bottom, isMagnified: Bool = false, showsRecents: Bool = false, hides: Bool = false
    ) -> DockWatcher.Lack? {
        DockWatcher.lack(isAllowed: isAllowed, side: side, isMagnified: isMagnified, showsRecents: showsRecents, hides: hides)
    }

    @Test func whatIsMissingDependsOnTheDock() {
        #expect(lack() == nil)
        #expect(lack(hides: true) == .alone)
        for lack in [lack(side: .left, hides: true), lack(isMagnified: true), lack(showsRecents: true, hides: true)] {
            #expect(lack == .places)
        }
        #expect(lack(isAllowed: true, side: .right, isMagnified: true, showsRecents: true, hides: true) == nil)
    }

    @Test func whatIsMissingAllTheTimeIsToldFirst() {
        func found(_ things: [Shortfall.Thing], _ lack: DockWatcher.Lack?, mayRecord: Bool) -> Shortfall? {
            Shortfall(of: things, lack: lack, mayRecord: mayRecord)
        }
        let all: [Shortfall.Thing] = [.blocks, .tint]
        let places = found(all, .places, mayRecord: false)
        #expect(places?.reason == .places && places?.things == all)
        let recording = found(all, .alone, mayRecord: false)
        #expect(recording?.reason == .recording && recording?.things == [.blocks])
        let alone = found(all, .alone, mayRecord: true)
        #expect(alone?.reason == .alone && alone?.things == all)
        let hidden = Shortfall(of: all, lack: .alone, mayRecord: true, showsBlocks: false)
        #expect(hidden?.reason == .hidden && hidden?.things == [.blocks])
        #expect(Shortfall(of: all, lack: nil, mayRecord: false, showsBlocks: false)?.reason == .recording)
        #expect(Shortfall(of: [.tint], lack: nil, mayRecord: true, showsBlocks: false) == nil)
        // Recording is for blocks only.
        #expect(found([.tint], .alone, mayRecord: false)?.reason == .alone)
        #expect(found([.tint], nil, mayRecord: false) == nil)
        #expect(found(all, nil, mayRecord: true) == nil)
        // Nothing was applied that could be missing.
        #expect(found([], .places, mayRecord: false) == nil)
        // One that was closed shows again when something else is missing.
        #expect(Set([places, recording, alone].map { $0?.id }).count == 3)
    }
}
