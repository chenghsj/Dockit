import DockitCore
import Foundation
import ServiceManagement

/// Before anything else, a copy that was updated from Dock Sorter takes the name Dockit.
@main @MainActor
enum Launch {
    private static let opensAtLogin = "DOCKIT_OPENS_AT_LOGIN"

    static func main() {
        takeCurrentName()
        // Asked for by the copy that had the former name.
        if ProcessInfo.processInfo.environment[opensAtLogin] != nil { try? SMAppService.mainApp.register() }
        DockitApp.main()
    }

    /// The running program still looks for its files under the former name, so the app starts again.
    private static func takeCurrentName() {
        let former = Bundle.main.bundleURL
        let environment = ProcessInfo.processInfo.environment
        let isScratch = environment["DOCKIT_DOMAIN"] != nil
        let opened = !isScratch && SMAppService.mainApp.status == .enabled
        guard let app = FormerName.rename(former) else { return }

        var passed = environment.filter { ["DOCKIT_DOMAIN", "DOCKIT_DATA_DIR"].contains($0.key) }
        if opened { passed[opensAtLogin] = "1" }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-n"] + passed.flatMap { ["--env", "\($0.key)=\($0.value)"] } + [app.path]
        // The paths read from the Dock depend on where the data folder is.
        if environment["DOCKIT_DATA_DIR"] == nil { DataFolder.standard.adopt() }
        do {
            try? DockPreferences(domain: environment["DOCKIT_DOMAIN"] ?? DockPreferences.systemDomain).adoptCurrentName()
            try open.run()
            open.waitUntilExit()
            if open.terminationStatus == 0 { exit(0) }
        } catch {}
        // Better under the former name than not at all.
        try? FileManager.default.moveItem(at: app, to: former)
    }
}
