import DockitCore
import Foundation
import Testing
@testable import DockPopup
@testable import Dockit

@Suite struct HoverTests {
    private func target(_ name: String, y: CGFloat = 0) -> HoverTracker.Target {
        .init(url: URL(filePath: "/G/\(name)/\(name).app"), frame: CGRect(x: 0, y: y, width: 50, height: 70))
    }

    @Test func opensAfterAMomentAndStaysWhileInUse() {
        var tracker = HoverTracker()
        let a = target("a")
        #expect(tracker.update(target: a, isOverPopup: false, now: 0) == nil)
        #expect(tracker.update(target: a, isOverPopup: false, now: 0.05) == nil)
        #expect(tracker.update(target: a, isOverPopup: false, now: 0.11) == .show(a))
        #expect(tracker.update(target: a, isOverPopup: false, now: 5) == nil)
        #expect(tracker.update(target: nil, isOverPopup: false, now: 5.1) == nil, "Crossing a gap")
        #expect(tracker.update(target: nil, isOverPopup: true, now: 5.2) == nil)
        #expect(tracker.update(target: nil, isOverPopup: true, now: 20) == nil)
        #expect(tracker.update(target: nil, isOverPopup: false, now: 20.2) == nil)
        #expect(tracker.update(target: nil, isOverPopup: false, now: 20.3) == .close)
        #expect(tracker.update(target: nil, isOverPopup: false, now: 30) == nil)
    }

    @Test func passingOverOrSlidingInDoesNotOpen() {
        var tracker = HoverTracker()
        #expect(tracker.update(target: target("a"), isOverPopup: false, now: 0) == nil)
        #expect(tracker.update(target: nil, isOverPopup: false, now: 0.05) == nil)
        #expect(tracker.update(target: target("a"), isOverPopup: false, now: 0.12) == nil)
        for step in 1...5 {
            #expect(tracker.update(target: target("a", y: CGFloat(step)), isOverPopup: false, now: 0.12 + Double(step) * 0.09) == nil)
        }
    }

    @Test func movesOnToAnotherGroupAndCanOpenAgain() {
        var tracker = HoverTracker(delay: 0)
        #expect(tracker.update(target: target("a"), isOverPopup: false, now: 0) == .show(target("a")))
        #expect(tracker.update(target: target("b"), isOverPopup: false, now: 1) == .show(target("b")))
        tracker.reset()
        #expect(tracker.update(target: target("b"), isOverPopup: false, now: 2) == .show(target("b")))
    }

    /// The groups' apps have the identities of Dockit written down for themselves.
    @Test func theGroupsAppsKnowBothCopiesOfDockit() {
        #expect(ShownPopups.dockit == [AppIdentity.released, AppIdentity.development])
    }

    @Test func recognizesGroupsOnly() {
        let folder = "/Users/me/My Data/Folders"
        func isGroup(_ path: String) -> Bool {
            DockHover.isGroup(DockGeometry.Item(url: URL(filePath: path), frame: .zero).path, in: folder)
        }
        #expect(isGroup(folder + "/ab12/影音.app/") && isGroup(folder + "/ab12/../ab12/影音.app"))
        // The Dock may give the letters of a name in parts, as the disk has them.
        #expect(isGroup(folder + "/ab12/" + "Café".decomposedStringWithCanonicalMapping + ".app"))
        #expect(!isGroup(folder + "/ab12/影音/"))
        #expect(!isGroup(folder + "/影音.app") && !isGroup(folder + "/ab12/more/影音.app"))
        #expect(!isGroup("/Users/me/My Data/Folders 2/ab12/影音.app"))
        #expect(!isGroup("/Applications/Safari.app"))
    }
}
