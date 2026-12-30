import DockitCore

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

/// The pieces that the Dock falls into with what is chosen: its blocks, or one. There is always one at least. The
/// first has the Finder, and the last the folders and the Trash.
struct DockPieces: Equatable {
    /// Where the Dock is cut, and how wide the gap there is, in halves of an item.
    struct Cut: Equatable {
        enum Place: Equatable { case category(DockCategory), end(EndPlace) }

        /// What the cut is in front of.
        let place: Place
        let halves: Int
    }

    struct Piece: Equatable, Identifiable {
        /// Blocks with apps by their number, so that one stays the same when what is in it changes.
        enum ID: Hashable { case finder, block(Int), running, folders }

        fileprivate(set) var id: ID
        /// The cut in front of it. Nil for the first piece, which begins where the Dock does.
        let cut: Cut?
        fileprivate(set) var hasFinder = false
        fileprivate(set) var categories: [DockCategory] = []
        /// Whether the apps that are open without a place of their own go there.
        fileprivate(set) var hasRunning = false
        /// Whether the folders and the Trash are in it.
        fileprivate(set) var hasFolders = false
    }

    /// The place of the Dock's own line is about as long as a small gap.
    static let ownLine = 1

    let pieces: [Piece]

    /// A new piece begins wherever the Dock has a gap, if it is in blocks at all. A gap with a thin line in it is
    /// left whole, and a divider that is an app, and no divider at all, are no gap.
    init(_ arrangement: Arrangement, look: BlockLook) {
        var pieces: [Piece] = []
        var piece = Piece(id: .block(0), cut: nil, hasFinder: true)
        func cut(at place: Cut.Place, _ halves: Int, before id: Piece.ID) {
            pieces.append(piece)
            piece = Piece(id: id, cut: Cut(place: place, halves: halves))
        }
        var number = 0
        for (index, category) in arrangement.expandedCategories.enumerated() {
            let separator = arrangement.separator(before: category.id, isFirst: index == 0)
            if look.isOn, separator.kind == .gap {
                // A gap right after the Finder leaves it a piece of its own.
                if index == 0 { piece.id = .finder } else { number += 1 }
                cut(at: .category(category), separator.halves, before: .block(number))
            }
            piece.categories.append(category)
        }
        if look.cutsAtRunning { cut(at: .end(.running), arrangement.settings.runningSeparator.halves, before: .running) }
        piece.hasRunning = true
        if look.cutsAtFolders { cut(at: .end(.folders), Self.ownLine, before: .folders) }
        piece.hasFolders = true
        self.pieces = pieces + [piece]
    }

    /// Whether the place in front of a category is between two pieces, and not within one.
    func isCut(before categoryID: String) -> Bool {
        pieces.contains { if case .category(let category) = $0.cut?.place { category.id == categoryID } else { false } }
    }
}

extension DockModel {
    /// The pieces of the Dock with what is chosen here.
    var pieces: DockPieces { DockPieces(arrangement, look: blockLook) }
}
