import AppKit
import DockitCore
import SwiftUI

/// Where things are. Not observed: only drags read it.
/// Items are measured within their scrolling content, so the values hold while it scrolls.
@MainActor
final class WorkspaceGeometry {
    nonisolated static let root = "workspace"
    nonisolated static let board = "board"
    nonisolated static let library = "library"

    var cards: [String: CGRect] = [:]
    var cells: [String: CGRect] = [:]
    var groups: [String: CGRect] = [:]
    /// The targets for empty categories. In the workspace, since they do not scroll.
    var chips: [String: CGRect] = [:]
    var libraryCells: [String: CGRect] = [:]

    // The visible parts, in the workspace.
    var boardPane = CGRect.zero
    var libraryPane = CGRect.zero
    var libraryList = CGRect.zero
    /// The bar with commands for the selected apps, while it shows.
    var selectionBar = CGRect.zero
    weak var boardScrollView: NSScrollView?
    weak var libraryScrollView: NSScrollView?

    /// How far board content is from the workspace's origin.
    var boardOffset: CGSize { Self.offset(boardPane, boardScrollView) }
    var libraryOffset: CGSize { Self.offset(libraryList, libraryScrollView) }

    /// Scrolls the board until an app is in view, with some room around it.
    func showCell(_ id: String) {
        guard let cell = cells[id], let scrollView = boardScrollView, let document = scrollView.documentView else { return }
        let visible = scrollView.documentVisibleRect
        let wanted = cell.insetBy(dx: 0, dy: -40)
        guard wanted.minY < visible.minY || wanted.maxY > visible.maxY else { return }
        let y = min(max(cell.midY - visible.height / 2, 0), max(document.frame.height - visible.height, 0))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: visible.minX, y: y))
        } completionHandler: {
            MainActor.assumeIsolated { scrollView.reflectScrolledClipView(scrollView.contentView) }
        }
    }

    private static func offset(_ pane: CGRect, _ scrollView: NSScrollView?) -> CGSize {
        let scrolled = scrollView?.documentVisibleRect.origin ?? .zero
        return CGSize(width: pane.minX - scrolled.x, height: pane.minY - scrolled.y)
    }
}

extension CGPoint {
    static func - (point: CGPoint, offset: CGSize) -> CGPoint {
        CGPoint(x: point.x - offset.width, y: point.y - offset.height)
    }
}

/// Reports the scroll view around it.
struct ScrollViewFinder: NSViewRepresentable {
    let found: (NSScrollView?) -> Void

    final class Finder: NSView {
        var found: ((NSScrollView?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found?(enclosingScrollView)
        }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.found = found
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {
        found(view.enclosingScrollView)
    }
}
