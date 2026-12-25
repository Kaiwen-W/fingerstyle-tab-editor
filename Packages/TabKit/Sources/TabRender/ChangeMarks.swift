import CoreGraphics
import CoreText
import TabKit

/// What the changes between two versions of a song look like on the tab (S9.7, design B, 1a): a
/// box round what is different, with + or − where something came or went, and a line after a
/// number for how long the note rings where that changed. Shape and sign tell them apart as well
/// as colour. Positions are the layout's own; `ChangeMarksDrawing.swift` paints them.
public struct ChangeMarks: Equatable, Sendable {
    /// Which version the tab shows.
    public enum Side: Sendable { case before, after }

    public enum Sign: Sendable { case changed, added, removed }

    public struct Box: Equatable, Sendable {
        public enum Kind: Sendable {
            case note, hit, chord, word
            /// The whole beat, for what the tab has no place for.
            case beat
            /// The bar's number, or all of an added or deleted bar.
            case bar
        }

        public var kind: Kind
        public var sign: Sign
        /// 0-based.
        public var bar: Int
        public var frame: CGRect
    }

    /// Along the note's string, inside one bar.
    public struct Length: Equatable, Sendable {
        public enum Kind: Sendable {
            /// What it rang for before and still does.
            case rang
            case added, lost
        }

        public var kind: Kind
        public var bar: Int
        public var from: CGFloat
        public var to: CGFloat
        public var y: CGFloat
        /// False where it goes on in the next bar.
        public var isEnd: Bool
    }

    /// A number that isn't there any more.
    public struct Ghost: Equatable, Sendable {
        public var text: String
        public var frame: CGRect
    }

    /// The marks that need explaining, in the order they are explained.
    public enum Key: Sendable, CaseIterable { case rang, rings, lost, changed, added, removed }

    public private(set) var boxes: [Box] = []
    public private(set) var lengths: [Length] = []
    public private(set) var ghosts: [Ghost] = []
    public private(set) var key: [Key] = []

    /// Put together by hand, for an example.
    init(boxes: [Box], lengths: [Length], ghosts: [Ghost], key: [Key]) {
        (self.boxes, self.lengths, self.ghosts, self.key) = (boxes, lengths, ghosts, key)
    }

    /// A fret number in the middle of `x`, on the string at `y`.
    static func numberFrame(_ text: String, x: CGFloat, y: CGFloat, style: TabStyle) -> CGRect {
        let font = TabFonts(style: style).fret
        let (width, height) = (TabFonts.width(text, font: font), CTFontGetCapHeight(font))
        return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
    }

    static func box(round number: CGRect) -> CGRect { number.insetBy(dx: -2.5, dy: -1.8) }

    /// `layout` shows `changes.shownBars(side)` of that version.
    public init(_ changes: SongChanges, on layout: TabLayout, side: Side) {
        var finder = Finder(changes: changes, layout: layout, side: side)
        finder.find()
        (boxes, lengths, ghosts) = (finder.boxes, finder.lengths, finder.ghosts)
        let signs = Set(finder.boxesToExplain.map(\.sign))
        let kinds = Set(lengths.map(\.kind))
        key = Key.allCases.filter {
            switch $0 {
            case .rang: kinds.contains(.rang)
            case .rings: kinds.contains(.added)
            case .lost: kinds.contains(.lost)
            case .changed: signs.contains(.changed)
            case .added: signs.contains(.added)
            case .removed: signs.contains(.removed)
            }
        }
    }
}

extension SongChanges {
    /// The changed bars that this version has, by index.
    public func shownBars(_ side: ChangeMarks.Side) -> [Int] {
        bars.compactMap { side == .before ? $0.before : $0.after }
    }
}

extension TabStyle {
    /// The same tab with room for the marks, and without the staff.
    public var forChanges: TabStyle {
        var style = self
        style.showNotation = false
        style.thumpRowHeight = 18
        style.hitSpacing = 18
        return style
    }
}

private struct Finder {
    typealias Marks = ChangeMarks

    let changes: SongChanges
    let layout: TabLayout
    let side: Marks.Side
    var boxes: [Marks.Box] = []
    /// Not those that a line for the note's length already explains.
    var boxesToExplain: [Marks.Box] = []
    var lengths: [Marks.Length] = []
    var ghosts: [Marks.Ghost] = []
    private let places: [Int: (line: TabLayout.Line, bar: TabLayout.Bar)]

