import AppKit
import Testing
@testable import DockPopup

@Suite struct PlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let size = CGSize(width: 200, height: 120)

    @Test func sitsAboveTheGroupAndStaysOnScreen() {
        let edge = DockEdge(side: .bottom, thickness: 70)
        #expect(edge.band(of: screen) == CGRect(x: 0, y: 0, width: 1000, height: 70))
        func frame(_ x: CGFloat) -> CGRect {
            edge.popupFrame(size: size, anchor: CGRect(x: x, y: 0, width: 50, height: 70), screen: screen)
        }
        #expect(frame(475) == CGRect(x: 400, y: 76, width: 200, height: 120))
        #expect(frame(5).minX == 6)
        #expect(frame(940).maxX == 994)
    }

    @Test @MainActor func theWayToThePopupIsOnlyAsWideAsItsItem() {
        let item = CGRect(x: 500, y: 0, width: 60, height: 70)
        let popup = CGRect(x: 430, y: 110, width: 200, height: 90)
        let way = PopupPresenter.way(from: item, to: popup, side: .bottom)
        #expect(way == CGRect(x: 500, y: 0, width: 60, height: 200))
        #expect(!way.contains(CGPoint(x: 450, y: 30)), "The item next to it in the Dock is not on the way")
        let atLeft = PopupPresenter.way(from: CGRect(x: 0, y: 300, width: 70, height: 60),
                                        to: CGRect(x: 110, y: 250, width: 90, height: 200), side: .left)
        #expect(atLeft == CGRect(x: 0, y: 300, width: 200, height: 60))
    }

    @Test func leavesRoomForTheNameTheDockShows() {
        let anchor = CGRect(x: 475, y: 0, width: 50, height: 70)
        let bottom = DockEdge(side: .bottom, thickness: 70)
        let above = bottom.popupFrame(size: size, anchor: anchor, screen: screen, nameRoom: bottom.nameRoom(for: "Work"))
        #expect(above == CGRect(x: 400, y: 114, width: 200, height: 120))
        let left = DockEdge(side: .left, thickness: 70)
        let short = left.popupFrame(size: size, anchor: CGRect(x: 0, y: 375, width: 70, height: 50), screen: screen,
                                    nameRoom: left.nameRoom(for: "Work"))
        let long = left.popupFrame(size: size, anchor: CGRect(x: 0, y: 375, width: 70, height: 50), screen: screen,
                                   nameRoom: left.nameRoom(for: "Work and everything else"))
        #expect(short.minX > 76 + 40)
        #expect(long.minX > short.minX)
    }

    @Test func followsTheDockToTheSides() {
        let left = DockEdge(side: .left, thickness: 70)
        #expect(left.popupFrame(size: size, anchor: CGRect(x: 0, y: 375, width: 70, height: 50), screen: screen)
            == CGRect(x: 76, y: 340, width: 200, height: 120))
        let right = DockEdge(side: .right, thickness: 70)
        #expect(right.band(of: screen).minX == 930)
        #expect(right.popupFrame(size: size, anchor: CGRect(x: 930, y: 0, width: 70, height: 50), screen: screen)
            == CGRect(x: 724, y: 6, width: 200, height: 120))
    }
}

@Suite(.serialized) @MainActor struct ClickTests {
    @Test func clickingAnIconOpensThatApp() async throws {
        let apps = (0..<3).map { GroupContents.App(name: "App \($0)", path: "/Applications/Missing\($0).app", bundleIdentifier: nil) }
        let presenter = PopupPresenter()
        var opened: [String] = []
        presenter.opens = { opened.append($0.name) }
        presenter.show(GroupContents(name: "Group", apps: apps), anchor: CGRect(x: 400, y: 0, width: 57, height: 70),
                       edge: DockEdge(side: .bottom, thickness: 70))
        let window = try #require(presenter.window)
        for _ in 0..<20 where presenter.frames.count < 3 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        let frame = try #require(presenter.frames[1])
        let height = try #require(window.contentView?.bounds.height)
        let place = CGPoint(x: frame.midX, y: height - frame.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
            window.sendEvent(event)
        }
        #expect(opened == ["App 1"])
        #expect(presenter.frame == nil)
    }

    @Test func theNameOfTheAppUnderThePointerShowsAboveIt() async throws {
        let apps = [("Safari", "/Applications/Safari.app"), ("Visual Studio Code", "/System/Applications/Mail.app"),
                    ("郵件", "/System/Applications/Mail.app")].map { GroupContents.App(name: $0.0, path: $0.1, bundleIdentifier: nil) }
        let presenter = PopupPresenter()
        presenter.show(GroupContents(name: "Group", apps: apps), anchor: CGRect(x: 400, y: 0, width: 57, height: 70),
                       edge: DockEdge(side: .bottom, thickness: 70))
        let window = try #require(presenter.window)
        let view = try #require(window.contentView)
        for _ in 0..<20 where presenter.frames.count < 3 {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        // Until it has opened fully.
        try await Task.sleep(for: .milliseconds(500))
        let frame = try #require(presenter.frames[1])
        presenter.point(at: CGPoint(x: frame.midX, y: frame.midY))
        try await Task.sleep(for: .milliseconds(700))
        view.layoutSubtreeIfNeeded()
        // Taken from the screen, since drawing the view into a picture leaves out what was just added.
        if let folder = ProcessInfo.processInfo.environment["DOCKIT_SNAPSHOTS"] {
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), folder + "/popup-label.png"]
            try capture.run()
            capture.waitUntilExit()
        }
        presenter.close()
    }
}
