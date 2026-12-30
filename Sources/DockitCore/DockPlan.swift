import Foundation

/// What an arrangement comes to in the Dock: the tiles to write, the helper apps that they point to, and the
/// signature the Dock has with them. All from one walk over the arrangement, so that they always agree.
public struct DockPlan {
    /// Something this app has to make on disk before the Dock can show it.
    public enum Helper {
        case divider(DockDivider), group(DockGroup), folder(DockFolder)
    }

    /// For the app part of the Dock.
    public let apps: [[String: Any]]
    /// For its right side, in front of what its user keeps there.
    public let folders: [[String: Any]]
    /// The dividers first, then the groups, then the folders.
    public let helpers: [Helper]
    /// The same as `DockContents.signature(folders:)` of the Dock once this is written and the helpers are there.
    public let signature: [String]

    /// `trailingGap` is in halves of an item, as for `DockLayout.compose`.
    public init(sections: [DockSection], folders: [DockFolder] = [], trailingGap: Int = 0) {
        var dividers: [Helper] = []
        var groups: [Helper] = []
        apps = DockLayout.compose(sections, leads: true, trailingGap: trailingGap) { helper in
            if case .divider = helper { dividers.append(helper) } else { groups.append(helper) }
        }
        self.folders = folders.map(\.raw)
        helpers = dividers + groups + folders.map(Helper.folder)
        signature = DockLayout.signature(apps) + folders.map { DockFolder.signature(id: $0.id) }
    }
}
