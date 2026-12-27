import AppKit
import DockSorterCore
import SwiftUI

/// The categories and the other apps, side by side. Whatever is dragged follows the pointer
/// while the rest makes room for it. One gesture covers everything, because a moving app's
/// own view is replaced along the way.
struct Workspace: View {
    let model: DockModel
    let edit: (DockCategory) -> Void
    @State var geometry: WorkspaceGeometry
    @State private var search = ""
    @State private var drag: WorkspaceDrag?
    @State private var cancelledStart: CGPoint?
    @State private var escapeMonitor: Any?
    @GestureState private var isPressed = false

    init(model: DockModel, geometry: WorkspaceGeometry = WorkspaceGeometry(), edit: @escaping (DockCategory) -> Void) {
        self.model = model
        self.edit = edit
        _geometry = State(initialValue: geometry)
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                CategoryBoard(model: model, geometry: geometry, drag: drag, edit: edit)
                    .background(ScrollViewFinder { geometry.boardScrollView = $0 })
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                geometry.boardPane = $0
            }
            Divider()
            AppLibrary(model: model, geometry: geometry, drag: drag, search: $search)
                .frame(width: 236)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                    geometry.libraryPane = $0
                }
        }
        .overlay(alignment: .topLeading) { floatingItem }
        .contentShape(.rect)
        .onTapGesture { model.endRenaming() }
        .gesture(gesture)
        .coordinateSpace(.named(WorkspaceGeometry.root))
        .onChange(of: isPressed) {
            // The system can end a gesture without `onEnded`, for example when a dialog opens.
            if !isPressed, drag?.isSettling == false { cancel() }
        }
        .task(id: drag?.isSettling == false) {
            while drag?.isSettling == false, !Task.isCancelled {
                scrollNearEdge()
                if drag?.pending != nil { aim() }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    @ViewBuilder
    private var floatingItem: some View {
        if let drag {
            FloatingItem(model: model, drag: drag)
                .offset(x: drag.origin.x, y: drag.origin.y)
                // Stay right under the pointer while everything around it animates.
                .transaction { if !drag.isSettling { $0.animation = nil } }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: Gesture

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(WorkspaceGeometry.root))
            .updating($isPressed) { _, state, _ in state = true }
            .onChanged { value in
                guard value.startLocation != cancelledStart else { return }
                if drag?.startLocation != value.startLocation { begin(at: value.startLocation) }
                guard drag != nil else { return }
                drag?.move(to: value.location)
                aim()
            }
            .onEnded { _ in settle() }
    }

    private func item(at point: CGPoint) -> (WorkspaceDrag.Item, CGRect)? {
        if geometry.libraryList.contains(point) {
            let offset = geometry.libraryOffset
            return model.library(matching: search).lazy.compactMap { tile in
                geometry.libraryCells[tile.id].map { (.app(tile), $0.offsetBy(dx: offset.width, dy: offset.height)) }
            }.first { $0.1.contains(point) }
        }
        guard geometry.boardPane.contains(point) else { return nil }
        let offset = geometry.boardOffset
        let place = point - offset
        if let tile = model.tiles.first(where: { geometry.cells[$0.id]?.contains(place) ?? false }) {
            return (.app(tile), (geometry.cells[tile.id] ?? .zero).offsetBy(dx: offset.width, dy: offset.height))
        }
        if let group = model.boardCategories.lazy.flatMap({ model.groups(in: $0.id) })
            .first(where: { AppGroupBox<EmptyView>.isHeader(place, of: geometry.groups[$0.id]) }) {
            return (.group(group), (geometry.groups[group.id] ?? .zero).offsetBy(dx: offset.width, dy: offset.height))
        }
        if let category = model.boardCategories.first(where: { CategoryCard.isHeader(place, of: geometry.cards[$0.id]) }) {
            return (.category(category),
                    (geometry.cards[category.id] ?? .zero).offsetBy(dx: offset.width, dy: offset.height))
        }
        return nil
    }

    private func begin(at point: CGPoint) {
        finish()
        guard let (item, frame) = item(at: point) else { return }
        model.beginDrag()
        drag = WorkspaceDrag(
            item: item, startedInDock: geometry.boardPane.contains(point), startLocation: point, startFrame: frame,
            slots: model.boardCategories.map { geometry.cards[$0.id] ?? .null },
            heights: geometry.cards.mapValues(\.height), pointer: point, origin: frame.origin
        )
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            cancel()
            return nil
        }
    }

    /// Previews the drop at the pointer. Anywhere else, the last preview stays.
    private func aim() {
        guard let drag else { return }
        withAnimation(.snappy(duration: 0.25)) {
            switch drag.item {
            case .app(let tile):
                let target = mergeTarget(for: tile.id, at: drag.pointer)
                if target != drag.mergeTarget { self.drag?.mergeTarget = target }
                guard target == nil, let landing = landing(for: tile.id, at: drag.pointer) else {
                    if drag.pending != nil { self.drag?.pending = nil }
                    return
                }
                // Wait a moment before others make room. Otherwise the app that the pointer
                // is heading for would get out of the way, and could not be merged with.
                if drag.pending?.landing != landing {
                    self.drag?.pending = (landing, .now)
                } else if let since = drag.pending?.since, since.duration(to: .now) >= .milliseconds(120) {
                    self.drag?.pending = nil
                    preview(landing, of: tile.id)
                }
            case .group(let group):
                guard geometry.boardPane.contains(drag.pointer) else { return }
                aim(group.id, ofGroupAt: drag.pointer - geometry.boardOffset)
            case .category(let category):
                var order = model.boardCategories.map(\.id)
                guard geometry.boardPane.contains(drag.pointer), let from = order.firstIndex(of: category.id),
                      let to = WorkspaceDrag.slot(at: drag.pointer - geometry.boardOffset, in: drag.slots),
                      from != to else { return }
                order.remove(at: from)
                order.insert(category.id, at: to)
                model.previewCategoryOrder(order)
            }
        }
    }

    private func preview(_ landing: WorkspaceDrag.Landing, of id: String) {
        if let category = landing.category, landing.group == nil {
            model.previewMove(tileID: id, to: category, before: landing.next)
        } else if let category = landing.category {
            model.previewMove(tileID: id, to: category, group: landing.group, at: landing.index)
        } else {
            model.previewRemoval(tileID: id)
        }
    }

    /// Slides the item into its new place, then puts it down.
    private func settle() {
        guard let drag, !drag.isSettling else { return }
        removeEscapeMonitor()
        var landing: CGRect?
        withAnimation(.snappy(duration: 0.25)) {
            if let id = drag.appID, let target = drag.mergeTarget {
                let board = geometry.boardOffset
                landing = geometry.cells[target]?.offsetBy(dx: board.width, dy: board.height)
                model.previewMerge(tileID: id, with: target)
                self.drag?.mergeTarget = nil
            } else if let id = drag.appID, let landing = drag.pending?.landing {
                preview(landing, of: id)
            }
            model.endDrag()
        }
        self.drag?.isSettling = true
        Task {
            // Let the others take their final places first, to know where this one goes.
            try? await Task.sleep(for: .milliseconds(20))
            guard self.drag?.startLocation == drag.startLocation else { return }
            guard let target = landing ?? landingFrame(of: drag.item) else { return finish() }
            withAnimation(.snappy(duration: 0.2)) {
                self.drag?.origin = CGPoint(x: target.midX - drag.startFrame.width / 2, y: target.minY)
            } completion: {
                if self.drag?.startLocation == drag.startLocation { finish() }
            }
        }
    }

    private func cancel() {
        guard let drag, !drag.isSettling else { return }
        cancelledStart = drag.startLocation
        withAnimation(.snappy(duration: 0.25)) { model.cancelDrag() }
        finish()
    }

    private func finish() {
        removeEscapeMonitor()
        guard drag != nil else { return }
        // Only needed when a new drag starts early. Otherwise the drag has already ended.
        model.endDrag()
        drag = nil
        withAnimation(.snappy(duration: 0.25)) { model.releaseBoard() }
    }

    private func removeEscapeMonitor() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    private func scrollNearEdge() {
        let pane = geometry.boardPane
        guard let drag, let scrollView = geometry.boardScrollView, let document = scrollView.documentView,
              drag.pointer.x >= pane.minX, drag.pointer.x <= pane.maxX else { return }
        let edge = 40.0
        let speed = if drag.pointer.y < pane.minY + edge {
            max(drag.pointer.y - pane.minY - edge, -edge) / 4
        } else if drag.pointer.y > pane.maxY - edge {
            min(drag.pointer.y - pane.maxY + edge, edge) / 4
        } else {
            0.0
        }
        let visible = scrollView.documentVisibleRect
        let y = min(max(visible.minY + speed, 0), max(document.frame.height - visible.height, 0))
        guard abs(y - visible.minY) >= 0.5 else { return }
        scrollView.contentView.scroll(to: NSPoint(x: visible.minX, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        aim()
    }
}
