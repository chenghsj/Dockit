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
    /// What goes in front of the apps that are open without a place of their own.
    private let running: Separator.Kind
    /// Whether the Dock is cut at its own line in front of the folders and the Trash. A line of the Dock's
    /// own with a gap next to it is under that cut whatever is chosen here: see `DockGeometry.ends`.
    let cutsAtFolders: Bool
    /// Whether the Dock was to be in blocks and may not be, for want of the permission.
    private let isHeldBack: Bool

    init(_ look: DockLook, isAllowed: Bool) {
        isOn = look.splitsDock && isAllowed
        corner = look.blockCorner
        padding = look.blockPadding
        running = look.runningSeparator.kind
        cutsAtFolders = isOn && look.cutsAtFolders
        isHeldBack = look.splitsDock && !isAllowed
    }

    /// The gap in front of the running apps sets them apart, in a block of their own: it is one more
    /// place where a Dock in blocks is cut, and so has no line.
    var cutsAtRunning: Bool { isOn && running == .gap }
    /// Whether a line goes in front of the running apps, in a gap that is left whole: where that was chosen,
    /// and in the gap of a Dock that may not be in blocks, which would set nothing apart without it.
    var drawsRunningLine: Bool { running == .line || running == .gap && isHeldBack }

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
        /// when the apps without a place are set apart: see `Arrangement.trailingGapHalves`.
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
    /// A gap in front of the running apps sets them apart, and so has no line.
    /// `arrangement` is what the Dock is made of, as `DockLayout.signature` gives it.
    func drawn(_ lines: [DockLine], showsRecents: Bool, arrangement: [String]) -> Drawn {
        func isGap(_ item: String) -> Bool { item.hasPrefix("spacer:") && item.hasSuffix("spacer-tile") }
        let cutsRecents = cutsAtRunning && showsRecents
        let splits = isOn && (cutsRecents || arrangement.contains(where: isGap))
        let lines = lines.filter { $0.url != nil || drawsRunningLine }
        return Drawn(
            cutsRecents: cutsRecents, lacksRunningGap: cutsAtRunning && arrangement.last.map { !isGap($0) } == true, splits: splits, covers: splits || roundsEnds || trimsEdge,
            lines: lines, whole: splits ? lines.compactMap(\.path) : []
        )
    }
}

extension DockModel {
    /// Whether a line that is chosen in front of the folders is covered while no app is open that has no place of its
    /// own: see `DockGeometry.ends`.
    var coversFoldersLine: Bool { foldersSeparatorKind == .line && settings.splitsDock && settings.runningSeparator.kind == .gap }

    /// How the blocks will look, with what is chosen.
    var blockLook: BlockLook { BlockLook(settings.look, isAllowed: Permissions.shared.mayRecordScreen) }
}

extension DockLook {
    /// The colour behind the Dock, with its opacity.
    var tint: NSColor? { dockColor.flatMap { NSColor(hex: $0) }?.withAlphaComponent(dockOpacity) }
}
