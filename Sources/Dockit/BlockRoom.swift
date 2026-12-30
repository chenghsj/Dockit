import Foundation

/// How far the blocks reach into the gaps between them, and what stays open.
enum BlockRoom {
    /// No less than this is left open of a gap, in points, however much room the blocks want.
    static let leastOpen: CGFloat = 4
    /// How long a small gap is in a Dock with items of 48 points, which is what `open` goes by.
    private static let smallGap: CGFloat = 24

    /// How far a block reaches beyond its items, when that is `share` of a small gap, which is half as long as an item.
    static func reach(taking share: CGFloat, item: CGFloat) -> CGFloat { max(item / 2 * share, 0) }

    /// How much stays open of a gap of so many halves of an item, in items: what the gap is wide, less what the
    /// blocks on both sides take of it. Of a gap that is too narrow for it, about a sixth of a small gap stays open.
    static func open(of halves: Int, padding: Double) -> Double {
        max(Double(halves) - 2 * padding, Double(leastOpen / smallGap)) / 2
    }

    /// The same in the preview, with its items of `size` points. These numbers were chosen by eye, for a small
    /// picture whose items have less room around them. They do not follow the rule above: what a block takes does
    /// not become less in a smaller preview.
    struct Sketch {
        let look: BlockLook
        let size: CGFloat

        /// What a block has beyond its items without any padding, and what it has more with all of it.
        private static let bare: CGFloat = 3
        private static let padded: CGFloat = 16
        /// What the Dock has at its two ends.
        private static let dockEnd: CGFloat = 12
        /// What a gap has at both sides within a bar, as items do.
        private static let side: CGFloat = 6
        private static let leastOpen: CGFloat = 4

        /// How wide a gap of so many halves of an item is, where items have room between them. Still wide enough
        /// to be clicked.
        func blank(_ halves: Int) -> CGFloat { max(size * CGFloat(halves) / 2 - 4, 6) }

        /// The room at the end of a bar where the Dock is cut, at a gap of so many halves: more of it leaves less of
        /// the gap open. With nil, at the end of the Dock. One in blocks has its ends made as near the items as a
        /// cut is, where the cover makes them: see `DockGeometry.cover`.
        func end(at halves: Int?) -> CGFloat {
            let wanted = Self.bare + Self.padded * look.padding
            guard let halves else { return look.roundsEnds ? min(wanted, Self.dockEnd) : Self.dockEnd }
            return min(wanted, (blank(halves) + 2 * Self.side - Self.leastOpen) / 2)
        }

        /// The room at both sides of a gap between two bars. What the blocks take more at their ends, it has less.
        func side(at halves: Int) -> CGFloat { Self.side - end(at: halves) }
    }
}
