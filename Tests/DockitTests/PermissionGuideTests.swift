import CoreGraphics
import Testing
@testable import Dockit

/// What the steps beside the system's settings say, and where they go.
@MainActor @Suite struct PermissionGuideTests {
    private typealias Stage = PermissionGuide.Stage

    @Test func saysWhatIsLeftToDo() {
        for use in [Permissions.Use.readingDock, .tellingDock] {
            #expect(Stage(.missing, readsDock: false, for: use) == .steps)
            #expect(Stage(.partly, readsDock: false, for: use) == .partly)
            #expect(Stage(.needsReopening, readsDock: true, for: use) == .reopening)
            #expect(Stage(.given, readsDock: true, for: use) == .done)
        }
        // The Dock alone is enough to draw on it, and not to keep it on the screen.
        #expect(Stage(.partly, readsDock: true, for: .readingDock) == .done)
        #expect(Stage(.partly, readsDock: true, for: .tellingDock) == .partly)
    }

    @Test func staysBesideTheWindowAndOnTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 860)
        let size = CGSize(width: 270, height: 200)
        func origin(_ window: CGRect) -> CGPoint { PermissionGuide.origin(of: size, beside: window, on: screen) }
        // Level with its top, on the right, or on the left without room there.
        #expect(origin(CGRect(x: 200, y: 200, width: 700, height: 600)) == CGPoint(x: 912, y: 600))
        #expect(origin(CGRect(x: 700, y: 200, width: 700, height: 600)) == CGPoint(x: 418, y: 600))
        // On the window without room at either side.
        #expect(origin(CGRect(x: 200, y: 200, width: 1100, height: 600)) == CGPoint(x: 212, y: 212))
        // Never off the screen with a window that is partly off it.
        for window in [CGRect(x: 300, y: -500, width: 700, height: 600), CGRect(x: -500, y: 700, width: 700, height: 600)] {
            #expect(screen.contains(CGRect(origin: origin(window), size: size)))
        }
    }
}
