import AppKit
import DockitCore
import SwiftUI

/// The categories and the other apps, side by side. Whatever is dragged follows the pointer
/// while the rest makes room for it. One gesture covers everything, because a moving app's
/// own view is replaced along the way.
struct Workspace: View {
    let model: DockModel
    let state: WindowState
    @State private var search = ""
    @State private var drag: WorkspaceDrag?
    @State private var cancelledStart: CGPoint?
    @State private var escapeMonitor: Any?
    @State private var keyMonitor: Any?
    @GestureState private var isPressed = false
    @AppStorage("libraryWidth") private var libraryWidth = Workspace.standardLibraryWidth
    @State private var widthBeforeResize: Double?

    private static let standardLibraryWidth = 236.0
    /// Two icons side by side at the least.
    private static let libraryWidths = 180.0...560.0
    /// What the categories keep, however wide the other side is asked to be.
    private static let boardMinWidth = 420.0

    var geometry: WorkspaceGeometry { state.geometry }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if !model.emptyBoardCategories.isEmpty {
                    EmptyCategories(model: model, geometry: geometry, drag: drag, state: state)
                    Divider()
                }
                ScrollView {
                    CategoryBoard(model: model, geometry: geometry, drag: drag, state: state)
                        .background(ScrollViewFinder {
                            geometry.boardScrollView = $0
                            // Not while the views are being updated.
                            Task { state.showAwaited() }
                        })
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                    geometry.boardPane = $0
                }
                .overlay(alignment: .bottom) { selectionBar }
            }
            .frame(minWidth: Self.boardMinWidth)
            Divider().overlay { libraryResizer }
            // Asked first for its width, so that a narrow window takes from here and not from the categories.
            AppLibrary(model: model, geometry: geometry, drag: drag, search: $search)
                .frame(minWidth: Self.libraryWidths.lowerBound, maxWidth: max(libraryWidth, Self.libraryWidths.lowerBound))
                .layoutPriority(1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                    geometry.libraryPane = $0
                }
        }
        .overlay(alignment: .topLeading) { floatingItem }
        .contentShape(.rect)
        .onTapGesture(coordinateSpace: .named(WorkspaceGeometry.root)) { tap(at: $0) }
        .gesture(gesture)
        .coordinateSpace(.named(WorkspaceGeometry.root))
        .onChange(of: isPressed) {
            // The system can end a gesture without `onEnded`, for example when a dialog opens.
            if !isPressed, drag?.isSettling == false { cancel() }
        }
        .onAppear(perform: watchKeys)
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .task(id: drag?.isSettling == false) {
            while drag?.isSettling == false, !Task.isCancelled {
                scrollNearEdge()
                if drag?.pending != nil || drag?.hovered != nil { aim() }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// The line between the two sides, with some room around it to take hold of. Dragging it changes how
    /// wide the other apps are, and two clicks give the usual width back.
    private var libraryResizer: some View {
        Color.clear
            .frame(width: 9)
            .contentShape(.rect)
            .resizePointer()
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named(WorkspaceGeometry.root))
                    .onChanged { value in
                        // From what shows, which is less than what was asked for in a narrow window.
                        let start = widthBeforeResize ?? geometry.libraryPane.width
                        widthBeforeResize = start
                        let room = geometry.boardPane.width + geometry.libraryPane.width - Self.boardMinWidth
                        let most = max(Self.libraryWidths.lowerBound, min(Self.libraryWidths.upperBound, room))
                        libraryWidth = min(max(start - value.translation.width, Self.libraryWidths.lowerBound), most)
                    }
                    .onEnded { _ in widthBeforeResize = nil }
            )
            .onTapGesture(count: 2) { withAnimation(.snappy(duration: 0.2)) { libraryWidth = Self.standardLibraryWidth } }
            .accessibilityHidden(true)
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

    // MARK: Selection

    /// The commands for the selected apps, over the bottom of the board while there are any.
    @ViewBuilder
    private var selectionBar: some View {
        let isShown = drag == nil && !model.selectedTiles.isEmpty
        ZStack {
            if isShown {
                SelectionBar(model: model)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WorkspaceGeometry.root)) } action: {
                        geometry.selectionBar = $0
                    }
                    .onDisappear { geometry.selectionBar = .zero }
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: isShown)
    }

    private func watchKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKey(event) ? nil : event
        }
    }

    /// Keys for the selected apps. Not while something is dragged or text is typed, and not in another window.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard drag == nil, let window = geometry.boardScrollView?.window, event.window === window,
              window.attachedSheet == nil, !(window.firstResponder is NSText) else { return false }
        let keys = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let hasSelection = !model.selectedTiles.isEmpty
        switch (event.keyCode, keys) {
        // Delete, with or without Command, and forward delete.
        case (51, []), (51, .command), (117, []):
            guard hasSelection else { return false }
            withAnimation(.snappy) { model.remove(tileIDs: model.selectedTiles.map(\.id)) }
        case (123, []) where hasSelection: show(model.stepSelection(by: -1))
        case (124, []) where hasSelection: show(model.stepSelection(by: 1))
        case (126, []) where hasSelection: show(model.stepSelection(byCategories: -1))
        case (125, []) where hasSelection: show(model.stepSelection(byCategories: 1))
        case (53, []) where hasSelection: model.clearSelection()
        // Command-A.
        case (0, .command): model.selectAll()
        default: return false
        }
        return true
    }

    private func show(_ id: String?) {
        if let id { geometry.showCell(id) }
    }

    /// A click selects the app under it: alone, or with Command or Shift held, along with others.
    /// Anywhere else it deselects everything.
    private func tap(at point: CGPoint) {
        guard !geometry.selectionBar.contains(point) else { return }
        model.endRenaming()
        guard case .app(let tile)? = item(at: point)?.0, model.placement[tile.id] != nil else {
            return model.clearSelection()
        }
        let keys = NSApp.currentEvent?.modifierFlags ?? []
        model.select(tile.id, keys.contains(.command) ? .toggle : keys.contains(.shift) ? .extend : .replace)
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
        // The bar with commands is over the board, and nothing under it is meant.
        guard !geometry.selectionBar.contains(point) else { return nil }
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
        // A selected app takes the other selected ones along. Any other app becomes the selection.
        var followers: [String] = []
        if case .app(let tile) = item, model.placement[tile.id] != nil {
            if model.selection.contains(tile.id) {
                followers = model.selectedTiles.map(\.id).filter { $0 != tile.id }
            } else {
                model.select(tile.id)
            }
        } else {
            model.clearSelection()
        }
        model.beginDrag()
        drag = WorkspaceDrag(
            item: item, startedInDock: geometry.boardPane.contains(point), startLocation: point, startFrame: frame,
            slots: model.boardCategories.map { geometry.cards[$0.id] ?? .null },
            heights: geometry.cards.mapValues(\.height), pointer: point, origin: frame.origin
        )
        drag?.followers = followers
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
                // On an icon, the two only merge once the pointer has stayed there. Passing over it,
                // or dropping early, is a move to the nearer side.
                let hovered = mergeTarget(for: tile.id, at: drag.pointer)
                var target: String?
                if hovered != drag.hovered?.target {
                    self.drag?.hovered = hovered.map { ($0, .now) }
                } else if let since = drag.hovered?.since, since.duration(to: .now) >= WorkspaceDrag.mergeDelay {
                    target = hovered
                }
                if target != drag.mergeTarget { self.drag?.mergeTarget = target }
                guard target == nil, let landing = landing(for: tile.id, at: drag.pointer) else {
                    if drag.pending != nil { self.drag?.pending = nil }
                    return
                }
                // Wait a moment before others make room. On an icon they stay until the drop: the app
                // under the pointer must not get out of the way while it may still be merged with.
                if drag.pending?.landing != landing {
                    self.drag?.pending = (landing, .now)
                } else if hovered == nil, let since = drag.pending?.since, since.duration(to: .now) >= .milliseconds(120) {
                    self.drag?.pending = nil
                    preview(landing, of: tile.id)
                }
            case .group(let group):
                if let chip = emptyCategory(at: drag.pointer) {
                    let current = model.settings.groups.first { $0.id == group.id }?.category
                    if current != chip.id { model.previewMove(group.id, to: chip.id, before: nil) }
                    return
                }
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
                self.drag?.hovered = nil
            } else if let id = drag.appID, let landing = drag.pending?.landing {
                preview(landing, of: id)
            }
            if let id = drag.appID, !drag.followers.isEmpty { model.previewFollowers(drag.followers, of: id) }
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

/// What can be done with the selected apps, all of them at once.
private struct SelectionBar: View {
    let model: DockModel

    var body: some View {
        let ids = model.selectedTiles.map(\.id)
        let count = ids.count
        HStack(spacing: 10) {
            Text("已選 \(count) 個 app").font(.callout.weight(.medium)).monospacedDigit()
            Menu("移到") {
                ForEach(model.categories) { category in
                    Button(category.name, systemImage: category.symbol) { model.move(tileIDs: ids, to: category.id) }
                }
            }
            .fixedSize()
            Button("合成子群組") { model.group(tileIDs: ids) }
                .help("把所選的 app 放進一個新的子群組（⌘G）")
            Button("從 Dock 移除") { model.remove(tileIDs: ids) }
                .help("從 Dock 移除所選的 app（⌫）")
            Button("取消選取", systemImage: "xmark") { model.clearSelection() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("取消選取（Esc）")
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(.primary.opacity(0.12)) }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

private extension View {
    /// The pointer for moving a line between two columns.
    @ViewBuilder
    func resizePointer() -> some View {
        if #available(macOS 15, *) {
            pointerStyle(.columnResize)
        } else {
            onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
        }
    }
}
