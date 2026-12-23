/// What is selected (S3.9): a stretch of beats in one voice, or whole bars in both, on all strings
/// or some of them.
public struct TabSelection: Equatable, Sendable {
    /// Where it was started, and the end that ⇧ and an arrow move.
    public var anchor: TabCursor
    public var head: TabCursor
    public var isWholeBars: Bool
    /// The string ⇧↑ or ⇧↓ was first pressed on; nil while all strings are selected.
    public var stringAnchor: Int?

    public init(
        anchor: TabCursor, head: TabCursor, isWholeBars: Bool = false, stringAnchor: Int? = nil
    ) {
        self.anchor = anchor
        self.head = head
        self.isWholeBars = isWholeBars
        self.stringAnchor = stringAnchor
    }
}

public enum SelectionMove: Equatable, Sendable {
    case previousBeat, nextBeat, stringUp, stringDown, previousBar, nextBar
    /// To a line's or the song's start or end.
    case move(CursorMove)
    /// ⇧-click and dragging: to a moment.
    case moment(bar: Int, tick: Int)
}

/// A selected beat: where it is stored and when it starts.
public struct SelectedBeat: Hashable, Sendable {
    public var bar: Int
    public var voice: Int
    public var beat: Int
    public var tick: Int
}

/// For drawing: the selected part of a bar, and the numbers in it.
public struct SelectedSpan: Equatable, Sendable {
    public var bar: Int
    /// nil: from the bar's start.
    public var from: Int?
    /// nil: to the bar's end.
    public var to: Int?
}

public struct SelectedNumber: Hashable, Sendable {
    public var bar: Int
    public var tick: Int
    public var string: Int

    public init(bar: Int, tick: Int, string: Int) {
        self.bar = bar
        self.tick = tick
        self.string = string
    }
}

extension TabSelection {
    public var bars: ClosedRange<Int> {
        min(anchor.bar, head.bar)...max(anchor.bar, head.bar)
    }

    /// The earlier end and the later one.
    public var ends: (first: TabCursor, last: TabCursor) {
        (head.bar, head.tick) < (anchor.bar, anchor.tick) ? (head, anchor) : (anchor, head)
    }

    /// nil: all of the guitar's strings.
    public func strings(of count: Int) -> ClosedRange<Int>? {
        guard let stringAnchor else { return nil }
        let range = min(stringAnchor, head.string)...max(stringAnchor, head.string)
        return range.lowerBound <= 1 && range.upperBound >= count ? nil : range
    }
}

extension CursorMap {
    // MARK: Making and extending

    /// ⇧ with a movement key or a click: moves one end of the selection, or starts one at the
    /// cursor's beat.
    public func extended(
        _ selection: TabSelection?, from cursor: TabCursor, _ move: SelectionMove
    ) -> TabSelection {
        var new = selection ?? starting(at: cursor)
        guard bars.indices.contains(cursor.bar) else { return new }
        switch move {
        case .previousBar, .nextBar:
            new.isWholeBars = true
            new.head = moved(new.head, move == .nextBar ? .nextBar : .previousBar)
        case .stringUp, .stringDown:
            if new.stringAnchor == nil {
                new.stringAnchor = cursor.string
                new.head.string = cursor.string
            }
            new.head = moved(new.head, move == .stringDown ? .stringDown : .stringUp)
        case .previousBeat, .nextBeat:
            if new.isWholeBars { new = asBeats(new, voice: cursor.voice) }
            new.head = nextBeat(from: new.head, move == .nextBeat ? .nextMoment : .previousMoment)
        case .move(let move):
            if new.isWholeBars { new = asBeats(new, voice: cursor.voice) }
            new.head = moved(new.head, move)
        case .moment(let bar, let tick):
            if new.isWholeBars { new = asBeats(new, voice: cursor.voice) }
            guard bars.indices.contains(bar) else { return new }
            new.head = place(bar: bar, tick: tick, like: new.head)
        }
        return new
    }

    /// The cursor's bar, both voices.
    public func bar(at cursor: TabCursor) -> TabSelection {
        TabSelection(anchor: cursor, head: cursor, isWholeBars: true)
    }

    public var everything: TabSelection {
        TabSelection(anchor: start, head: moved(start, .songEnd), isWholeBars: true)
    }

    /// The cursor's beat; where its voice is still holding one, that one.
    private func starting(at cursor: TabCursor) -> TabSelection {
        let beat = bars.indices.contains(cursor.bar) ? moved(cursor, .voice(cursor.voice)) : cursor
        return TabSelection(anchor: beat, head: beat)
    }

    private func place(bar: Int, tick: Int, like cursor: TabCursor) -> TabCursor {
        let beat = bars[bar].voices[cursor.voice].first { $0.tick == tick }?.index
        return TabCursor(
            bar: bar, tick: tick, string: cursor.string, voice: cursor.voice, beat: beat)
    }

