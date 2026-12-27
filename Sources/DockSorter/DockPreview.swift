import AppKit
import DockSorterCore
import SwiftUI

/// The whole Dock as it will look: Finder, the apps, then folders and the Trash.
struct DockPreview: View {
    let model: DockModel

    private static let finder = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
    private static let trash = NSImage(named: NSImage.trashEmptyName) ?? NSImage()

    @Environment(\.displayScale) private var displayScale

    /// Drawn for exactly this size. Scaled down from a larger picture, a thin line turns into a faint blur,
    /// and changes to its color or thickness can hardly be seen.
    private func dividerImage(before category: DockCategory, size: CGFloat) -> NSImage {
        HelperApps.dividerIcon(
            model.settings.dividerStyle, before: category, points: size, sizes: [Int((size * displayScale).rounded())]
        )
    }

    /// Matches the Dock, where a divider or large gap takes the room of a whole app.
    @ViewBuilder
    private func gap(before category: DockCategory, size: CGFloat) -> some View {
        if category.id != model.expandedCategories.first?.id {
            switch model.separator(before: category.id) {
            case .none: EmptyView()
            case .small: Color.clear.frame(width: size / 2 - 4, height: size)
            case .regular: Color.clear.frame(width: size - 4, height: size)
            case .line:
                Image(nsImage: dividerImage(before: category, size: size))
                    .resizable().frame(width: size, height: size).frame(width: size / 2 - 4).accessibilityHidden(true)
            case .divider:
                // The real icon, which fills a whole place in the Dock.
                Image(nsImage: dividerImage(before: category, size: size))
                    .resizable().frame(width: size, height: size).accessibilityHidden(true)
            }
        }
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
            Text(model.hasChanges ? "預覽（尚未套用）" : "與目前的 Dock 相同")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private func strip(size: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            icon(Self.finder, localized("Finder（固定在最左邊）"), size)
            HStack(alignment: .top, spacing: 4) {
                ForEach(model.expandedCategories) { category in
                    gap(before: category, size: size)
                    underlined(category) {
                        ForEach(model.items(in: category.id)) { item in
                            switch item {
                            case .tile(let tile): icon(model.icon(for: tile), tile.label, size)
                            case .group(let group):
                                if !model.tiles(in: group).isEmpty {
                                    icon(model.icon(for: group, in: category), String(localized: "\(group.name)（子群組）"), size)
                                }
                            }
                        }
                    }
                }
            }
            line(size)
            ForEach(model.collapsedCategories) { category in
                underlined(category) { icon(model.folderIcon(for: category), String(localized: "\(category.name)（資料夾）"), size) }
            }
            ForEach(model.others) { tile in icon(model.icon(for: tile), tile.label, size) }
            icon(Self.trash, localized("垃圾桶"), size)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 18))
    }

    private func icon(_ image: NSImage, _ name: String, _ size: CGFloat) -> some View {
        Image(nsImage: image).resizable().frame(width: size, height: size).help(name).accessibilityLabel(name)
    }

    private func line(_ size: CGFloat) -> some View {
        Rectangle().fill(Color(white: 0.5, opacity: 0.6)).frame(width: 1, height: size * 0.7).frame(height: size)
    }

    private func underlined(_ category: DockCategory, @ViewBuilder icons: () -> some View) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) { icons() }
            Capsule().fill(category.color.color).frame(height: 3)
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(category.name)
    }
}
