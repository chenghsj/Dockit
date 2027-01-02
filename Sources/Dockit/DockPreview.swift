import AppKit
import DockitCore
import SwiftUI

/// The whole Dock as it will look: Finder, the apps, then folders and the Trash.
/// In one piece, or in blocks when the app makes the Dock look that way.
struct DockPreview: View {
    let model: DockModel
    let state: WindowState

    private static let finder = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
    private static let trash = NSImage(named: NSImage.trashEmptyName) ?? NSImage()

    /// The line under the strip is this high whatever is in it, so that what is below stays in place.
    private static let lineHeight: CGFloat = 16

    @Environment(\.displayScale) private var displayScale

    /// How the blocks will look, with what is chosen.
    private var look: BlockLook { model.blockLook }
    private var isSplit: Bool { look.isOn }
    /// The category whose separator is being chosen. Kept here and not with the place between the categories,
    /// which is another view once a choice puts the category in the block before it, or takes it out.
    @State private var openGap: String?
    /// The same for the two places after the last app.
    @State private var openEnd: EndPlace?

    /// Drawn for exactly this size. Scaled down from a larger picture, a thin line turns into a faint blur,
    /// and changes to its color or thickness can hardly be seen.
    private func dividerImage(before category: DockCategory, size: CGFloat) -> NSImage {
        HelperApps.dividerIcon(
            model.settings.dividerStyle, before: category, points: size, sizes: [Int((size * displayScale).rounded())]
        )
    }

    /// Matches the Dock, where a divider or large gap takes the room of a whole app.
    /// A click on it chooses what goes there, for this one place.
    @ViewBuilder
    private func gap(before category: DockCategory, size: CGFloat) -> some View {
        // A place that is no longer this category's closes on its own, which is not for the category to follow.
        let isCut = model.pieces.isCut(before: category.id)
        let isOpen = Binding { openGap == category.id } set: { isOpen in
            if isOpen {
                openGap = category.id
            } else if openGap == category.id, isCut == model.pieces.isCut(before: category.id) {
                openGap = nil
            }
        }
        GapButton(model: model, category: category, height: size, isOpen: isOpen) {
            let separator = model.separator(before: category.id)
            let width = room(size).blank(separator.halves)
            switch separator.kind {
            // Still wide enough to be clicked.
            case .none: Color.clear.frame(width: 6, height: size)
            case .line: thinLine(separator, before: category, size: size)
            case .gap: Color.clear.frame(width: width, height: size)
            case .divider:
                // The real icon, which fills a whole place in the Dock.
                Image(nsImage: dividerImage(before: category, size: size))
                    .resizable().frame(width: size, height: size).accessibilityHidden(true)
            }
        }
    }

    /// A thin line in its gap.
    private func thinLine(_ separator: Separator, before category: DockCategory, size: CGFloat) -> some View {
        let width = room(size).blank(separator.halves)
        return Image(nsImage: dividerImage(before: category, size: size))
            .resizable().frame(width: size, height: size)
            // As far from the middle as in the Dock, where it stays clear of the items on both sides.
            .offset(x: (separator.position - 0.5) * max(width - 6, 0))
            .frame(width: width).accessibilityHidden(true)
    }

