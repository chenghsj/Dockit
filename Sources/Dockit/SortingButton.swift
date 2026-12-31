import DockitCore
import SwiftUI

/// Sorts apps into the categories their user made, at one click.
struct SortingButton: View {
    let model: DockModel
    @State private var hurdle: DockModel.SortingHurdle?

    var body: some View {
        Button("分到自建類別", systemImage: "wand.and.stars") {
            hurdle = model.sortingHurdle
            if hurdle == nil { model.sort() }
        }
        .help(help)
        .disabled(!model.canSort)
        .popover(item: $hurdle, arrowEdge: .bottom) { hurdle in
            Text(hurdle.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(width: 280, alignment: .leading)
        }
    }

    private var help: String {
        guard model.sortingModel.availability() == .ready else { return localized("分到自建類別需要 Apple Intelligence") }
        return localized("用 Apple Intelligence 把 app 分到自建類別。你換過類別的和子群組不會動")
    }
}

/// Takes the place of the line under the preview while the Mac's model is asked: which app it is at and how far
/// that is. There it is in sight on every page, covers no app and moves nothing.
struct SortingProgress: View {
    let sorting: DockModel.Sorting
    let cancel: () -> Void

    var body: some View {
        // Nothing is locked meanwhile, which is said where there is room for it.
        ViewThatFits(in: .horizontal) {
            line(says: true)
            line(says: false)
        }
    }

    private func line(says: Bool) -> some View {
        HStack(spacing: 10) {
            Text(sorting.number == 0 ? localized("正在分類…") : String(localized: "正在分類：\(sorting.name)", bundle: .shown))
                .fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                // As wide for every name, or all that follows would jump from app to app.
                .frame(width: 210, alignment: .trailing)
            // One that is being asked about is not done yet.
            ProgressView(value: Double(max(sorting.number - 1, 0)), total: Double(max(sorting.count, 1)))
                .animation(.linear(duration: 0.3), value: sorting.number)
                .labelsHidden()
                .frame(width: 160)
            Text(verbatim: "\(sorting.number) / \(sorting.count)").monospacedDigit().foregroundStyle(.secondary)
            Button("取消", action: cancel).buttonStyle(.link)
            if says { Text("可以繼續調整，移過的 app 不會動。").foregroundStyle(.secondary).lineLimit(1).fixedSize() }
        }
        .font(.callout)
    }
}

extension View {
    /// Lights up around an app while the Mac's model is asked about it.
    func askedAbout(_ isOn: Bool, cornerRadius: CGFloat, outset: CGFloat = 0) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.accentColor.opacity(0.18))
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .padding(-outset)
                .opacity(isOn ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: isOn)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Marks an icon of what was just sorted. At the top, since the Dock has its own dots under the apps that are open.
    func sortedDot(_ isShown: Bool, iconSize: CGFloat) -> some View {
        overlay(alignment: .topTrailing) {
            if isShown {
                // Icons have a clear margin. The dot is on the corner of what is visible, and reaches a little past it.
                let inset = iconSize * 0.09 - 3
                Circle().fill(Color.accentColor).strokeBorder(.white, lineWidth: 1)
                    .frame(width: max(iconSize * 0.28, 9), height: max(iconSize * 0.28, 9))
                    .offset(x: -inset, y: inset)
                    .accessibilityHidden(true)
            }
        }
    }
}
