/// What the assistant's commands need beyond the editor's keys (S9.2): marks that are set or taken
/// off, never toggled, and notes held on or cut in two without a change to how they sound.
extension NoteEditor {
    /// A stored beat of the track.
    struct BeatPlace {
        var bar: Int
        var voice: Int
        var index: Int
    }

    func beats(inBar bar: Int, voice: Int) -> [Beat] {
        song.tracks[track].measures[bar].voices[voice].beats
    }

    func cursor(at place: BeatPlace, string: Int) -> TabCursor {
        TabCursor(
            bar: place.bar,
            tick: beats(inBar: place.bar, voice: place.voice)[..<place.index]
                .reduce(0) { $0 + $1.ticks },
            string: string, voice: place.voice, beat: place.index)
    }

    private mutating func store(_ beats: [Beat], inBar bar: Int, voice: Int) {
        var changed = song
        changed.tracks[track].measures[bar].voices[voice].beats = beats
        let cursor = TabCursor(bar: bar, tick: 0, string: 1, voice: voice, beat: nil)
        record("AI Edit", after: changed, cursorBefore: cursor, cursorAfter: cursor)
    }

    // MARK: Marks

    /// Puts a mark on a beat or one of its notes, or takes it off. Without a string it is for the
    /// one note there, or when taken off for every note that has it.
    mutating func set(
        _ mark: Technique, _ isOn: Bool, string: Int?, at place: BeatPlace
    ) throws(AssistantRefusal) {
        let beat = beats(inBar: place.bar, voice: place.voice)[place.index]
        if beat.status == 2 || beat.notes.isEmpty {
            if isOn { throw AssistantRefusal("this is a rest: \(mark) needs a note") }
            return
        }
        if let string, !beat.notes.contains(where: { $0.string == string }) {
            throw AssistantRefusal("there is no note on the \(WrittenBeat.name(string)) string")
        }
        if isOn {
            try add(mark, string: string, to: beat, at: place)
        } else {
            remove(mark, string: string, from: beat, at: place)
        }
    }

    private mutating func add(
        _ mark: Technique, string: Int?, to beat: Beat, at place: BeatPlace
    ) throws(AssistantRefusal) {
        let note: Note
        if WrittenBeat.isForWholeBeat(mark) {
            note = beat.noteForBeatMarks
        } else if let own = beat.notes.first(where: { $0.string == string }) {
            note = own
        } else {
            let choice = mark == .tie ? beat.notes : beat.notes.filter(\.isStruck)
            guard let first = choice.first ?? beat.notes.first else { return }
            guard choice.count <= 1 else {
                throw AssistantRefusal("there are \(choice.count) notes: say which string")
            }
            note = first
        }
        let cursor = cursor(at: place, string: note.string)
        let has = techniques(at: cursor)?.on ?? []
        guard !has.contains(mark) else { return }
        if mark == .tie { return try hold(note.string, at: place) }
        guard !WrittenBeat.sizedMarks.contains(mark) || WrittenBeat.isOtherBend(mark, than: has)
        else {
            throw AssistantRefusal("\(mark) needs a size or a fret, which this can't give")
        }
        // The editor would make it a played note again.
        if note.value?.isDead == true, [.vibrato, .wideVibrato, .naturalHarmonic].contains(mark) {
            throw AssistantRefusal("this is a dead note, so it can't have \(mark)")
        }
        let outcome = toggle(mark, at: cursor)
        if !outcome.changed, let message = outcome.message { throw AssistantRefusal(message) }
    }

    private mutating func remove(
        _ mark: Technique, string: Int?, from beat: Beat, at place: BeatPlace
    ) {
        var changed = beat
        if mark == .wideVibrato {
            changed.setWideVibrato(false)
        } else if WrittenBeat.isForWholeBeat(mark) {
            if beat.wholeBeatTechniques.contains(mark) { changed.set(mark, false) }
        } else {
            for index in beat.notes.indices
            where string == nil || beat.notes[index].string == string {
                let cursor = cursor(at: place, string: beat.notes[index].string)
                guard techniques(at: cursor)?.on.contains(mark) == true else { continue }
                if mark == .tie {
                    _ = toggle(.tie, at: cursor)
                } else {
                    Self.set(mark, false, on: &changed.notes[index])
                }
            }
        }
        guard changed != beat else { return }
        var all = beats(inBar: place.bar, voice: place.voice)
        all[place.index] = changed
        store(all, inBar: place.bar, voice: place.voice)
    }

