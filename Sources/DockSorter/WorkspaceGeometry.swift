import AppKit
import DockSorterCore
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
    var chips: [String: CGRect] = [:]
    var libraryCells: [String: CGRect] = [:]

    // The visible parts, in the workspace.
    var boardPane = CGRect.zero
    var libraryPane = CGRect.zero
    var libraryList = CGRect.zero
    weak var boardScrollView: NSScrollView?
    weak var libraryScrollView: NSScrollView?

    /// How far board content is from the workspace's origin.
    var boardOffset: CGSize { Self.offset(boardPane, boardScrollView) }
    var libraryOffset: CGSize { Self.offset(libraryList, libraryScrollView) }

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
