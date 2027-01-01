import AppKit

/// A Space of this app's own, for the windows it has at the Dock. Mission Control draws a small picture of each
/// desktop from the windows that are in it. One that joins all Spaces is in every desktop, so the blocks were
/// in that picture, without the Dock, which is not. What is in a Space that is no desktop is in none of them, and
/// is seen over whichever is shown, as the Dock is.
///
/// How a window lies to others goes by its level here too: this Space is at the level of the desktops.
///
/// The window server's own, and not public. Where any of it is missing, a window stays in all Spaces. The Space
/// goes with the app.
@MainActor
enum DockSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Void
    private typealias Move = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private static let add: ((NSWindow) -> Void)? = {
        guard let connection = find("CGSMainConnectionID", as: Connection.self)?(),
              let create = find("SLSSpaceCreate", as: Create.self),
              let setLevel = find("SLSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = find("SLSShowSpaces", as: Show.self),
              let move = find("SLSSpaceAddWindowsAndRemoveFromSpaces", as: Move.self) else { return nil }
        let id = create(connection, 1, nil)
        guard id != 0, setLevel(connection, id, 0) == 0 else { return nil }
        show(connection, [NSNumber(value: id)] as CFArray)
        // Out of all kinds of Spaces that it is in.
        return { _ = move(connection, id, [NSNumber(value: $0.windowNumber)] as CFArray, 7) }
    }()

    /// Moves `window` there, where it stays however often it is taken off the screen and shown again.
    static func take(_ window: NSWindow) { add?(window) }

    private static func find<Function>(_ name: String, as type: Function.Type) -> Function? {
        // RTLD_DEFAULT, which Swift does not have.
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }
}