    // MARK: Holding

    /// Holds the note just before on this string through the beat. What that note does at its end
    /// (a hammer-on, a slide) it now does at the end of this beat; the editor's own tie, made on
    /// the note it would lead to, drops it.
    mutating func hold(_ string: Int, at place: BeatPlace) throws(AssistantRefusal) {
        let cursor = cursor(at: place, string: string)
        let beat = beats(inBar: place.bar, voice: place.voice)[place.index]
        let replaced = beat.notes.first { $0.string == string }
        guard replaced?.value?.isTie != true else { return }
        let source = placeBefore(place)
        let ends =
            source.flatMap { source in
                beats(inBar: source.bar, voice: source.voice)[source.index].notes
                    .first { $0.string == string }?.endings
            } ?? []
        let outcome = toggle(.tie, at: cursor)
        guard outcome.changed else {
            throw AssistantRefusal(outcome.message ?? "nothing can be held here")
        }
        let moved = replaced == nil ? ends : ends.subtracting(Note.joins)
        guard let source, !moved.isEmpty else { return }
        for (place, isOn) in [(source, false), (place, true)] {
            var all = beats(inBar: place.bar, voice: place.voice)
            for index in all[place.index].notes.indices
            where all[place.index].notes[index].string == string {
                for mark in moved { Self.set(mark, isOn, on: &all[place.index].notes[index]) }
            }
            store(all, inBar: place.bar, voice: place.voice)
        }
    }

    /// The beat just before in its voice; bars where the voice has nothing are skipped.
    private func placeBefore(_ place: BeatPlace) -> BeatPlace? {
        var end = place.index
        for bar in stride(from: place.bar, through: 0, by: -1) {
            let all = beats(inBar: bar, voice: place.voice)
            if let index = all[..<min(end, all.count)].lastIndex(where: { $0.status != 0 }) {
                return BeatPlace(bar: bar, voice: place.voice, index: index)
            }
            end = .max
        }
        return nil
    }

    // MARK: Cutting

    /// Makes a beat start at a moment where none does, so that a hit can sit there: by cutting a
    /// rest if a voice has one there, else a held note, which sounds the same. An empty bar is
    /// filled with rests first.
    mutating func startBeat(bar: Int, tick: Int) throws(AssistantRefusal) {
        guard beats(at: Moment(bar: bar, tick: tick)).isEmpty else { return }
        let signature = song.timeSignature(ofBar: bar)
        if [0, 1].allSatisfy({ beats(inBar: bar, voice: $0).allSatisfy { $0.status == 0 } }) {
            var rests = Beat.rests(from: 0, to: signature.ticks, in: signature).beats
            // Something may be stored on the empty beat that was there.
            if var first = beats(inBar: bar, voice: 1).first, let rest = rests.first {
                WrittenBeat.Length(rest).store(in: &first)
                first.status = 2
                rests[0] = first
            }
            store(rests, inBar: bar, voice: 1)
            return try startBeat(bar: bar, tick: tick)
        }
        // The thumb before the melody, a rest before a held note.
        var rests: [BeatPlace] = []
        var notes: [BeatPlace] = []
        for voice in [1, 0] {
            let cursor = TabCursor(bar: bar, tick: tick, string: 1, voice: voice, beat: nil)
            guard case .holding(let index) = Self.locate(cursor, in: song, track: track) else {
                continue
            }
            let place = BeatPlace(bar: bar, voice: voice, index: index)
            if beats(inBar: bar, voice: voice)[index].status == 2 {
                rests.append(place)
            } else {
                notes.append(place)
            }
        }
        var refusal: AssistantRefusal?
        for place in rests + notes {
            do throws(AssistantRefusal) {
                let pieces = try cut(place, at: tick, in: signature)
                var all = beats(inBar: bar, voice: place.voice)
                all.replaceSubrange(place.index...place.index, with: pieces)
                store(all, inBar: bar, voice: place.voice)
                return
            } catch { refusal = refusal ?? error }
        }
        // After both voices' last beats, the editor adds one.
        if let refusal { throw refusal }
    }

