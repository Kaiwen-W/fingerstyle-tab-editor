/// Where the editing cursor is: a moment in a bar, a string and a voice.
public struct TabCursor: Equatable, Sendable {
    /// 0-based bar.
    public var bar: Int
    /// Ticks from the bar's start (a crotchet is 960).
    public var tick: Int
    /// 1 = highest string.
    public var string: Int
    /// 0 = voice 1, 1 = voice 2.
    public var voice: Int
    /// The beat the cursor is on, as an index into the voice's stored beats; nil when none
    /// starts here: a free place, or the middle of a longer note or rest.
    public var beat: Int?

    public init(bar: Int, tick: Int, string: Int, voice: Int, beat: Int?) {
        self.bar = bar
        self.tick = tick
        self.string = string
        self.voice = voice
        self.beat = beat
    }
}

/// What a movement key asks for (plan.md §5, "S3.1 Move").
public enum CursorMove: Equatable, Sendable {
    case previousMoment, nextMoment, stringUp, stringDown, previousBar, nextBar
    case songStart, songEnd, previousSection, nextSection
    /// The app knows which bars share a line; line start and end become these.
    case firstMoment(ofBar: Int)
    case lastMoment(ofBar: Int)
    case otherVoice
    /// 0 = voice 1, 1 = voice 2.
    case voice(Int)
}

/// One track's moments, worked out once, and the rules for moving the cursor through them.
/// Moving never changes the song: the cursor only visits beats that are already there.
public struct CursorMap: Sendable {
    struct BeatSlot: Sendable {
        /// Index into the voice's stored beats.
        var index: Int
        var tick: Int
        var beat: Beat
        var frets: [Int]
    }

    struct BarSlots: Sendable {
        /// Each voice's beats that take time (empty beats are skipped, as on the page).
        var voices: [[BeatSlot]]
        /// Every moment a beat starts in either voice; [0] for a bar with none.
        var moments: [Int]
        /// tick → string → the voice whose number is drawn there (voice 1 wins a shared string;
        /// held notes aren't drawn).
        var drawn: [Int: [Int: Int]]
        var isEmpty: Bool
        /// One beat of the time signature, in ticks.
        var unit: Int
        /// How long the time signature makes the bar, in ticks.
        var length: Int
        /// Each voice's free place: the end of its last beat, when its bar isn't full yet.
        var free: [Int?]

        /// Where ← and → stop in a voice.
        func stops(_ voice: Int) -> [Int] {
            guard free.indices.contains(voice), let end = free[voice], !moments.contains(end)
            else { return moments }
            return (moments + [end]).sorted()
        }
    }

    let bars: [BarSlots]
    let stringNames: [String]
    /// Each string's open pitch, highest string first.
    private let openPitches: [Int]
    private let check: BarCheck
    /// The first bar of each section (bar 1 always starts one), and its name if it has a marker.
    private let sections: [(bar: Int, name: String?)]

    public init(song: Song, track trackIndex: Int) {
        check = BarCheck(song: song, track: trackIndex)
        guard song.tracks.indices.contains(trackIndex) else {
            bars = []
            stringNames = []
            openPitches = []
            sections = []
            return
        }
        let track = song.tracks[trackIndex]
        let count = min(song.measureHeaders.count, track.measures.count)
        let frets = track.resolvedFrets()
        let strings = track.openStrings.count
        let problems = check.problems
        bars = (0..<count).map { index in
            var drawn: [Int: [Int: Int]] = [:]
            var starts = Set<Int>()
            let voices = (0..<2).map { voiceIndex -> [BeatSlot] in
                let measure = track.measures[index]
                guard measure.voices.indices.contains(voiceIndex) else { return [] }
                var tick = 0
                var slots: [BeatSlot] = []
                for (beatIndex, beat) in measure.voices[voiceIndex].beats.enumerated()
                where beat.status != 0 {
                    slots.append(
                        BeatSlot(
                            index: beatIndex, tick: tick, beat: beat,
                            frets: frets[index][voiceIndex][beatIndex]))
                    starts.insert(tick)
                    for note in beat.notes
                    where (1...max(1, strings)).contains(note.string)
                        && note.value?.isTie != true && drawn[tick]?[note.string] == nil
                    {
                        drawn[tick, default: [:]][note.string] = voiceIndex
                    }
                    tick += beat.ticks
                }
                return slots
            }
            return BarSlots(
                voices: voices, moments: starts.isEmpty ? [0] : starts.sorted(), drawn: drawn,
                isEmpty: starts.isEmpty,
                unit: song.timeSignature(ofBar: index).beatTicks,
                length: song.timeSignature(ofBar: index).ticks,
                free: voices.indices.map { voice in
                    let isShort =
                        problems[index]?.contains { $0.voice == voice && !$0.isTooLong } == true
                    return isShort ? voices[voice].last.map { $0.tick + $0.beat.ticks } : nil
                })
        }
        let open = track.openStrings  // lowest first
        openPitches = open.reversed().map { Int($0) }
        stringNames = (1...max(1, strings)).map { string in
            guard open.count >= string else { return "String \(string)" }
            let name = SongOverview.noteName(Int(open[open.count - string]))
            let sameEnds =
                open.count > 1
                && SongOverview.noteName(Int(open[0]))
                    == SongOverview.noteName(Int(open[open.count - 1]))
            if sameEnds && string == 1 { return "High \(name.lowercased()) string" }
            if sameEnds && string == open.count { return "Low \(name) string" }
            return "\(name) string"
        }
        var sections: [(bar: Int, name: String?)] = []
        for index in 0..<count {
            let marker = song.measureHeaders[index].marker
            if index == 0 || marker != nil {
                sections.append((index, marker.map(SongOverview.sectionName)))
            }
        }
        self.sections = sections
    }

