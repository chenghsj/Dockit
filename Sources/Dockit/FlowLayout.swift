import SwiftUI

/// Puts views one after another, like words in a paragraph: a new line begins where the next one does not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let places = arrange(subviews, width: bounds.width).places
        for (subview, place) in zip(subviews, places) {
            subview.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), anchor: .topLeading,
                proposal: ProposedViewSize(place.size)
            )
        }
    }

    /// Views in a line are moved down by what the others have above their content, so that the content lines up.
    private func arrange(_ subviews: Subviews, width: CGFloat) -> (places: [CGRect], size: CGSize) {
        var places: [CGRect] = []
        var origin = CGPoint.zero
        var lineHeight: CGFloat = 0
        var lineStart = 0
        var used: CGFloat = 0
        func endLine() {
            let line = lineStart..<places.count
            let lead = line.map { subviews[$0][FlowLead.self] }.max() ?? 0
            for index in line { places[index].origin.y += lead - subviews[index][FlowLead.self] }
            lineHeight = line.map { places[$0].maxY }.max().map { $0 - origin.y } ?? 0
        }
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if origin.x > 0, origin.x + size.width > width {
                endLine()
                origin = CGPoint(x: 0, y: origin.y + lineHeight + lineSpacing)
                lineStart = places.count
            }
            places.append(CGRect(origin: origin, size: size))
            used = max(used, origin.x + size.width)
            origin.x += size.width + spacing
        }
        endLine()
        return (places, CGSize(width: used, height: origin.y + lineHeight))
    }
}

/// How far the content of a view in a `FlowLayout` is below the view's top.
struct FlowLead: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}