    private func cut(
        _ place: BeatPlace, at tick: Int, in signature: TimeSignature
    ) throws(AssistantRefusal) -> [Beat] {
        let all = beats(inBar: place.bar, voice: place.voice)
        let beat = all[place.index]
        let isRest = beat.status == 2 || beat.notes.isEmpty
        let start = all[..<place.index].reduce(0) { $0 + $1.ticks }
        if !isRest, let shaped = beat.shapedOverItsLength {
            throw AssistantRefusal("the note held here has a \(shaped), so it can't be cut in two")
        }
        var pieces: [Beat] = []
        for (from, to) in [(start, tick), (tick, start + beat.ticks)] {
            if !isRest, let one = WrittenBeat.Length(ticks: to - from) {
                var piece = Beat()
                one.store(in: &piece)
                pieces.append(piece)
            } else {
                pieces += Beat.rests(from: from, to: to, in: signature).beats
            }
        }
        guard pieces.reduce(0, { $0 + BarCheck.units($1) }) == BarCheck.units(beat) else {
            throw AssistantRefusal("no note length ends exactly here")
        }
        let frets = song.tracks[track].resolvedFrets()[place.bar][place.voice][place.index]
        let held = zip(beat.notes, frets).filter { $0.0.value?.isDead != true }
        let last = pieces.count - 1
        return pieces.enumerated().map { index, length in
            var piece = index == 0 ? beat : Beat(status: isRest || held.isEmpty ? 2 : nil)
            WrittenBeat.Length(length).store(in: &piece)
            if index > 0, !isRest {
                piece.notes = held.map { note, fret in
                    var part = Note(
                        string: note.string, value: NoteValue(kind: 2, fret: Int8(fret)),
                        dynamic: note.dynamic)
                    if index == last {
                        for mark in note.endings { Self.set(mark, true, on: &part) }
                    }
                    return part
                }
            } else if last > 0 {
                for position in piece.notes.indices
                where piece.notes[position].value?.isDead != true {
                    for mark in piece.notes[position].endings {
                        Self.set(mark, false, on: &piece.notes[position])
                    }
                }
            }
            return piece
        }
    }
}

extension Note {
    static let joins: Set<Technique> = [.hammer, .legatoSlide, .shiftSlide]

    /// What it does at its end. On a held note these are on the last part.
    fileprivate var endings: Set<Technique> {
        let slide = effects?.slide ?? 0
        let all: [(Technique, Bool)] = [
            (.hammer, effects?.isHammer == true), (.shiftSlide, slide & 0x01 != 0),
            (.legatoSlide, slide & 0x02 != 0), (.slideOutDown, slide & 0x04 != 0),
            (.slideOutUp, slide & 0x08 != 0),
        ]
        return Set(all.filter(\.1).map(\.0))
    }
}

extension Beat {
    /// The note a mark of the whole beat is put on: a played one if there is one, as held notes
    /// take none. The beat must have notes.
    var noteForBeatMarks: Note {
        notes.first { $0.value?.kind == 1 } ?? notes.first(where: \.isStruck) ?? notes[0]
    }

    /// Something whose shape would change if the note were cut.
    fileprivate var shapedOverItsLength: String? {
        if effects?.tremoloBar != nil { return "tremolo bar" }
        for note in notes {
            if note.effects?.bend != nil { return "bend" }
            if note.effects?.trill != nil { return "trill" }
            if note.effects?.tremoloPicking != nil { return "tremolo" }
        }
        return nil
    }
}
