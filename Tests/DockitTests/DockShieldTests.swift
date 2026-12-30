import CoreGraphics
import Foundation
import Testing
@testable import Dockit

@Suite struct DockShieldTests {
    /// The system calls it on a thread of its own. Code that belongs to the main thread ends the app there.
    @Test func changesThePointerOffTheMainThread() async {
        let place = await withCheckedContinuation { (done: CheckedContinuation<CGPoint?, Never>) in
            Thread.detachNewThread {
                let rules = DockShield.Rules()
                rules.set(areas: [CGRect(x: 100, y: 100, width: 50, height: 50)], band: nil, place: CGPoint(x: 7, y: 9))
                guard let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                          mouseCursorPosition: CGPoint(x: 120, y: 120), mouseButton: .left),
                      let proxy = OpaquePointer(bitPattern: 1) else { return done.resume(returning: nil) }
                let heard = withExtendedLifetime(rules) {
                    DockShield.hear(proxy, .mouseMoved, event, Unmanaged.passUnretained(rules).toOpaque())
                }
                done.resume(returning: heard?.takeUnretainedValue().location)
            }
        }
        #expect(place == CGPoint(x: 7, y: 9))
    }
}
