import AppKit
import DockitCore

/// Whether the Dock is in blocks, and what that takes: where it is cut, what becomes of its lines, and how
/// its corners are made. Asked with the settings that were last applied for the Dock as it is, and with
/// those that are chosen for the preview and the settings.
struct BlockLook: Equatable {
    /// Whether the Dock is in blocks, which it only is with the permission to record the screen.
    let isOn: Bool
    /// How round the corners of the blocks are, as a share of the Dock's thickness.
    let corner: Double
    /// How far a block reaches beyond its items where the Dock is cut, as a share of a small gap.
    let padding: Double
    /// What is in front of the apps that are open without a place of their own, in a Dock that shows suggested and
    /// recent apps and in one that does not.
    private let runningWithRecents, runningWithout: RunningPlace.Mark
    /// Whether the Dock is cut at its own line in front of the folders and the Trash. A line of the Dock's
    /// own with a gap next to it is under that cut whatever is chosen here: see `DockGeometry.ends`.
    let cutsAtFolders: Bool

    init(_ look: DockLook, isAllowed: Bool) {
        isOn = look.splitsDock && isAllowed
        corner = look.blockCorner
        padding = look.blockPadding
        runningWithRecents = look.runningPlace(showsRecents: true, maySplit: isAllowed).mark
        runningWithout = look.runningPlace(showsRecents: false, maySplit: isAllowed).mark
        cutsAtFolders = isOn && look.cutsAtFolders
    }

    /// The gap in front of the running apps sets them apart, in a block of their own: it is one more
    /// place where a Dock in blocks is cut, and so has no line.
    var cutsAtRunning: Bool { runningWithout == .cut }
    /// What is there. Whether the Dock is cut does not depend on the suggested and recent apps, and a line does.
    func running(showsRecents: Bool) -> RunningPlace.Mark { showsRecents ? runningWithRecents : runningWithout }

    /// A block has no line at its edge, as the corners that the cover makes have none. Items that grow
    /// under the pointer reach across that edge: the cover is cut to them, see `DockGeometry.grown`.
    var trimsEdge: Bool { isOn }
    /// Corners that are rounder than the Dock's own are made at its two ends as well, gaps or not.
    /// So are corners as round as its own while the edge is covered, or they alone would keep the line.
    var roundsEnds: Bool {
        isOn && (corner > DockLook.dockCorner || trimsEdge && corner == DockLook.dockCorner)
    }
    /// Corners that are less round than the Dock's own need more of its bar at the two ends.
    var squaresEnds: Bool { isOn && corner < DockLook.dockCorner }

    /// What the blocks come to on the Dock as it is.
    struct Drawn {
        /// With suggested and recent apps the Dock has a line of its own where those begin, which is cut too
        /// when the apps without a place are set apart: see `RunningPlace`.
        let cutsRecents: Bool
        /// Whether the gap that sets the apps without a place apart is not in the Dock, as with none of them open:
        /// see `AppliedDock.followsExtras`. The last of the other apps are to be a block of their own all the same.
        let lacksRunningGap: Bool
        /// Whether the Dock is cut among its apps. In front of the folders and the Trash it always is: see
        /// `DockGeometry.spaces`.
        let splits: Bool
        /// Whether anything of the Dock is covered.
        let covers: Bool
        /// The lines that are still drawn.
        let lines: [DockLine]
        /// The items with a gap in front of them that is left whole, by their paths.
        let whole: [String]
    }

    /// Only a Dock with gaps can be in blocks. A gap with a thin line in it is left whole, within a block.
    /// The line in front of the running apps is only there where that place has one from this app.
    /// `arrangement` is what the Dock is made of, as `DockLayout.signature` gives it.
    func drawn(_ lines: [DockLine], showsRecents: Bool, arrangement: [String]) -> Drawn {
        func isGap(_ item: String) -> Bool { item.hasPrefix("spacer:") && item.hasSuffix("spacer-tile") }
        let cutsRecents = cutsAtRunning && showsRecents
        let splits = isOn && (cutsRecents || arrangement.contains(where: isGap))
        let lines = lines.filter { $0.url != nil || running(showsRecents: showsRecents) == .line }
        return Drawn(
            cutsRecents: cutsRecents, lacksRunningGap: cutsAtRunning && arrangement.last.map { !isGap($0) } == true,
            splits: splits, covers: splits || roundsEnds || trimsEdge,
            lines: lines, whole: splits ? lines.compactMap(\.path) : []
        )
    }
}

extension DockModel {
    /// Whether a line that is chosen in front of the folders is covered while no app is open that has no place of its
    /// own: see `DockGeometry.ends`. Suggested and recent apps are between the two places, which are then never one.
    var coversFoldersLine: Bool {
        foldersSeparatorKind == .line && !applied.showsRecents
            && settings.look.runningPlace(showsRecents: false, maySplit: true).mark == .cut
    }

    /// How the blocks will look, with what is chosen.
    var blockLook: BlockLook { BlockLook(settings.look, isAllowed: Permissions.shared.mayRecordScreen) }

    /// What is chosen in front of the running apps, as it will be on this Dock.
    var runningPlace: RunningPlace {
        settings.look.runningPlace(showsRecents: applied.showsRecents, maySplit: Permissions.shared.mayRecordScreen)
    }
}

extension DockLook {
    /// The colour behind the Dock, with its opacity.
    var tint: NSColor? { dockColor.flatMap { NSColor(hex: $0) }?.withAlphaComponent(dockOpacity) }
}
