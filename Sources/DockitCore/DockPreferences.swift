import Foundation

public enum DockError: LocalizedError, Equatable {
    case unreadable, managed, writeFailed, changedMeanwhile, notKept
    /// Anything else that went wrong on the way, such as a backup that could not be saved, in the system's words.
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable: localized("讀不到 Dock 的設定。")
        case .managed: localized("這台 Mac 的 Dock 由組織的描述檔管理，無法變更。")
        case .writeFailed: localized("無法寫入 Dock 的設定，Dock 沒有變更。")
        case .changedMeanwhile: localized("Dock 剛才有變動，已重新載入。請確認後再套用一次。")
        case .notKept: localized("Dock 重新啟動後沒有保留新的排列。可以再套用一次，或從備份還原。")
        case .other(let description): description
        }
    }
}

/// Where the items people keep in the Dock are read and written. Tests have one that can fail.
public protocol DockStore {
    func read() throws -> DockContents
    func write(_ contents: DockContents) throws
    func restartDock() throws
}

/// Reads and writes the items people keep in the Dock.
public struct DockPreferences: DockStore {
    public static let systemDomain = "com.apple.dock"
    private static let apps = "persistent-apps"
    private static let others = "persistent-others"
    private static let hides = "autohide"
    private static let delay = "autohide-delay"
    private static let duration = "autohide-time-modifier"
    private static let indicators = "show-process-indicators"
    public static let recents = "show-recents"
    private static let minimizesIntoApps = "minimize-to-application"
    private static let side = "orientation"
    private static let magnifies = "magnification"
    private static let tileSize = "tilesize"

    public let domain: String
    /// Paths that the Dock still has from before the data folder got its current name are read as the current ones.
    public let folder: DataFolder
    private var cfDomain: CFString { domain as CFString }

    public init(domain: String = systemDomain, folder: DataFolder = .inUse) {
        self.domain = domain
        self.folder = folder
    }

    public func read() throws -> DockContents {
        CFPreferencesAppSynchronize(cfDomain)
        func list(_ key: String) -> CFPropertyList? { CFPreferencesCopyAppValue(key as CFString, cfDomain) }
        guard let apps = list(Self.apps).map(folder.updated) as? [[String: Any]],
              let others = folder.updated(list(Self.others) ?? [] as CFArray) as? [[String: Any]]
        else { throw DockError.unreadable }
        func number(_ key: String) -> Double? { (list(key) as? NSNumber)?.doubleValue }
        return DockContents(apps: apps, others: others, timing: DockTiming(
            hides: CFPreferencesGetAppBooleanValue(Self.hides as CFString, cfDomain, nil),
            delay: number(Self.delay), duration: number(Self.duration),
            // On unless turned off.
            showsIndicators: (list(Self.indicators) as? Bool) ?? true,
            // At the bottom unless it was moved.
            side: (list(Self.side) as? String).flatMap(DockSide.init) ?? .bottom
        // On unless turned off.
        ), showsRecents: (list(Self.recents) as? Bool) ?? true)
    }

    // These are as of the last `read`, which has the system look for changes.

    /// Whether the Dock hides itself.
    public var hides: Bool { CFPreferencesGetAppBooleanValue(Self.hides as CFString, cfDomain, nil) }
    /// Whether items grow under the pointer.
    public var isMagnified: Bool { value(Self.magnifies) as? Bool == true }
    /// Whether windows are minimized into their app's icon, and not to a place of their own at the Dock's right side.
    public var minimizesIntoApps: Bool { value(Self.minimizesIntoApps) as? Bool == true }
    /// How large an item's picture is, in points.
    public var tileSize: Double { value(Self.tileSize) as? Double ?? 64 }
    /// Whether the Dock shows suggested and recent apps. On unless turned off.
    public var showsRecents: Bool { value(Self.recents) as? Bool ?? true }

    private func value(_ key: String) -> CFPropertyList? { CFPreferencesCopyAppValue(key as CFString, cfDomain) }

    public func write(_ contents: DockContents) throws {
        let isLocked = [Self.apps, Self.others].contains { CFPreferencesAppValueIsForced($0 as CFString, cfDomain) }
            || CFPreferencesGetAppBooleanValue("contents-immutable" as CFString, cfDomain, nil)
        guard !isLocked else { throw DockError.managed }
        // Backups and arrangements that wait can be from before this app was renamed.
        CFPreferencesSetAppValue(Self.apps as CFString, FormerName.updated(contents.apps) as CFArray, cfDomain)
        CFPreferencesSetAppValue(Self.others as CFString, contents.others as CFArray, cfDomain)
        if let timing = contents.timing {
            CFPreferencesSetAppValue(Self.hides as CFString, timing.hides as CFBoolean, cfDomain)
            // Removing a value brings back the system's own.
            CFPreferencesSetAppValue(Self.delay as CFString, timing.delay as CFNumber?, cfDomain)
            CFPreferencesSetAppValue(Self.duration as CFString, timing.duration as CFNumber?, cfDomain)
        }
        if let shows = contents.timing?.showsIndicators {
            CFPreferencesSetAppValue(Self.indicators as CFString, shows as CFBoolean, cfDomain)
        }
        if let side = contents.timing?.side {
            CFPreferencesSetAppValue(Self.side as CFString, side.rawValue as CFString, cfDomain)
        }
        guard CFPreferencesAppSynchronize(cfDomain) else { throw DockError.writeFailed }
    }

    /// The Dock only reads its preferences at launch. launchd starts it again right away.
    public func restartDock() throws {
        guard domain == Self.systemDomain else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try process.run()
        process.waitUntilExit()
    }
}
