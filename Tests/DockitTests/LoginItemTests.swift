import ServiceManagement
import Testing
@testable import Dockit

@MainActor
struct LoginItemTests {
    /// A stand-in for the system's list of login items.
    private final class List: LoginItemSystem {
        var status = SMAppService.Status.notRegistered
        /// Whether the app was turned off in System Settings, which `register` cannot undo.
        var isTurnedOff = false
        var refuses = false
        private(set) var timesOpened = 0

        func register() throws {
            if refuses || isTurnedOff { throw CocoaError(.featureUnsupported) }
            status = .enabled
        }
        func unregister() throws { status = .notRegistered }
        func openSettings() { timesOpened += 1 }
    }

    @Test func itIsTurnedOnAndOff() {
        let list = List()
        let item = LoginItem(system: list)
        #expect(!item.isOn)
        item.set(true)
        #expect(item.isOn && list.status == .enabled)
        item.set(false)
        #expect(!item.isOn && list.status == .notRegistered && item.error == nil && list.timesOpened == 0)
    }

    @Test func whatWasTurnedOffInSystemSettingsIsTurnedOnThere() {
        let list = List()
        (list.status, list.isTurnedOff) = (.requiresApproval, true)
        let item = LoginItem(system: list)
        item.set(true)
        #expect(!item.isOn && item.error == nil && list.timesOpened == 1)

        // It is turned on there, and the app comes back to the front.
        list.status = .enabled
        item.look()
        #expect(item.isOn)
    }

    @Test func aRefusalIsSaidUntilTheNextTry() {
        let list = List()
        list.refuses = true
        let item = LoginItem(system: list)
        item.set(true)
        #expect(!item.isOn && item.error != nil && list.timesOpened == 0)
        item.look()
        #expect(item.error != nil, "Nothing has changed, so the reason still stands")

        list.refuses = false
        item.set(true)
        #expect(item.isOn && item.error == nil)
    }
}