    public var barCount: Int { bars.count }

    /// Bar 1, its first moment, the top string, voice 1.
    public var start: TabCursor {
        guard !bars.isEmpty else {
            return TabCursor(bar: 0, tick: 0, string: 1, voice: 0, beat: nil)
        }
        return staying(bar: 0, tick: bars[0].moments[0], string: 1, voice: 0)
    }

    public func moments(inBar bar: Int) -> [Int] {
        bars.indices.contains(bar) ? bars[bar].moments : []
    }

    /// A click: the cursor at a moment and string, in the voice of the number drawn there; on an
    /// empty slot it keeps `voice`.
    public func cursor(bar: Int, tick: Int, string: Int, voice: Int) -> TabCursor {
        guard bars.indices.contains(bar) else {
            return TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: nil)
        }
        return staying(
            bar: bar, tick: tick, string: string, voice: bars[bar].drawn[tick]?[string] ?? voice)
    }

    /// The cursor at another moment, keeping its string and voice whatever is there: it follows
    /// the music this way (S5.4).
    public func following(_ cursor: TabCursor, bar: Int, tick: Int) -> TabCursor {
        bars.indices.contains(bar) ? stay(cursor, bar: bar, tick: tick) : cursor
    }

    /// The cursor in another version of the song: at the last moment that isn't after it, keeping
    /// its string and voice.
    func nearest(to cursor: TabCursor) -> TabCursor {
        guard !bars.isEmpty else { return cursor }
        let bar = min(max(0, cursor.bar), bars.count - 1)
        let tick = bar == cursor.bar ? cursor.tick : 0
        let moments = bars[bar].stops(cursor.voice)
        return following(cursor, bar: bar, tick: moments.last { $0 <= tick } ?? 0)
    }

    /// Where `move` takes the cursor; the cursor itself when it can go no further.
    public func moved(_ cursor: TabCursor, _ move: CursorMove) -> TabCursor {
        guard bars.indices.contains(cursor.bar) else { return cursor }
        let stops = bars[cursor.bar].stops(cursor.voice)
        switch move {
        case .nextMoment:
            if let next = stops.first(where: { $0 > cursor.tick }) {
                return stay(cursor, bar: cursor.bar, tick: next)
            }
            return cursor.bar + 1 < bars.count ? first(cursor, bar: cursor.bar + 1) : cursor
        case .previousMoment:
            if let previous = stops.last(where: { $0 < cursor.tick }) {
                return stay(cursor, bar: cursor.bar, tick: previous)
            }
            guard cursor.bar > 0, let last = bars[cursor.bar - 1].stops(cursor.voice).last else {
                return cursor
            }
            return stay(cursor, bar: cursor.bar - 1, tick: last)
        case .stringUp, .stringDown:
            let string = cursor.string + (move == .stringDown ? 1 : -1)
            guard stringNames.indices.contains(string - 1) else { return cursor }
            return staying(
                bar: cursor.bar, tick: cursor.tick, string: string, voice: cursor.voice)
        case .nextBar:
            return cursor.bar + 1 < bars.count ? first(cursor, bar: cursor.bar + 1) : cursor
        case .previousBar:
            return cursor.bar > 0 ? first(cursor, bar: cursor.bar - 1) : cursor
        case .songStart:
            return first(cursor, bar: 0)
        case .songEnd:
            return last(cursor, bar: bars.count - 1)
        case .firstMoment(let bar):
            return first(cursor, bar: min(max(bar, 0), bars.count - 1))
        case .lastMoment(let bar):
            return last(cursor, bar: min(max(bar, 0), bars.count - 1))
        case .nextSection:
            guard let next = sections.first(where: { $0.bar > cursor.bar }) else { return cursor }
            return first(cursor, bar: next.bar)
        case .previousSection:
            // Inside a section, back to its start; from its start, to the previous section.
            let earlier = sections.last { section in
                section.bar < cursor.bar
                    || (section.bar == cursor.bar && cursor.tick > bars[section.bar].moments[0])
            }
            guard let earlier else { return cursor }
            return first(cursor, bar: earlier.bar)
        case .otherVoice:
            return choosing(voice: 1 - cursor.voice, from: cursor)
        case .voice(let voice):
            return choosing(voice: voice, from: cursor)
        }
    }

    /// The beat's place in its voice, or the time in the bar where the voice has no beat.
    public func beatNumber(at cursor: TabCursor) -> String {
        guard bars.indices.contains(cursor.bar) else { return "" }
        let slots = bars[cursor.bar]
        let beats = slots.voices.indices.contains(cursor.voice) ? slots.voices[cursor.voice] : []
        return beats.firstIndex { $0.index == cursor.beat }.map { "\($0 + 1)" }
            ?? Self.beatNumber(cursor.tick, unit: slots.unit)
    }

    /// The status bar: "Bar 2 of 89 · Intro · Beat 3 of 7 · Voice 1 (melody) · B string ·
    /// Quaver · Fret 5 · Loudness mf", and what's wrong when the voice doesn't add up to its bar.
    public func status(_ cursor: TabCursor) -> String {
        guard bars.indices.contains(cursor.bar) else { return "" }
        let slots = bars[cursor.bar]
        var parts = ["Bar \(cursor.bar + 1) of \(bars.count)"]
        if let name = sections.last(where: { $0.bar <= cursor.bar })?.name { parts.append(name) }
        let voiceBeats =
            slots.voices.indices.contains(cursor.voice) ? slots.voices[cursor.voice] : []
        let position = voiceBeats.firstIndex { $0.index == cursor.beat }
        if let position {
            parts.append("Beat \(position + 1) of \(voiceBeats.count)")
        } else {
            parts.append(
                slots.isEmpty
                    ? "Empty bar"
                    : voiceBeats.isEmpty
                        ? "Empty voice" : "Beat " + Self.beatNumber(cursor.tick, unit: slots.unit))
        }
        parts.append(cursor.voice == 0 ? "Voice 1 (melody)" : "Voice 2 (thumb)")
        if stringNames.indices.contains(cursor.string - 1) {
            parts.append(stringNames[cursor.string - 1])
        }
        if let position {
            let slot = voiceBeats[position]
            let isRest = slot.beat.status == 2
            parts.append(Self.lengthName(slot.beat, isRest: isRest))
            if !isRest {
                parts.append(Self.noteText(slot, string: cursor.string))
                if let note = slot.beat.struckNotes.first(where: { $0.string == cursor.string }) {
                    parts.append("Loudness \(note.level.label)")
                }
                let words = techniqueWords(slot, at: cursor)
                if !words.isEmpty { parts.append(words) }
            }
        } else if let slot = soundingBeat(in: slots, voice: cursor.voice, at: cursor.tick) {
            let length = NoteLength.phrase(for: slot.beat)
            parts.append(slot.beat.status == 2 ? "In \(length) rest" : "Holding \(length)")
        } else if !voiceBeats.isEmpty {
            parts.append(slots.free[cursor.voice] == nil ? "The bar is full" : "No beat yet")
        }
        // For the moment, whichever voice's beat it is stored on.
        let hits = slots.voices.indices.flatMap {
            startingBeat(in: slots, voice: $0, at: cursor.tick)?.beat.hits ?? []
        }
        parts += GuitarHit.allCases.filter(hits.contains).map(\.title)
        if let problem = check.problems[cursor.bar]?.first(where: { $0.voice == cursor.voice }) {
            parts.append("This bar: \(problem.text)")
        }
        return parts.joined(separator: " · ")
    }

    /// The technique panel's title: "Fret 5 on the B string".
    public func noteTitle(_ cursor: TabCursor) -> String {
        guard bars.indices.contains(cursor.bar), stringNames.indices.contains(cursor.string - 1)
        else { return "" }
        let name = stringNames[cursor.string - 1]
        let isEnd = name.hasPrefix("High ") || name.hasPrefix("Low ")
        let place = " on the " + (isEnd ? name.prefix(1).lowercased() + name.dropFirst() : name)
        guard
            let slot = startingBeat(in: bars[cursor.bar], voice: cursor.voice, at: cursor.tick),
            slot.beat.status != 2
        else { return "No note" + place }
        return Self.noteText(slot, string: cursor.string) + place
    }

    // MARK: Helpers

    /// The techniques of the note at the cursor: "Hammer-on, full bend".
    private func techniqueWords(_ slot: BeatSlot, at cursor: TabCursor) -> String {
        guard let position = slot.beat.notes.firstIndex(where: { $0.string == cursor.string })
        else { return "" }
        let fret = slot.frets[position]
        let has = NoteTechniques(
            slot.beat.notes[position], in: slot.beat, fret: fret,
            openPitch: openPitches.indices.contains(cursor.string - 1)
                ? openPitches[cursor.string - 1] : 0)
        // Joined to a lower fret, it is a pull-off (as the tab's H and P say).
        let later =
            bars[cursor.bar].voices[cursor.voice].filter { $0.tick > slot.tick }
            + (cursor.bar + 1 < bars.count ? bars[cursor.bar + 1].voices[cursor.voice] : [])
        let next = later.lazy.compactMap { slot in
            slot.beat.notes.firstIndex { $0.string == cursor.string }.map { slot.frets[$0] }
        }.first
        return has.words(isPullOff: next.map { $0 < fret } ?? false)
    }

    private func startingBeat(in slots: BarSlots, voice: Int, at tick: Int) -> BeatSlot? {
        guard slots.voices.indices.contains(voice) else { return nil }
        return slots.voices[voice].first { $0.tick == tick }
    }

    /// The beat sounding at `tick`; nil after the voice's last one ends.
    private func soundingBeat(in slots: BarSlots, voice: Int, at tick: Int) -> BeatSlot? {
        guard slots.voices.indices.contains(voice) else { return nil }
        return slots.voices[voice].last { $0.tick <= tick && tick < $0.tick + $0.beat.ticks }
    }

    /// The cursor in `voice`, whatever else is there.
    private func staying(bar: Int, tick: Int, string: Int, voice: Int) -> TabCursor {
        let beat = startingBeat(in: bars[bar], voice: voice, at: tick)
        return TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat?.index)
    }

    private func stay(_ cursor: TabCursor, bar: Int, tick: Int) -> TabCursor {
        staying(bar: bar, tick: tick, string: cursor.string, voice: cursor.voice)
    }

    /// Which beat of the bar a moment is on: "3", "2½".
    private static func beatNumber(_ tick: Int, unit: Int) -> String {
        BarCheck.amount((tick + unit) * BarCheck.parts, of: unit * BarCheck.parts)
    }

    private func first(_ cursor: TabCursor, bar: Int) -> TabCursor {
        stay(cursor, bar: bar, tick: bars[bar].moments[0])
    }

    private func last(_ cursor: TabCursor, bar: Int) -> TabCursor {
        stay(cursor, bar: bar, tick: bars[bar].moments[bars[bar].moments.count - 1])
    }

    /// Tab, ⌥↑ and ⌥↓: the chosen voice's beat sounding now, moving back to where it starts; the
    /// same moment where it has none.
    private func choosing(voice: Int, from cursor: TabCursor) -> TabCursor {
        var chosen = cursor
        chosen.voice = voice
        guard let beat = soundingBeat(in: bars[cursor.bar], voice: voice, at: cursor.tick) else {
            chosen.beat = nil
            return chosen
        }
        chosen.tick = beat.tick
        chosen.beat = beat.index
        return chosen
    }

    private static func lengthName(_ beat: Beat, isRest: Bool) -> String {
        var name = NoteLength.name(of: beat.duration) ?? "Unknown length"
        if beat.isDotted { name = "Dotted " + name.lowercased() }
        if isRest { name += " rest" }
        switch beat.tuplet {
        case nil, 1?: break
        case 3?: name += " (triplet)"
        case let count?: name += " (\(count)-tuplet)"
        }
        return name
    }

    private static func noteText(_ slot: BeatSlot, string: Int) -> String {
        guard let index = slot.beat.notes.firstIndex(where: { $0.string == string }) else {
            return "No note"
        }
        let note = slot.beat.notes[index]
        let fret = index < slot.frets.count ? slot.frets[index] : 0
        if note.value?.isTie == true { return "Held \(fret)" }
        if note.value?.isDead == true { return "Dead note" }
        return "Fret \(fret)"
    }
}
