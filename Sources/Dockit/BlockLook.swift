import DockitCore
import Foundation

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
    private let separatesRunning: Bool

    init(_ settings: SorterSettings, isAllowed: Bool) {
        isOn = settings.splitsDock && isAllowed
        corner = settings.blockCorner
        padding = settings.blockPadding
        separatesRunning = settings.separatesRunning
    }

    /// The gap in front of the running apps sets them apart, with all that follows them: it is one more
    /// place where a Dock in blocks is cut, and so has no line.
    var cutsAtRunning: Bool { isOn && separatesRunning }
    /// Whether a line goes in front of the running apps instead.
    var drawsRunningLine: Bool { separatesRunning && !isOn }

    /// A block has no line at its edge, as the corners that the cover makes have none. Items that grow
    /// under the pointer reach across that edge: the cover is cut to them, see `DockGeometry.grown`.
    var trimsEdge: Bool { isOn }
    /// Corners that are rounder than the Dock's own are made at its two ends as well, gaps or not.
    /// So are corners as round as its own while the edge is covered, or they alone would keep the line.
    var roundsEnds: Bool {
        isOn && (corner > SorterSettings.dockCorner || trimsEdge && corner == SorterSettings.dockCorner)
    }
    /// Corners that are less round than the Dock's own need more of its bar at the two ends.
    var squaresEnds: Bool { isOn && corner < SorterSettings.dockCorner }

    /// What the blocks come to on the Dock as it is.
    struct Drawn {
        /// With suggested and recent apps the Dock has a line of its own where those begin, which is cut too
        /// when the apps without a place are set apart: see `DockModel.trailingGapHalves`.
        let cutsRecents: Bool
        /// Whether the Dock is in more than one piece.
        let splits: Bool
        /// Whether anything of the Dock is covered.
        let covers: Bool
        /// The lines that are still drawn.
        let lines: [DockModel.Line]
        /// The items with a gap in front of them that is left whole.
        let whole: [URL]
    }

    /// Only a Dock with gaps can be in blocks. A gap with a thin line in it is left whole, within a block.
    /// The gap in front of the running apps sets them apart, and so has no line.
    /// `arrangement` is what the Dock is made of, as `DockLayout.signature` gives it.
    func drawn(_ lines: [DockModel.Line], showsRecents: Bool, arrangement: [String]) -> Drawn {
        let cutsRecents = cutsAtRunning && showsRecents
        let splits = isOn
            && (cutsRecents || arrangement.contains { $0.hasPrefix("spacer:") && $0.hasSuffix("spacer-tile") })
        let lines = splits ? lines.filter { $0.url != nil } : lines
        return Drawn(
            cutsRecents: cutsRecents, splits: splits, covers: splits || roundsEnds || trimsEdge,
            lines: lines, whole: splits ? lines.compactMap(\.url) : []
        )
    }
}

extension DockModel {
    /// How the blocks will look, with what is chosen.
    var blockLook: BlockLook { BlockLook(settings, isAllowed: DockCover.isAllowed) }
    /// How the blocks look now. `settings` has what is chosen, and waits for "apply".
    var drawnBlockLook: BlockLook { BlockLook(drawn, isAllowed: DockCover.isAllowed) }
}
