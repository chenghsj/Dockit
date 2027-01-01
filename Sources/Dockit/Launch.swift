import AppKit
import DockitCore
import Foundation
import ServiceManagement

/// Before anything else, a copy that was updated from Dock Sorter takes the name Dockit.
@main @MainActor
enum Launch {
    private static let opensAtLogin = "DOCKIT_OPENS_AT_LOGIN"
    /// Set for the copy that `takeCurrentName` opens, while the one that opens it is still about to quit.
    private static let isRenamed = "DOCKIT_RENAMED"

    private static let asks = "DOCKIT_ASKS_WHICH_COPY"

    /// Set for the copy that only answers whether it may record the screen, with how it ends. See `Permissions`.
    static let asksToRecord = "DOCKIT_ASKS_TO_RECORD"
    nonisolated static let mayRecord: Int32 = 10

    static func main() {
        if ProcessInfo.processInfo.environment[asksToRecord] != nil { exit(CGPreflightScreenCaptureAccess() ? mayRecord : 0) }
        if ProcessInfo.processInfo.environment[asks] != nil { Question.ask() }
        takeCurrentName()
        runAlone()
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
        passed[isRenamed] = "1"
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

    /// Two copies would both draw on the Dock and both write the arrangement. A second copy of the same app
    /// brings the first one forward and quits. The released app and a development copy ask which one stays.
    private static func runAlone() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["DOCKIT_DOMAIN"] == nil, environment[isRenamed] == nil,
              let own = Bundle.main.bundleIdentifier else { return }
        func running(_ identifier: String) -> [NSRunningApplication] {
            NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }
        }
        if let first = running(own).first {
            // As opening it again does, which brings back its window. Activating alone would not.
            if let app = first.bundleURL {
                let open = Process()
                open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                open.arguments = [app.path]
                try? open.run()
                open.waitUntilExit()
            }
            exit(0)
        }
        guard let other = AppIdentity.other(than: own) else { return }
        if own == AppIdentity.development, UserDefaults.standard.persistentDomain(forName: own) == nil,
           let released = UserDefaults.standard.persistentDomain(forName: other) {
            UserDefaults.standard.setPersistentDomain(AppIdentity.inherited(released), forName: own)
        }
        let others = running(other)
        guard !others.isEmpty else { return }

        // Asked by a program of its own. A window shown here, before the app has launched, is not there for
        // VoiceOver and the like, and launching ahead of SwiftUI leaves the app without its window.
        let question = Process()
        question.executableURL = Bundle.main.executableURL
        question.environment = environment.merging([asks: "1"]) { $1 }
        guard (try? question.run()) != nil else { exit(0) }
        question.waitUntilExit()
        guard question.terminationStatus == Question.quitsOther else { exit(0) }
        others.forEach { $0.terminate() }
        // It may be putting the Dock back as it was, which takes a moment.
        let deadline = Date().addingTimeInterval(10)
        while others.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if others.contains(where: { !$0.isTerminated }) { exit(0) }
    }
}

/// Asks which of two copies of the app stays open, and answers with how it ends.
@MainActor
private final class Question: NSObject, NSApplicationDelegate {
    static let quitsOther: Int32 = 10

    static func ask() -> Never {
        let question = Question()
        let app = NSApplication.shared
        app.delegate = question
        // The copy that asks is in the Dock already.
        app.setActivationPolicy(.accessory)
        app.run()
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let alert = NSAlert()
        alert.messageText = localized("Dockit 的另一份也開著")
        alert.informativeText = localized("兩份會同時在 Dock 上畫線和區塊，所以只能開一份。")
        alert.addButton(withTitle: localized("結束另一份"))
        alert.addButton(withTitle: localized("結束這一份"))
        NSApp.activate(ignoringOtherApps: true)
        exit(alert.runModal() == .alertFirstButtonReturn ? Self.quitsOther : 0)
    }
}
