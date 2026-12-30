import Foundation

/// How the Dock looks: what is between its categories, and what this app draws on top of it. All of it waits
/// for "apply". A setting that is new here is a property, and one line in `settings`: that line says all else
/// there is to it, and a test finds a property without one.
public struct DockLook: Equatable, Sendable {
    /// What goes between the categories of a Dock in one piece.
    public var spacer: Separator = .line
    /// What goes in front of a category, by its ID, where that differs from `spacer`.
    /// Under `afterFinder` it is what goes in front of the first one, which is nothing unless chosen.
    public var separators: [String: Separator] = [:]
    /// The place between the Finder and the first app. Not a category's own, so that it stays there
    /// when the categories change places.
    public static let afterFinder = "@finder"
    /// The place after the last app, in front of the apps that are open without a place of their own: a gap
    /// or a thin line there, where one was chosen. It only counts with `separatesRunning`.
    public static let beforeRunning = "@running"
    /// The place of the Dock's own line, in front of the folders and the Trash, in a Dock in blocks: a gap
    /// there has the Dock cut at that line, which is what it is unless chosen, and a line leaves the Dock's own.
    public static let beforeFolders = "@folders"
    public static let ends: Set<String> = [beforeRunning, beforeFolders]
    /// The same two for a Dock in blocks, which has its own: a gap is where it is cut, so how wide the gaps
    /// are is how far the blocks are apart. A gap with a thin line in it is left whole, within a block.
    public var blockSpacer: Separator = .small
    public var blockSeparators: [String: Separator] = [:]
    /// Whether a line goes after the last app, in front of the running apps that have no place of their own.
    public var separatesRunning = false
    public var dividerStyle = DividerStyle()
    /// A colour behind the Dock, as six hexadecimal digits, and how much of it shows. Nil leaves the Dock as it is.
    public var dockColor: String?
    public var dockOpacity = 0.5
    /// Whether the Dock is made to look like separate blocks, one for each run of items between two gaps.
    public var splitsDock = false
    /// How far a block reaches beyond its items where the Dock is cut, as a share of a small gap.
    /// It is the same whatever the distance between the blocks.
    /// Up to all of a small gap, which a wider gap has room for. Of a gap that is narrower than what the
    /// blocks on both sides want, a little is always left open: see `DockGeometry.cuts`.
    public var blockPadding = 0.185
    public static let blockPaddings = 0.0...1.0
    /// How round the corners of the blocks are, as a share of the Dock's thickness: from square
    /// to ends that are half circles. To begin with they are as round as the Dock's own.
    public var blockCorner = DockLook.dockCorner
    public static let blockCorners = 0.0...0.5
    /// How open apps are marked, when the Dock's own dots are not what marks them.
    public var indicator = IndicatorStyle()
    /// The Dock's own corners are about this round: 18 points on a bar that is 70 thick.
    public static let dockCorner = 0.26

    public init() {}

    /// The separators for the Dock as it is, in one piece or in blocks.
    public var currentSpacer: Separator {
        get { splitsDock ? blockSpacer : spacer }
        set { if splitsDock { blockSpacer = newValue } else { spacer = newValue } }
    }

    public var currentSeparators: [String: Separator] {
        get { splitsDock ? blockSeparators : separators }
        set { if splitsDock { blockSeparators = newValue } else { separators = newValue } }
    }

    /// What goes in front of the apps that are open without a place of their own. Unless chosen, that is a
    /// thin line in a Dock in one piece and a gap in a Dock in blocks. A gap there is as wide as the gaps
    /// between the categories, where those have gaps.
    public var runningSeparator: Separator {
        guard separatesRunning else { return .none }
        let between = currentSpacer
        let gap = Separator(.gap, halves: between.kind == .gap ? between.halves : Separator.line.halves)
        switch currentSeparators[Self.beforeRunning]?.kind {
        case .gap: return gap
        case .line: return .line
        default: return splitsDock ? gap : .line
        }
    }

    /// Whether a Dock in blocks is cut at its own line in front of the folders and the Trash, which leaves
    /// those a block of their own.
    public var cutsAtFolders: Bool { splitsDock && currentSeparators[Self.beforeFolders]?.kind != .line }

    /// What its user takes for one change, however many of its settings are other ones.
    public enum Part: Sendable {
        case separators, lines, blocks, blockShape, colour, marks
    }

    /// The parts in which the two differ.
    public func changes(from other: DockLook) -> Set<Part> {
        Set(Self.settings.filter { !$0.isSame(self, other) }.map(\.part))
    }

    /// This look, with the choices that are not part of an arrangement taken from `current`: going back to an
    /// earlier arrangement leaves the colour behind the Dock, the shape of its blocks and the look of the marks
    /// alone. Whether the Dock is in blocks is not among them, as its gaps depend on that.
    func keepingPreferences(of current: DockLook) -> DockLook {
        var look = self
        for setting in Self.settings { setting.keep?(&look, current) }
        return look
    }

