import CoreGraphics
import Foundation

/// Tells when another app comes to the front, also when that is the part of the system that shows all windows
/// side by side: it takes the front some 30 thousandths of a second before the Dock sets off, both ways.
/// `NSWorkspace` tells of apps only, and nothing public tells of this one before the Dock is halfway in.
///
/// The window server's own word, which is not public. Where it is missing nothing is told.
@MainActor
enum FrontChanges {
    private typealias Heard = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
    private typealias Register = @convention(c) (Heard, UInt32, UnsafeMutableRawPointer?) -> Int32
    private static let frontChanged: UInt32 = 1508

    private static var listener: (@MainActor () -> Void)?

    /// Runs `heard` at each change from now on. Only once the app has started: before, the window server has
    /// no way to reach it.
    static func listen(_ heard: @escaping @MainActor () -> Void) {
        let isListening = listener != nil
        listener = heard
        // RTLD_DEFAULT, which Swift does not have.
        guard !isListening, let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSRegisterNotifyProc") else { return }
        _ = unsafeBitCast(found, to: Register.self)({ _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { FrontChanges.listener?() } }
        }, frontChanged, nil)
    }
}
