import CoreGraphics
import DockPopup
import Foundation

/// All that one look at the Dock tells: where things are in it, how much of it is on the screen, and whether
/// the pointer is about it. Everything drawn for that look goes by the same scene. See `DockWatcher.look(for:)`.
struct DockScene {
    /// When the look began.
    var time: TimeInterval
    /// Where the Dock comes from.
    var edge: DockEdge
    /// Its slide, and where things are. There are two kinds of what is drawn:
    ///
    /// - What has to be on the items for as long as any of the Dock is seen, as the lines, the marks and the
    ///   cover, goes by `places` and `away`.
    /// - What would be seen behind or beside a Dock that leaves, as the colour and the ends, is only there while
    ///   the Dock is `shown`, and goes by `coming`.
    var slide: DockPresence.Look
    /// Whether the Dock hides itself.
    var hides: Bool
    /// Whether its items grow when the pointer is on them, and whether they do now.
    var isMagnified: Bool
    var isGrowing: Bool
    /// Whether it shows suggested and recent apps, and what it is made of. See `BlockLook.drawn`.
    var showsRecents: Bool
    var arrangement: [String]
    /// Whether the Dock is on the screen or called to it, see `DockWatcher.isAbout`.
    var isAbout: Bool
    /// Whether it may be about to come out by itself, see `DockWatcher.isStirred`.
    var isStirred = false
    /// Whether it is out by itself, see `DockAlone`.
    var isAlone = false
    /// Whether it is on the screen with nobody keeping it there, see `DockAlone`: it may be coming by itself.
    var isUnexplained = false
    /// Whether it was called, and comes or is there, see `DockWatcher.isCalled`.
    var isCalled = false

    /// Whether the pointer is at the Dock, or an open group or the system itself keeps the Dock there.
    var isKept: Bool { slide.isKept }

    /// Whether the Dock is there or about to come, for what takes a moment to be ready for it.
    var isNear: Bool { slide.shown != nil || slide.isLeaving || isKept }

    /// Whether what is behind the Dock has to be recorded: only while the Dock is on the screen or was called to it.
    /// Protected films do not play beside a recording. So a pointer that is only where the Dock would be is not
    /// enough, as it is at the buttons of a film that fills the screen, and nor is another app coming to the front.
    /// A Dock that was called comes only for as long as it is kept: once the pointer has left, it was there or never will be.
    var isToRecord: Bool { slide.shown != nil || slide.isLeaving || isCalled && isKept || isUnexplained }
}

/// What the Dock is looked at for, which is mostly what is to be drawn at it, and how closely that has to be.
struct DockNeeds {
    /// The colour behind the Dock follows one that is being picked.
    var hasTint = false
    /// What is drawn that is only there with the Dock: lines and marks.
    var hasLines = false
    /// Whether the Dock is to be in blocks. A cover that is not where the gaps are would lie on the items.
    var hasBlocks = false
    /// Whether the Dock's items may still be moving to new places, after an app has come or gone.
    var isSettling = false
    /// Whether it has gaps to tidy once it has been away for a while: see `GapTidier`. Nothing is drawn for that.
    var hasWrongGaps = false

    /// Whether the Dock has to be looked at at all.
    var any: Bool { hasTint || hasLines || hasBlocks || hasWrongGaps }
    /// Whether what covers it has to follow items that move by themselves.
    var followsItems: Bool { hasBlocks && isSettling }
}

/// When to look at the Dock again. As often as the screen is drawn while it is about to come or go, since a start
/// that is seen late shows as lines that lag behind the Dock, and seldom otherwise, to save energy.
struct DockPace: Equatable {
    var wait: TimeInterval
    /// Whether the look has to come on time. While it does, moves of the pointer need not be heard of.
    var isFast: Bool

    /// `covers` is whether any of the Dock is covered, and `isAppActive` whether this app is in front.
    static func after(_ scene: DockScene, _ needs: DockNeeds, covers: Bool, isAppActive: Bool) -> DockPace {
        // While items grow, all that is asked this often is whether they have moved: see `DockWatcher.hasNews`.
        if scene.isGrowing { return DockPace(wait: 1 / 120, isFast: true) }
        if scene.slide.isSliding { return DockPace(wait: 1 / 60, isFast: true) }
        if needs.any, scene.isStirred { return DockPace(wait: 1 / 60, isFast: true) }
        let isNear = needs.any && scene.hides && scene.isKept
        // With the pointer only resting near a Dock that is away, nothing happens until the pointer moves,
        // which is heard of as it does, unless this app is in front.
        if isNear, scene.isAbout || isAppActive { return DockPace(wait: 1 / 60, isFast: true) }
        // Moves of the pointer are not heard of while this app is in front, so the pointer is looked at instead.
        // A colour being picked is followed as well.
        let isWatching = needs.any && (scene.hides || needs.hasTint) && isAppActive
        if isWatching || covers && needs.followsItems { return DockPace(wait: 1 / 30, isFast: false) }
        // For a Dock that the keyboard calls.
        return DockPace(wait: isNear ? 1 / 10 : 1, isFast: false)
    }
}