    /// This look with the separators of `other`, for what is in the Dock itself.
    func keepingSeparators(of other: DockLook) -> DockLook {
        var look = self
        (look.spacer, look.separators) = (other.spacer, other.separators)
        (look.blockSpacer, look.blockSeparators) = (other.blockSpacer, other.blockSeparators)
        look.separatesRunning = other.separatesRunning
        return look
    }

    // MARK: Settings

    /// All there is to know about each setting. Never changes, so it can be read from anywhere.
    nonisolated(unsafe) static let settings: [Setting] = [
        .init("spacer", \.spacer) { $0.earlierName },
        .init("separators", \.separators) { $0.mapValues(\.earlierName) },
        .init("blockSpacer", \.blockSpacer) { $0.earlierName },
        .init("blockSeparators", \.blockSeparators) { $0.mapValues(\.earlierName) },
        .init("separatesRunning", \.separatesRunning, .separators),
        .init("dividerStyle", \.dividerStyle, .lines),
        .init("dockColor", \.dockColor, .colour, keep: { $0.dockColor = $1.dockColor }),
        .init("dockOpacity", \.dockOpacity, .colour, keep: { $0.dockOpacity = $1.dockOpacity }),
        .init("splitsDock", \.splitsDock, .blocks),
        .init("blockPadding", \.blockPadding, .blockShape, keep: { $0.blockPadding = $1.blockPadding }),
        .init("blockCorner", \.blockCorner, .blockShape, keep: { $0.blockCorner = $1.blockCorner }),
        // What the marks look like is kept, but not whether this app makes them: the Dock's own dots depend on that.
        .init("indicator", \.indicator, .marks, keep: { $0.indicator = $0.indicator.keepingLook(of: $1.indicator) }),
    ]

    struct Setting {
        /// Takes the setting from another look when an earlier arrangement is put back, for one that is left alone then.
        typealias Keep = (inout DockLook, _ current: DockLook) -> Void

        let part: Part
        let isSame: (DockLook, DockLook) -> Bool
        let keep: Keep?
        /// Leaves the setting as it is where there is none, as in files from earlier versions.
        let read: (inout DockLook, KeyedDecodingContainer<Key>) throws -> Void
        let write: (DockLook, inout KeyedEncodingContainer<Key>) throws -> Void

        init<Value: Codable & Equatable>(
            _ name: String, _ path: WritableKeyPath<DockLook, Value>, _ part: Part, keep: Keep? = nil
        ) {
            self.part = part
            self.keep = keep
            isSame = { $0[keyPath: path] == $1[keyPath: path] }
            read = { look, values in
                if let value = try values.decodeIfPresent(Value.self, forKey: Key(name)) { look[keyPath: path] = value }
            }
            write = { look, values in try values.encode(look[keyPath: path], forKey: Key(name)) }
        }

        /// One that may be nil, which is written as nothing at all.
        init<Value: Codable & Equatable>(
            _ name: String, _ path: WritableKeyPath<DockLook, Value?>, _ part: Part, keep: Keep? = nil
        ) {
            self.part = part
            self.keep = keep
            isSame = { $0[keyPath: path] == $1[keyPath: path] }
            read = { look, values in look[keyPath: path] = try values.decodeIfPresent(Value.self, forKey: Key(name)) }
            write = { look, values in try values.encodeIfPresent(look[keyPath: path], forKey: Key(name)) }
        }

        /// Separators are kept twice: as they are, and under the names that earlier versions read, as the closest
        /// of what those know. They are read as they are where that was written, and else as an earlier version
        /// left them. See `Separator.earlierName`.
        init<Value: Codable & Equatable, Earlier: Encodable>(
            _ name: String, _ path: WritableKeyPath<DockLook, Value>, earlier: @escaping (Value) -> Earlier
        ) {
            part = .separators
            keep = nil
            isSame = { $0[keyPath: path] == $1[keyPath: path] }
            let now = Key(name + "Now")
            read = { look, values in
                if let value = try values.decodeIfPresent(Value.self, forKey: now)
                    ?? values.decodeIfPresent(Value.self, forKey: Key(name)) { look[keyPath: path] = value }
            }
            write = { look, values in
                try values.encode(look[keyPath: path], forKey: now)
                try values.encode(earlier(look[keyPath: path]), forKey: Key(name))
            }
        }
    }

    struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }
}

/// Written beside the rest of `SorterSettings` and not as a part of its own, which is where earlier versions look.
extension DockLook: Codable {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        for setting in Self.settings { try setting.read(&self, values) }
        guard !values.contains(Key("blockSpacer")) else { return }
        // A Dock in blocks used to have the separators of a Dock in one piece, with every gap as wide
        // as one more setting said. It looks the same with these.
        let gap: Separator = switch try values.decodeIfPresent(String.self, forKey: Key("blockDistance")) {
        case "medium": .regular
        case "large": .large
        default: .small
        }
        blockSpacer = spacer.isGap ? gap : spacer
        blockSeparators = separators.mapValues { $0.isGap ? gap : $0 }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        for setting in Self.settings { try setting.write(self, &values) }
    }
}