    init(changes: SongChanges, layout: TabLayout, side: Marks.Side) {
        self.changes = changes
        self.layout = layout
        self.side = side
        places = Dictionary(
            layout.lines.flatMap { line in line.bars.map { ($0.index, (line, $0)) } },
            uniquingKeysWith: { $1 })
    }

    mutating func find() {
        /// Where a bar of the other version is in this one.
        let here = Dictionary(
            changes.bars.compactMap { pair -> (Int, Int)? in
                guard let from = pair.before, let to = pair.after else { return nil }
                return side == .before ? (to, from) : (from, to)
            }, uniquingKeysWith: { $1 })
        var marked: Set<Int> = []
        for change in changes.notes {
            let (own, other) =
                side == .before ? (change.before, change.after) : (change.after, change.before)
            if let own {
                marked.insert(own.bar)
                mark(own, in: change)
            } else if let other, let bar = here[other.bar] {
                marked.insert(bar)
                if side == .after { markRemoved(other, inBar: bar) }
            }
        }
        for change in changes.beats {
            guard let bar = side == .before ? change.bar.before : change.bar.after else { continue }
            marked.insert(bar)
            mark(change, inBar: bar)
        }
        for pair in changes.bars {
            guard let bar = side == .before ? pair.before : pair.after, let place = places[bar]
            else { continue }
            let (line, found) = place
            if pair.before == nil || pair.after == nil {
                let frame = CGRect(
                    x: found.left + 2, y: line.staffTop - 9, width: found.right - found.left - 4,
                    height: line.staffBottom - line.staffTop + 18)
                add(.bar, side == .before ? .removed : .added, bar, frame)
            } else if !marked.contains(bar) {
                let number = line.labels.first {
                    $0.kind == .barNumber && $0.text == "\(bar + 1)"
                }
                let frame =
                    number?.frame
                    ?? CGRect(x: found.left + 3, y: line.staffTop - 6, width: 14, height: 6)
                add(.bar, .changed, bar, frame.insetBy(dx: -3, dy: -3))
            }
        }
    }

    private mutating func add(
        _ kind: Marks.Box.Kind, _ sign: Marks.Sign, _ bar: Int, _ frame: CGRect,
        isExplained: Bool = false
    ) {
        let box = Marks.Box(kind: kind, sign: sign, bar: bar, frame: frame)
        guard !boxes.contains(box) else { return }  // two changes on one beat
        boxes.append(box)
        if !isExplained { boxesToExplain.append(box) }
    }

    /// The whole beat, across the strings.
    private mutating func markBeat(_ tick: Int, _ sign: Marks.Sign, inBar index: Int) {
        guard let (line, bar) = places[index] else { return }
        let x = bar.x(atTick: tick)
        add(
            .beat, sign, index,
            CGRect(
                x: x - 9, y: line.staffTop - 8, width: 18,
                height: line.staffBottom - line.staffTop + 16))
    }

    // MARK: Notes

    private func number(
        _ note: SongChanges.SoundingNote, _ bar: TabLayout.Bar
    ) -> TabLayout.NoteMark? {
        let x = bar.x(atTick: note.tick)
        return bar.notes.filter {
            $0.kind == .fret && $0.string == note.string && abs($0.frame.midX - x) < 1
        }.first
    }

    private mutating func mark(
        _ note: SongChanges.SoundingNote, in change: SongChanges.NoteChange
    ) {
        guard let (line, bar) = places[note.bar] else { return }
        let sign: Marks.Sign =
            change.before == nil ? .added : change.after == nil ? .removed : .changed
        guard let number = number(note, bar) else {
            // The other voice's number is drawn there.
            return markBeat(note.tick, sign, inBar: note.bar)
        }
        let isLengthChanged = change.kinds.contains(.longer) || change.kinds.contains(.shorter)
        let box = Marks.box(round: number.frame)
        add(.note, sign, note.bar, box, isExplained: isLengthChanged && change.kinds.count == 1)
        guard isLengthChanged, let before = change.before, let after = change.after,
            line.stringYs.indices.contains(note.string - 1)
        else { return }
        func ticks(_ length: Double) -> Int { Int((length * 960).rounded()) }
        let (old, new) = (note.tick + ticks(before.length), note.tick + ticks(after.length))
        let start = box.maxX + 0.5
        guard side == .after else {
            return draw([(.rang, old)], of: note, from: start)
        }
        draw(
            [(.rang, min(old, new)), (new > old ? .added : .lost, max(old, new))], of: note,
            from: start)
    }

