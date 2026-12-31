import Observation
import ServiceManagement

/// Whether the app opens by itself at login, for every page that shows it or offers to turn it on.
@MainActor @Observable
final class LoginItem {
    static let shared = LoginItem(system: SystemLoginItem())

    @ObservationIgnored private let system: any LoginItemSystem
    private(set) var isOn: Bool
    /// Why it could not be changed the last time.
    private(set) var error: String?

    init(system: any LoginItemSystem) {
        self.system = system
        isOn = system.status == .enabled
    }

    /// It can be changed in System Settings as well, and nothing says so.
    func look() {
        let isOn = system.status == .enabled
        if isOn != self.isOn { (self.isOn, error) = (isOn, nil) }
    }

    func set(_ isOn: Bool) {
        error = nil
        do {
            if isOn { try system.register() } else { try system.unregister() }
        } catch {
            self.error = String(localized: "無法變更：\(error.localizedDescription)", bundle: .shown)
        }
        // Once it was turned off in System Settings, it can only be turned on again there.
        if isOn, system.status == .requiresApproval {
            error = nil
            system.openSettings()
        }
        self.isOn = system.status == .enabled
    }
}

/// Who keeps the login items: the system, or a stand-in for it in tests, which are never to add one.
@MainActor
protocol LoginItemSystem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
    /// Opens the list of login items in System Settings.
    func openSettings()
}

private struct SystemLoginItem: LoginItemSystem {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