    var body: some View {
        VStack(spacing: 8) {
            // Shrinks to fit like the real Dock, and scrolls only when that is not enough.
            ViewThatFits(in: .horizontal) {
                strip(size: 44)
                strip(size: 32)
                strip(size: 24)
                ScrollView(.horizontal) { strip(size: 24).padding(.horizontal, 20) }
            }
            if let sorting = model.sorting {
                SortingProgress(sorting: sorting) { model.cancelSorting() }.frame(height: Self.lineHeight)
            } else {
                HStack(spacing: 10) {
                    let count = model.changeCount
                    Text(model.hasChanges ? "預覽：有 \(count) 處尚未套用" : "與目前的 Dock 相同")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                    if model.canDiscard {
                        Button("放棄變更") { model.discardChanges() }
                            .buttonStyle(.link)
                            .help("回到目前 Dock 的樣子，可以用 ⌘Z 還原")
                    }
                }
                .frame(height: Self.lineHeight)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private func strip(size: CGFloat) -> some View {
        let pieces = model.pieces.pieces
        let room = room(size)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(zip(pieces, pieces.dropFirst().map(\.cut) + [nil])), id: \.0.id) { piece, next in
                // Between two blocks, where the Dock is not seen.
                if let cut = piece.cut {
                    gap(at: cut.place, size: size).padding(.top, 8).padding(.horizontal, room.side(at: cut.halves))
                }
                bar(leading: room.end(at: piece.cut?.halves), trailing: room.end(at: next?.halves), size: size) {
                    items(of: piece, size: size)
                }
            }
        }
    }

    @ViewBuilder
    private func gap(at place: DockPieces.Cut.Place, size: CGFloat) -> some View {
        switch place {
        case .category(let category): gap(before: category, size: size)
        case .end(let place): endGap(place, size: size)
        }
    }

    /// What is on one piece of the bar. The place that it is cut at is not on it.
    @ViewBuilder
    private func items(of piece: DockPieces.Piece, size: CGFloat) -> some View {
        // Not there at all when it is empty, as it would take room.
        if piece.hasFinder || !piece.categories.isEmpty {
            HStack(alignment: .top, spacing: 4) {
                if piece.hasFinder { icon(Self.finder, localized("Finder（固定在最左邊）"), size) }
                ForEach(piece.categories) { category in
                    // The place after the Finder can be chosen like those between categories.
                    if category.id != piece.categories.first?.id || piece.hasFinder { gap(before: category, size: size) }
                    // A block of one category already shows which apps are in it.
                    icons(of: category, size: size, isQuiet: isSplit && piece.categories.count == 1)
                }
            }
        }
        if piece.hasRunning {
            // As near the items on both sides as the places between the categories are.
            if piece.cut?.place != .end(.running) { endGap(.running, size: size).padding(.horizontal, -4) }
            running(size: size)
        }
        if piece.hasFolders {
            if piece.cut?.place != .end(.folders) { endGap(.folders, size: size) }
            folders(size: size)
        }
    }

    private func room(_ size: CGFloat) -> BlockRoom.Sketch { BlockRoom.Sketch(look: look, size: size) }

    /// How round the corners of a bar that is `height` high are: as in a Dock in one piece, or for blocks
    /// from square to half circles.
    private func corner(height: CGFloat) -> CGFloat {
        let own = DockLook.dockCorner
        let corner = isSplit ? look.corner : own
        guard corner > own else { return 18 * corner / own }
        return 18 + max(height / 2 - 18, 0) * (corner - own) / (DockLook.blockCorners.upperBound - own)
    }

    /// A piece of the Dock's bar with `items` on it, and so much room at its two ends.
    /// The ends of a Dock in one piece have more than those of a block.
    private func bar(leading: CGFloat, trailing: CGFloat, size: CGFloat, @ViewBuilder items: () -> some View) -> some View {
        // In one piece the bar is as high as with the line under a category, which not every part of it has.
        // In blocks the line lies in the room under the items, as the real Dock has no line there.
        let lineRoom: CGFloat = isSplit ? 0 : 11
        let corner = corner(height: size + lineRoom + 16)
        return HStack(alignment: .top, spacing: 8) { items() }
            .frame(minHeight: size + lineRoom, alignment: .top)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: corner))
            // Behind the bar, like the colour behind the real Dock.
            .background(Color(nsColor: model.dockTint ?? .clear), in: .rect(cornerRadius: corner))
    }

    private func icons(of category: DockCategory, size: CGFloat, isQuiet: Bool) -> some View {
        underlined(category, isQuiet: isQuiet) {
            ForEach(model.items(in: category.id)) { item in
                switch item {
                case .tile(let tile): app(tile, size)
                case .group(let group):
                    let members = model.tiles(in: group)
                    if let first = members.first {
                        icon(model.icon(for: group, in: category), String(localized: "\(group.name)（子群組）", bundle: .shown), size)
                            .overlay { ring(members.contains { model.selection.contains($0.id) }, size) }
                            .sortedDot(marks(members), iconSize: size)
                            .onTapGesture {
                                // Its apps, which are what can be selected.
                                model.selection = Set(members.map(\.id))
                                model.selectionAnchor = first.id
                                state.show(first.id)
                            }
                    }
                }
            }
        }
    }

    /// One of the two places after the last app, as it was chosen. A click on it chooses, where there is a
    /// choice: a Dock in one piece has its own line in front of the folders, and that is all.
    @ViewBuilder
    private func endGap(_ place: EndPlace, size: CGFloat) -> some View {
        let isOpen = Binding { openEnd == place } set: { openEnd = $0 ? place : openEnd == place ? nil : openEnd }
        if place == .folders, !isSplit {
            line(size)
        } else {
            EndGapButton(model: model, place: place, isOpen: isOpen) {
                if place == .running {
                    runningGap(size: size)
                } else if model.foldersSeparatorKind == .gap {
                    Color.clear.frame(width: room(size).blank(DockPieces.ownLine), height: size)
                } else {
                    line(size).frame(width: 12)
                }
            }
        }
    }

    /// What is in front of the apps that are open without a place in the Dock.
    @ViewBuilder
    private func runningGap(size: CGFloat) -> some View {
        let running = model.settings.runningSeparator
        if model.applied.showsRecents, !look.cutsAtRunning {
            // With suggested and recent apps the Dock has its own line there, and no gap is put next to it: see
            // `Arrangement.trailingGapHalves`.
            line(size).frame(width: 12)
        } else if look.drawsRunningLine {
            // In the colour of the category that the Dock has it in: see `Arrangement.drawing`.
            thinLine(running, before: .other, size: size)
        } else {
            // Without a gap still wide enough to be clicked.
            Color.clear.frame(width: running.isGap ? room(size).blank(running.halves) : 6, height: size)
        }
    }

    /// Where the apps that are open without a place in the Dock go.
    private func running(size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * 0.22)
            .strokeBorder(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            .frame(width: size * 0.8, height: size * 0.8).frame(width: size, height: size)
            .help("開著但沒有固定在 Dock 上的 app 會出現在這裡")
    }

    /// The folders and the Trash, which are a block of their own in a Dock in blocks.
    @ViewBuilder
    private func folders(size: CGFloat) -> some View {
        ForEach(model.collapsedCategories) { category in
            // In blocks the folder's own icon is enough.
            underlined(category, isQuiet: isSplit) {
                icon(model.folderIcon(for: category), String(localized: "\(category.name)（資料夾）", bundle: .shown), size)
                    .sortedDot(marks(model.tiles(in: category.id)), iconSize: size)
                    .onTapGesture { state.info = (category.id, .preview) }
            }
        }
        ForEach(model.others) { tile in icon(model.icon(for: tile), tile.label, size) }
        icon(Self.trash, localized("垃圾桶"), size)
    }

    private func icon(_ image: NSImage, _ name: String, _ size: CGFloat) -> some View {
        Image(nsImage: image).resizable().frame(width: size, height: size).help(name).accessibilityLabel(name)
    }

    private func line(_ size: CGFloat) -> some View {
        Rectangle().fill(Color(white: 0.5, opacity: 0.6)).frame(width: 1, height: size * 0.7).frame(height: size)
    }

    /// An app in the preview. A click selects it and shows it on the board below.
    private func app(_ tile: DockTile, _ size: CGFloat) -> some View {
        let select = {
            let keys = NSApp.currentEvent?.modifierFlags ?? []
            model.select(tile.id, keys.contains(.command) ? .toggle : keys.contains(.shift) ? .extend : .replace)
            state.show(tile.id)
        }
        return icon(model.icon(for: tile), model.title(of: tile), size)
            .sortedDot(model.sortedMove(of: tile.id) != nil, iconSize: size)
            .overlay { ring(model.selection.contains(tile.id), size) }
            .askedAbout(model.sorting?.id == tile.id, cornerRadius: size * 0.26, outset: 3)
            .onTapGesture(perform: select)
            // An image has no press of its own for VoiceOver.
            .accessibilityAction(.default, select)
    }

    private func marks(_ tiles: [DockTile]) -> Bool { tiles.contains { model.sortedMove(of: $0.id) != nil } }

    @ViewBuilder
    private func ring(_ isSelected: Bool, _ size: CGFloat) -> some View {
        if isSelected {
            RoundedRectangle(cornerRadius: size * 0.26).strokeBorder(Color.accentColor, lineWidth: 2).padding(-2)
        }
    }

    private func underlined(_ category: DockCategory, isQuiet: Bool, @ViewBuilder icons: () -> some View) -> some View {
        Underlined(model: model, state: state, category: category, isInBlock: isSplit, isQuiet: isQuiet, icons: icons)
    }
}

