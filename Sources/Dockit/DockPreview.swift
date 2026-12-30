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
        let isBetweenBlocks = isBetweenBlocks(category)
        let isOpen = Binding { openGap == category.id } set: { isOpen in
            if isOpen {
                openGap = category.id
            } else if openGap == category.id, isBetweenBlocks == self.isBetweenBlocks(category) {
                openGap = nil
            }
        }
        GapButton(model: model, category: category, height: size, isOpen: isOpen) {
            let separator = model.separator(before: category.id)
            let width = blank(separator.halves, size: size)
            switch separator.kind {
            // Still wide enough to be clicked.
            case .none: Color.clear.frame(width: 6, height: size)
            case .line:
                Image(nsImage: dividerImage(before: category, size: size))
                    .resizable().frame(width: size, height: size)
                    // As far from the middle as in the Dock, where it stays clear of the items on both sides.
                    .offset(x: (separator.position - 0.5) * max(width - 6, 0))
                    .frame(width: width).accessibilityHidden(true)
            case .gap: Color.clear.frame(width: width, height: size)
            case .divider:
                // The real icon, which fills a whole place in the Dock.
                Image(nsImage: dividerImage(before: category, size: size))
                    .resizable().frame(width: size, height: size).accessibilityHidden(true)
            }
        }
    }

    /// Whether the place in front of a category is between two blocks, and not within one.
    private func isBetweenBlocks(_ category: DockCategory) -> Bool {
        isSplit && model.separator(before: category.id).kind == .gap
    }

    /// How wide a gap of so many halves of an item is here, where items have room between them.
    private func blank(_ halves: Int, size: CGFloat) -> CGFloat { max(size * CGFloat(halves) / 2 - 4, 6) }

    var body: some View {
        VStack(spacing: 8) {
            // Shrinks to fit like the real Dock, and scrolls only when that is not enough.
            ViewThatFits(in: .horizontal) {
                strip(size: 44)
                strip(size: 32)
                strip(size: 24)
                ScrollView(.horizontal) { strip(size: 24).padding(.horizontal, 20) }
            }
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
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private func strip(size: CGFloat) -> some View {
        let blocks = isSplit ? model.blocks : [model.expandedCategories]
        // After the last app come the apps that are open without a place, and then the folders and the Trash.
        // A gap in front of either cuts a Dock in blocks there. In one piece the Dock has its own line in front
        // of the folders, and nothing to choose.
        let running = model.settings.runningSeparator
        let (cutsRunning, cutsFolders) = (look.cutsAtRunning, look.cutsAtFolders)
        // A gap right after the Finder leaves it a block of its own.
        let first = model.expandedCategories.first
        let finderIsApart = first.map(isBetweenBlocks) ?? false
        let finder = icon(Self.finder, localized("Finder（固定在最左邊）"), size)
        // The room at the two ends of the Dock. One in blocks has its ends made as near the items as a cut is,
        // where the cover makes them: see `DockGeometry.cover`.
        let dockEnd: CGFloat = isSplit && look.roundsEnds ? min(3 + 16 * look.padding, 12) : 12
        // The place of the Dock's own line is about as long as a small gap.
        let (runningEnd, lineEnd) = (blockEnd(at: running.halves, size: size), blockEnd(at: 1, size: size))
        // What a bar has at its end when the folders are not in it.
        let beforeFolders = cutsFolders ? lineEnd : dockEnd
        // How wide the gap in front of each block is, in halves of an item.
        let before = blocks.map { $0.first.map { model.separator(before: $0.id).halves } ?? 1 }
        return HStack(alignment: .top, spacing: 0) {
            if finderIsApart, let first {
                let end = blockEnd(at: before[0], size: size)
                bar(leading: dockEnd, trailing: end, size: size) { finder }
                gap(before: first, size: size).padding(.top, 8).padding(.horizontal, 6 - end)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, categories in
                // Between two blocks, where the Dock is not seen. What the blocks take more at their ends, it has less.
                if index > 0, let first = categories.first {
                    gap(before: first, size: size).padding(.top, 8).padding(.horizontal, 6 - blockEnd(at: before[index], size: size))
                }
                let isLast = index == blocks.count - 1
                let hasFinder = index == 0 && !finderIsApart
                bar(
                    leading: hasFinder ? dockEnd : blockEnd(at: before[index], size: size),
                    trailing: !isLast ? blockEnd(at: before[index + 1], size: size) : cutsRunning ? runningEnd : beforeFolders,
                    size: size
                ) {
                    HStack(alignment: .top, spacing: 4) {
                        if hasFinder { finder }
                        ForEach(categories) { category in
                            // The place after the Finder can be chosen like those between categories.
                            if category.id != categories.first?.id || hasFinder { gap(before: category, size: size) }
                            // A block of one category already shows which apps are in it.
                            icons(of: category, size: size, isQuiet: isSplit && categories.count == 1)
                        }
                    }
                    if isLast, !cutsRunning { rest(size: size, withFolders: !cutsFolders) }
                }
            }
            if cutsRunning {
                endGap(.running, size: size).padding(.top, 8).padding(.horizontal, 6 - runningEnd)
                bar(leading: runningEnd, trailing: beforeFolders, size: size) { rest(size: size, withFolders: !cutsFolders) }
            }
            if cutsFolders {
                endGap(.folders, size: size).padding(.top, 8).padding(.horizontal, 6 - lineEnd)
                bar(leading: lineEnd, trailing: dockEnd, size: size) { folders(size: size) }
            }
        }
    }

    /// The room a block has beyond its items where the Dock is cut, at a gap of so many halves of an item:
    /// more of it leaves less of the gap open. As in the Dock, a little of a narrow gap always stays open.
    private func blockEnd(at halves: Int, size: CGFloat) -> CGFloat {
        min(3 + 16 * look.padding, (blank(halves, size: size) + 12 - 4) / 2)
    }

    /// How round the corners of a bar that is `height` high are: as in a Dock in one piece, or for blocks
    /// from square to half circles.
    private func corner(height: CGFloat) -> CGFloat {
        let own = SorterSettings.dockCorner
        let corner = isSplit ? look.corner : own
        guard corner > own else { return 18 * corner / own }
        return 18 + max(height / 2 - 18, 0) * (corner - own) / (SorterSettings.blockCorners.upperBound - own)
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

    /// What follows the apps within a bar: the place in front of the apps without a place, unless the Dock is
    /// cut there, then where those go, and `withFolders` the Dock's own line, the folders and the Trash.
    @ViewBuilder
    private func rest(size: CGFloat, withFolders: Bool) -> some View {
        if !look.cutsAtRunning { endGap(.running, size: size) }
        running(size: size)
        if withFolders {
            endGap(.folders, size: size)
            folders(size: size)
        }
    }

    /// One of the two places after the last app, as it was chosen. A click on it chooses, where there is a
    /// choice: a Dock in one piece has its own line in front of the folders, and that is all.
    @ViewBuilder
    private func endGap(_ place: EndPlace, size: CGFloat) -> some View {
        let running = model.settings.runningSeparator
        let isOpen = Binding { openEnd == place } set: { openEnd = $0 ? place : openEnd == place ? nil : openEnd }
        if place == .folders, !isSplit {
            line(size)
        } else {
            EndGapButton(model: model, place: place, isOpen: isOpen) {
                switch place == .running ? running.kind : model.foldersSeparatorKind {
                case .gap: Color.clear.frame(width: blank(place == .running ? running.halves : 1, size: size), height: size)
                // The Dock's own line is as strong as it is, and the one this app draws a little fainter here.
                case .line, .divider: line(size).opacity(place == .running ? 0.6 : 1).frame(width: 12)
                // Still wide enough to be clicked.
                case .none: Color.clear.frame(width: 6, height: size)
                }
            }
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
        return icon(model.icon(for: tile), tile.label, size)
            .overlay { ring(model.selection.contains(tile.id), size) }
            .onTapGesture(perform: select)
            // An image has no press of its own for VoiceOver.
            .accessibilityAction(.default, select)
    }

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

/// The place between two categories in the preview. A click chooses what goes there.
/// The two places after the last app: in front of the apps that are open without a place of their own, and in
/// front of the folders and the Trash.
enum EndPlace {
    case running, folders

    var name: String {
        switch self {
        case .running: localized("沒有固定的執行中 app 前面")
        case .folders: localized("資料夾和垃圾桶前面")
        }
    }
}

/// One of those two places in the preview. A click on it chooses what goes there.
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
                        Text("細線是 Dock 自己的那條線。間隔把它蓋掉，資料夾和垃圾桶自成一塊。")
                    } else if model.settings.splitsDock {
                        Text("間隔處斷開，細線和無則連成一塊。")
                    }
                }
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 260, alignment: .leading)
            .padding(14)
        }
    }
}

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
                    Text("間隔處斷開，細線、寬線和無則連成一塊。").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }
}