    /// The same bars from their first moment to their last, in one voice.
    private func asBeats(_ selection: TabSelection, voice: Int) -> TabSelection {
        var new = selection
        new.isWholeBars = false
        new.anchor.voice = voice
        new.head.voice = voice
        let isForwards = selection.ends.first == selection.anchor
        let first = moved(new.anchor, .firstMoment(ofBar: selection.bars.lowerBound))
        let last = moved(new.anchor, .lastMoment(ofBar: selection.bars.upperBound))
        let string = new.head.string
        new.anchor = isForwards ? first : last
        new.head = isForwards ? last : first
        new.head.string = string
        return new
    }

    /// The next beat of the cursor's own voice; the cursor itself when there is none.
    private func nextBeat(from cursor: TabCursor, _ move: CursorMove) -> TabCursor {
        var place = cursor
        while true {
            let next = moved(place, move)
            if next == place { return cursor }
            if next.beat != nil { return next }
            place = next
        }
    }

    // MARK: What is in it

    public func beats(in selection: TabSelection) -> [SelectedBeat] {
        let (first, last) = selection.ends
        let voices = selection.isWholeBars ? [0, 1] : [selection.head.voice]
        return bars.indices.clamped(to: selection.bars.lowerBound..<(selection.bars.upperBound + 1))
            .flatMap { bar in
                voices.flatMap { voice in
                    bars[bar].voices[voice].filter {
                        selection.isWholeBars
                            || (bar, $0.tick) >= (first.bar, first.tick)
                                && (bar, $0.tick) <= (last.bar, last.tick)
                    }
                    .map { SelectedBeat(bar: bar, voice: voice, beat: $0.index, tick: $0.tick) }
                }
            }
    }

    /// The places of the selected notes.
    public func numbers(in selection: TabSelection) -> Set<SelectedNumber> {
        let strings = selection.strings(of: stringNames.count)
        var places: Set<SelectedNumber> = []
        for selected in beats(in: selection) {
            guard
                let slot = bars[selected.bar].voices[selected.voice].first(where: {
                    $0.index == selected.beat
                })
            else { continue }
            for note in slot.beat.notes
            where strings?.contains(note.string) != false && note.value?.isTie != true {
                places.insert(
                    SelectedNumber(bar: selected.bar, tick: selected.tick, string: note.string))
            }
        }
        return places
    }

    /// The selected part of each bar.
    public func spans(of selection: TabSelection) -> [SelectedSpan] {
        let range = bars.indices.clamped(
            to: selection.bars.lowerBound..<(selection.bars.upperBound + 1))
        guard !selection.isWholeBars else {
            return range.map { SelectedSpan(bar: $0, from: nil, to: nil) }
        }
        let (first, last) = selection.ends
        let end =
            bars.indices.contains(last.bar)
            ? bars[last.bar].voices[last.voice].last { $0.tick <= last.tick } : nil
        return range.map { bar in
            var span = SelectedSpan(bar: bar, from: nil, to: nil)
            if bar == first.bar, first.tick > 0 { span.from = first.tick }
            if bar == last.bar {
                let to = end.map { $0.tick + $0.beat.ticks } ?? last.tick
                // Seven in the time of four come to a little under a whole bar.
                if to < bars[bar].length - 20 { span.to = max(to, last.tick) }
            }
            return span
        }
    }

    /// The status bar: "Bars 2–3 · 5 beats selected · melody".
    public func status(_ selection: TabSelection) -> String {
        let bars = Self.barWords(selection.bars)
        let strings = selection.strings(of: stringNames.count)
        let voice = selection.head.voice == 0 ? "melody" : "thumb"
        var parts: [String]
        if selection.isWholeBars, strings == nil {
            parts = ["\(bars) selected", "both voices"]
        } else {
            parts = [
                bars, "\(Self.beatWords(beats(in: selection).count)) selected",
                selection.isWholeBars ? "both voices" : voice,
            ]
        }
        if let strings { parts.append(stringWords(strings)) }
        return parts.joined(separator: " · ")
    }

    static func beatWords(_ count: Int) -> String { count == 1 ? "1 beat" : "\(count) beats" }

    /// "Bar 2", "Bars 2–3" (from 0-based bars).
    static func barWords(_ bars: ClosedRange<Int>) -> String {
        bars.count == 1
            ? "Bar \(bars.lowerBound + 1)" : "Bars \(bars.lowerBound + 1)–\(bars.upperBound + 1)"
    }

    /// "B string", "B and G strings", "B to D strings".
    func stringWords(_ strings: ClosedRange<Int>) -> String {
        let names = strings.compactMap { string -> String? in
            guard stringNames.indices.contains(string - 1) else { return nil }
            var name = stringNames[string - 1]
            if name.hasSuffix(" string") { name.removeLast(7) }
            let isEnd = name.hasPrefix("High ") || name.hasPrefix("Low ")
            return isEnd ? name.prefix(1).lowercased() + name.dropFirst() : name
        }
        guard let first = names.first, let last = names.last, names.count > 1 else {
            return "\(names.first ?? "") string"
        }
        return "\(first) \(names.count == 2 ? "and" : "to") \(last) strings"
    }
}
