/// What the place after the last app comes to, in front of the apps that are open without a place of their own. What
/// was chosen for it is `DockLook.runningSeparator`, and not always what is there: a Dock that shows suggested and
/// recent apps has a line of its own in that place, and one in blocks is cut there.
public struct RunningPlace: Equatable, Sendable {
    public enum Mark: Equatable, Sendable {
        /// A Dock in blocks is cut there, along with the Dock's own line where it has one.
        case cut
        /// A thin line from this app, in a gap that is left whole.
        case line
        /// The Dock's own line, and nothing from here.
        case docksLine
        /// Nothing but the gap, if that is any wide.
        case nothing
    }

    public let mark: Mark
    /// How wide the gap is that is put there, in halves of an item.
    public let halves: Int
}

extension DockLook {
    /// `showsRecents` is whether the Dock shows suggested and recent apps, and `maySplit` whether it may be in blocks,
    /// which takes a permission. How wide the gap is does not depend on that one.
    public func runningPlace(showsRecents: Bool, maySplit: Bool) -> RunningPlace {
        let chosen = runningSeparator
        let isToCut = splitsDock && chosen.kind == .gap
        if showsRecents {
            // The Dock's line has a place about half an item wide. In one piece it is the separator, and no gap is added.
            // In blocks that place is cut as well, see `DockGeometry.cut(atRecents:)`, so the gap is that much narrower.
            return RunningPlace(mark: isToCut && maySplit ? .cut : .docksLine, halves: isToCut ? max(chosen.halves - 1, 0) : 0)
        }
        let mark: RunningPlace.Mark = switch chosen.kind {
        case .line: .line
        // Where the Dock may not be in blocks, the gap would set nothing apart without a line.
        case .gap where splitsDock: maySplit ? .cut : .line
        case .gap, .divider, .none: .nothing
        }
        return RunningPlace(mark: mark, halves: chosen.halves)
    }
}
