import AppKit
import DockitCore
import SwiftUI

/// The picked-up app or card, under the pointer.
struct FloatingItem: View {
    let model: DockModel
    let drag: WorkspaceDrag
    @State private var isLifted = false

    var body: some View {
        Group {
            switch drag.item {
            case .app(let tile):
                // Over an app to merge with, it shrinks so that both can be seen.
                AppLabel(icon: model.icon(for: tile), name: tile.label, showsName: drag.mergeTarget == nil)
            case .group(let group):
                if let group = model.settings.groups.first(where: { $0.id == group.id }),
                   let category = model.categories.first(where: { $0.id == group.category }) {
                    AppGroupBox(model: model, group: group, category: category, isTarget: false, isEditable: false) {
                        AppGrid { ForEach(model.tiles(in: group)) { AppLabel(icon: model.icon(for: $0), name: $0.label) } }
                    }
                    .background(.background, in: .rect(cornerRadius: 10))
                }
            case .category(let category):
                CategoryCard(model: model, category: category, geometry: nil, dragged: nil, mergeTarget: nil,
                             minHeight: nil, state: nil)
            }
        }
        .frame(width: drag.startFrame.width)
        .compositingGroup()
        .scaleEffect(isLifted && !drag.isSettling ? scale : 1, anchor: drag.appID == nil ? .center : UnitPoint(x: 0.5, y: 0.35))
        .shadow(color: .black.opacity(isLifted && !drag.isSettling ? 0.3 : 0), radius: 12, y: 6)
        .animation(.snappy(duration: 0.2), value: isLifted)
        .animation(.snappy(duration: 0.2), value: drag.mergeTarget)
        .overlay(alignment: .topTrailing) {
            // How many apps the dragged one takes along, itself included.
            if !drag.followers.isEmpty {
                Text("\(drag.followers.count + 1)")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.accentColor, in: .capsule)
                    .offset(x: -6, y: 2)
            }
        }
        .onAppear { isLifted = true }
    }

    private var scale: CGFloat {
        drag.appID == nil ? 1.02 : drag.mergeTarget == nil ? 1.15 : 0.6
    }
}