    /// The parts one after the other, each up to its tick (from the start of the note's bar), and
    /// on through the bars that are shown.
    private mutating func draw(
        _ parts: [(kind: Marks.Length.Kind, end: Int)], of note: SongChanges.SoundingNote,
        from start: CGFloat
    ) {
        var (index, x, offset) = (note.bar, start, 0)
        var parts = parts[...]
        while let part = parts.first, let (line, bar) = places[index] {
            let end = part.end - offset
            let isEnd = end <= bar.ticks || places[index + 1] == nil
            let to =
                end < bar.ticks
                ? bar.x(atTick: end) - 6 : isEnd ? bar.right - 4 : bar.right
            let length = Marks.Length(
                kind: part.kind, bar: index, from: x, to: max(x + 2, to),
                y: line.stringYs[note.string - 1], isEnd: isEnd)
            if to > x || isEnd { lengths.append(length) }
            if isEnd { parts = parts.dropFirst() }
            if end >= bar.ticks {
                offset += bar.ticks
                index += 1
                x = places[index]?.bar.left ?? 0
                // It stops at the bar line, and the next part starts after it.
                if places[index] == nil { return }
            } else {
                x = length.to
            }
        }
    }

    /// On the new tab, where it was.
    private mutating func markRemoved(_ note: SongChanges.SoundingNote, inBar index: Int) {
        guard let (line, bar) = places[index], line.stringYs.indices.contains(note.string - 1)
        else { return }
        let text = note.marks.contains(.dead) ? "X" : "\(note.fret)"
        let frame = Marks.numberFrame(
            text, x: bar.x(atTick: note.tick), y: line.stringYs[note.string - 1],
            style: layout.style)
        let box = Marks.box(round: frame)
        guard !bar.notes.contains(where: { $0.frame.intersects(box) }) else {
            return markBeat(note.tick, .removed, inBar: index)
        }
        ghosts.append(.init(text: text, frame: frame))
        add(.note, .removed, index, box)
    }

    // MARK: Beats

    private mutating func mark(_ change: SongChanges.BeatChange, inBar index: Int) {
        guard let (line, bar) = places[index] else { return }
        let x = bar.x(atTick: change.tick)
        /// For something with a place of its own on the tab, if it is on this side.
        func sign(_ from: String?, _ to: String?) -> Marks.Sign {
            from == nil ? .added : to == nil ? .removed : .changed
        }
        /// Nothing to show on the old tab for what came, nor there a place for what went.
        func fallBack(_ sign: Marks.Sign) {
            if side == .after || sign != .added { markBeat(change.tick, sign, inBar: index) }
        }
        switch change.kind {
        case .hit(let hit, let isAdded):
            let sign = isAdded ? Marks.Sign.added : .removed
            if let mark = line.techniques.hits.first(where: {
                $0.kind == hit && abs($0.center.x - x) < 1
            }) {
                add(.hit, sign, index, mark.frame.insetBy(dx: -3, dy: -3))
            } else {
                fallBack(sign)
            }
        case .chord(let from, let to):
            if let name = line.techniques.chords.first(where: {
                !$0.name.isEmpty && abs($0.frame.midX - x) < 1
            }) {
                add(.chord, sign(from, to), index, name.frame.insetBy(dx: -4, dy: -4))
            } else {
                fallBack(sign(from, to))
            }
        case .word(let from, let to):
            if let word = line.lyrics.words.first(where: {
                ($0.bar, $0.tick) == (index, change.tick)
            }) {
                add(.word, sign(from, to), index, word.frame.insetBy(dx: -3, dy: -4))
            } else {
                fallBack(sign(from, to))
            }
        case .text, .mark, .other: markBeat(change.tick, .changed, inBar: index)
        }
    }
}