/// A category's part of the preview, with a line in the category's color under it.
/// A click on the line opens the category's settings.
private struct Underlined<Icons: View>: View {
    let model: DockModel
    let state: WindowState
    let category: DockCategory
    /// Whether the Dock is in blocks. The line then lies in the room under the items and takes none of its own.
    let isInBlock: Bool
    /// Whether the line shows only while the pointer is on the category, or its settings are open.
    let isQuiet: Bool
    @ViewBuilder let icons: Icons
    @State private var isHovered = false
    @State private var isLineHovered = false

    private var isShown: Bool { !isQuiet || isHovered || state.showsInfo(of: category.id, .preview) }

    /// How high the line's part is, which is all of the room under the items of a block.
    private var room: CGFloat { isInBlock ? 8 : 9 }

    var body: some View {
        VStack(spacing: isInBlock ? 0 : 2) {
            HStack(spacing: 4) { icons }
            Button { state.info = (category.id, .preview) } label: {
                Capsule().fill(category.color.color).frame(height: isLineHovered ? 4 : 2)
                    // Clear of the round corners of a block.
                    .padding(.horizontal, isInBlock ? 4 : 0)
                    .opacity(isShown ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: isShown)
                    .frame(height: room)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isLineHovered = $0 }
            .help("「\(category.name)」的設定")
            .accessibilityLabel("「\(category.name)」的設定")
            .categoryInfo(category, at: .preview, model: model, state: state, arrowEdge: .bottom)
        }
        .fixedSize()
        // The line too, so that it stays while the pointer goes down to it.
        .onHover { isHovered = $0 }
        .padding(.bottom, isInBlock ? -room : 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(category.name)
    }
}

/// One of the two places after the last app in the preview. A click on it chooses what goes there.
private struct EndGapButton<Content: View>: View {
    let model: DockModel
    let place: EndPlace
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button { isOpen = true } label: {
            content
                .background(.primary.opacity(isHovered || isOpen ? 0.14 : 0), in: .rect(cornerRadius: 4))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(place == .running ? "沒有固定的執行中 app 前面的分隔，點一下更改" : "資料夾和垃圾桶前面的分隔，點一下更改")
        .accessibilityLabel(place == .running ? "沒有固定的執行中 app 前面的分隔" : "資料夾和垃圾桶前面的分隔")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(place.name).font(.headline)
                EndSeparatorPicker(model: model, place: place, isList: true)
                Group {
                    if place == .folders {
                        Text("間隔會蓋掉 Dock 自己的線，資料夾和垃圾桶自成一塊。")
                        if model.coversFoldersLine { Text("只開著固定在 Dock 上的 app 時，這條線也會蓋掉。") }
                    } else {
                        if let note = model.runningNote { Text(note) }
                        if model.settings.splitsDock { Text("間隔處斷開，細線和無則連成一塊。") }
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 260, alignment: .leading)
            .padding(14)
        }
    }
}

/// The place between two categories in the preview. A click chooses what goes there.
private struct GapButton<Content: View>: View {
    let model: DockModel
    let category: DockCategory
    let height: CGFloat
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content
    @State private var isHovered = false

    /// The first category has the Finder before it.
    private var isFirst: Bool { category.id == model.expandedCategories.first?.id }

    var body: some View {
        Button { isOpen = true } label: {
            content
                .background(.primary.opacity(isHovered || isOpen ? 0.14 : 0), in: .rect(cornerRadius: 4))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isFirst ? "Finder 後面的分隔，點一下更改" : "「\(category.name)」前面的分隔，點一下更改")
        .accessibilityLabel(isFirst ? "Finder 後面的分隔" : "「\(category.name)」前面的分隔")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(isFirst ? "Finder 後面" : "「\(category.name)」前面").font(.headline)
                SeparatorPicker(model: model, category: category, title: String(localized: "「\(category.name)」前面", bundle: .shown),
                                isList: true)
                if model.settings.splitsDock {
                    Text("間隔處斷開，細線、寬線和無則連成一塊。").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }
}
