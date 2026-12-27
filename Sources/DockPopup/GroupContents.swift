import Foundation

/// What a group's app in the Dock shows. Kept in its Resources folder.
public struct GroupContents: Codable, Equatable {
    public struct App: Codable, Equatable {
        public let name: String
        public let path: String
        public let bundleIdentifier: String?

        public init(name: String, path: String, bundleIdentifier: String?) {
            self.name = name
            self.path = path
            self.bundleIdentifier = bundleIdentifier
        }
    }

    public static let fileName = "group.plist"
    public let name: String
    public let apps: [App]

    public init(name: String, apps: [App]) {
        self.name = name
        self.apps = apps
    }
}
