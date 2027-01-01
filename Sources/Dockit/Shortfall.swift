import DockitCore
import Foundation

/// What was applied and does not show on the Dock, for want of a permission. The preview shows all of it
/// whatever is allowed, so the window says under the preview what the Dock does not have.
struct Shortfall: Equatable {
    enum Thing: CaseIterable {
        case blocks, lines, tint, marks

        var name: String {
            switch self {
            case .blocks: localized("區塊")
            case .lines: localized("分隔細線")
            case .tint: localized("底色")
            case .marks: localized("自訂指示燈")
            }
        }
    }

    enum Reason: String {
        /// Where the Dock's items are is not known, so that nothing is drawn.
        case places
        /// The screen cannot be recorded, which only blocks take.
        case recording
        /// It can be, and the blocks were turned off, see `BlockSwitch`.
        case hidden
        /// All is drawn once the pointer calls the Dock, and nothing when that comes by itself.
        case alone
    }

    let reason: Reason
    let things: [Thing]

    /// The one to tell of: what is missing all the time comes before what is missing now and then.
    /// `things` are those that were applied.
    init?(of things: [Thing], lack: DockWatcher.Lack?, mayRecord: Bool, showsBlocks: Bool = true) {
        guard !things.isEmpty else { return nil }
        if lack == .places {
            (reason, self.things) = (.places, things)
        } else if things.contains(.blocks), !mayRecord {
            (reason, self.things) = (.recording, [.blocks])
        } else if things.contains(.blocks), !showsBlocks {
            (reason, self.things) = (.hidden, [.blocks])
        } else if lack == .alone {
            (reason, self.things) = (.alone, things)
        } else {
            return nil
        }
    }

    @MainActor var text: String {
        let names = things.map(\.name).formatted(.list(type: .and, width: .narrow).locale(AppLanguage.shared.locale))
        return switch reason {
        case .places, .recording: String(localized: "Dock 上現在看不到：\(names)", bundle: .shown)
        case .hidden: localized("區塊已關閉，螢幕沒有在錄製。")
        case .alone: String(localized: "Dock 自己出現時（例如在指揮中心）看不到：\(names)", bundle: .shown)
        }
    }

    /// Tells it from others, for one that was closed: it shows again when something else is missing.
    var id: String { ([reason.rawValue] + things.map { "\($0)" }).joined(separator: " ") }
}

extension AppliedDock {
    /// What is drawn on the Dock, or would be if it were allowed.
    var drawnThings: [Shortfall.Thing] {
        // Before the first "apply" there is nothing to miss.
        guard isKnown else { return [] }
        let look = BlockLook(drawing.look, isAllowed: true)
        let lines = look.drawn(drawing.lines, showsRecents: showsRecents, arrangement: []).lines
        return Shortfall.Thing.allCases.filter {
            switch $0 {
            case .blocks: look.isOn
            case .lines: !lines.isEmpty
            case .tint: drawing.look.tint != nil
            case .marks: drawsMarks
            }
        }
    }
}
