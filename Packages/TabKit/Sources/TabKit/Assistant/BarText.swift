import Foundation

/// New text for the voices of one bar, as `SongText` writes them (without the voice's name).
public struct BarRewrite: Equatable, Sendable {
    /// 1 is the first bar.
    public var bar: Int
    /// nil leaves the voice as it is; an empty text empties it.
    public var melody: String?
    public var thumb: String?

    public init(bar: Int, melody: String? = nil, thumb: String? = nil) {
        (self.bar, self.melody, self.thumb) = (bar, melody, thumb)
    }
}

/// Why something the assistant asked for wasn't done, in words it can act on.
public struct AssistantRefusal: Error, Equatable, CustomStringConvertible {
    public var description: String

    init(_ description: String) { self.description = description }
}

/// Reads the assistant's text back into bars (S9.1).
///
/// Each new beat is laid over the old one that started at the same place in its voice, and only
/// what the text says differently is changed. So a bar's own text gives back the same bar, and
/// what the text doesn't show is kept: loudness, fingers, the fret under a dead note, a bend's
/// size, a tempo change. A chord name or text that is left out is kept too.
public enum BarText {
    public struct Rewritten: Equatable, Sendable {
        public var song: Song
        /// Chord names, texts and words that went with their beats, for the assistant to put back
        /// if it wants to: "bar 3 melody beat 2: the chord name “Em7” went with its beat".
        public var lost: [String]
    }

    static let voices = ["melody", "thumb"]

    /// A track the app shows: six strings, no drums.
    static func isGuitar(_ track: Int, in song: Song) -> Bool {
        SongOverview(song, fileName: "").guitarTracks.contains { $0.trackIndex == track }
    }

    /// All the bars or none: the first thing that is wrong refuses the whole call.
    public static func rewrite(
        _ bars: [BarRewrite], in song: Song, track: Int
    ) throws(AssistantRefusal) -> Rewritten {
        guard isGuitar(track, in: song)
        else { throw AssistantRefusal("only a six-string guitar track can be changed") }
        var rewriter = BarRewriter(song: song, track: track)
        var seen: Set<Int> = []
        for item in bars {
            guard item.bar >= 1, item.bar <= song.tracks[track].measures.count else {
                throw AssistantRefusal(
                    "there is no bar \(item.bar): the song has bars 1 to "
                        + "\(song.tracks[track].measures.count)")
            }
            guard seen.insert(item.bar).inserted else {
                throw AssistantRefusal("bar \(item.bar) is given twice: give each bar once")
            }
            for (voice, text) in [item.melody, item.thumb].enumerated() {
                if let text { try rewriter.replace(bar: item.bar - 1, voice: voice, with: text) }
            }
        }
        return try rewriter.finish()
    }
}

/// One call's work on a copy of the song.
private struct BarRewriter {
    /// A voice of a bar.
    struct Part: Hashable {
        var bar: Int
        var voice: Int
    }

    /// A new beat: what the text asks for, and where it is stored.
    struct Asked {
        var beat: WrittenBeat
        var index: Int
        /// In units of `BarCheck`, from the bar's start.
        var place: Int
    }

    let before: Song
    let track: Int
    let highestFret: Int
    let oldFrets: [[[[Int]]]]
    var song: Song
    var asked: [Part: [Asked]] = [:]
    /// Old beats that aren't there any more, and those left without a note for their word.
    var gone: [(part: Part, place: Int, beat: Beat)] = []
    var wordless: [(part: Part, place: Int, beat: Beat)] = []

    init(song: Song, track: Int) {
        // Each beat carries its word along (LyricsEditing.swift).
        var song = song
        song.attachWords()
        (before, self.song, self.track) = (song, song, track)
        highestFret = NoteEditor(song: song, track: track).highestFret
        oldFrets = song.tracks[track].resolvedFrets()
    }

    /// The bars' parts in reading order.
    private var parts: [Part] { asked.keys.sorted { ($0.bar, $0.voice) < ($1.bar, $1.voice) } }

    private func name(_ part: Part, at place: Int? = nil) -> String {
        let signature = before.timeSignature(ofBar: part.bar)
        return "bar \(part.bar + 1) \(BarText.voices[part.voice])"
            + (place.map { " beat \(WrittenBeat.place($0, in: signature))" } ?? "")
    }

    private func within<Result>(
        _ place: String, _ work: () throws(AssistantRefusal) -> Result
    ) throws(AssistantRefusal) -> Result {
        do { return try work() } catch { throw AssistantRefusal("\(place): \(error)") }
    }

    // MARK: Laying new beats over the old ones

    mutating func replace(bar: Int, voice: Int, with text: String) throws(AssistantRefusal) {
        let part = Part(bar: bar, voice: voice)
        let pieces = try within(name(part)) { () throws(AssistantRefusal) in
            try WrittenBeat.split(text, at: ";").map(\.trimmed).filter { !$0.isEmpty }
        }
        var new: [WrittenBeat] = []
        for piece in pieces {
            new.append(
                try within("\(name(part)), in “\(piece)”") { () throws(AssistantRefusal) in
                    try WrittenBeat(reading: piece)
                })
        }
        let old = before.tracks[track].measures[bar].voices[voice].beats
        // Beats that take no time: the only ones in a voice with nothing in it, but Guitar Pro
        // can leave one among others.
        let wasEmpty = old.allSatisfy { $0.status == 0 }
        asked[part] = []
        if new.isEmpty && wasEmpty { return }

        var start = 0
        var waiting = old.indices.map { index in
            defer { start += BarCheck.units(old[index]) }
            return (place: start, index: index)
        }[...]
        var beats: [Beat] = []
        var place = 0
        var passed: [(part: Part, place: Int, beat: Beat)] = []
        /// Passes the old beats up to `place`, and gives the one that starts just there.
        func oldBeat(at place: Int) -> Int? {
            while let next = waiting.first, next.place <= place {
                waiting.removeFirst()
                if old[next.index].status == 0, !wasEmpty {
                    beats.append(old[next.index])
                } else if next.place == place {
                    return next.index
                } else {
                    passed.append((part, next.place, old[next.index]))
                }
            }
            return nil
        }
        for var wanted in new {
            let index = oldBeat(at: place)
            let beat = try within(name(part, at: place)) { () throws(AssistantRefusal) in
                try lay(
                    &wanted, over: index.map { old[$0] },
                    frets: index.map { oldFrets[bar][voice][$0] } ?? [],
                    loudness: loudness(after: beats, in: part))
            }
            if let index, old[index].takesWord, !beat.takesWord {
                wordless.append((part, place, old[index]))
            }
            asked[part]?.append(Asked(beat: wanted, index: beats.count, place: place))
            beats.append(beat)
            place += BarCheck.units(beat)
        }
        _ = oldBeat(at: .max)
        for (_, place, beat) in passed { try checkSound(of: beat, name(part, at: place)) }
        gone += passed
        song.tracks[track].measures[bar].voices[voice].beats = beats
        try checkLength(of: part)
    }

    /// `old` with what `wanted` says differently. In `wanted`, a chord name and text that were
    /// left out are filled in.
    private func lay(
        _ wanted: inout WrittenBeat, over old: Beat?, frets: [Int], loudness: Int8?
    ) throws(AssistantRefusal) -> Beat {
        var beat = old ?? Beat()
        let shown = old.map { WrittenBeat($0, frets: frets, in: before.tracks[track]) }
        if wanted.length != shown?.length { wanted.length.store(in: &beat) }
        if wanted.notes.isEmpty {
            if beat.status == 0 || shown?.notes.isEmpty != true {
                beat.notes = []
                beat.status = 2
            }
        } else {
            if beat.status == 2 { beat.notes = [] }
            if beat.status == 2 || beat.status == 0 { beat.status = nil }
            let stored = beat.notes
            var notes: [Note] = []
            for note in wanted.notes {
                let was = stored.first { $0.string == note.string }
                let new = Note(
                    string: note.string, dynamic: stored.first.map(\.dynamic) ?? loudness)
                notes.append(
                    try lay(
                        note, over: was ?? new,
                        shown: shown?.notes.first { $0.string == note.string }))
            }
            beat.notes = notes
            for note in wanted.notes
            where !note.isHeld && !stored.contains(where: { $0.string == note.string }) {
                beat.matchWholeBeat(onString: note.string)
            }
        }
        for mark in shown?.marks.subtracting(wanted.marks) ?? [] {
            if mark == .wideVibrato { beat.setWideVibrato(false) } else { beat.set(mark, false) }
        }
        try layWords(&wanted, over: shown, in: &beat)
        return beat
    }

    /// Marks are only taken off here: `addMarks` puts them on.
    private func lay(
        _ wanted: WrittenBeat.Note, over old: Note, shown: WrittenBeat.Note?
    ) throws(AssistantRefusal) -> Note {
        var note = old
        if wanted.fret != shown?.fret || wanted.isHeld != shown?.isHeld || shown == nil {
            if let fret = wanted.fret, fret > highestFret {
                throw AssistantRefusal(
                    "\(wanted.name) is above this guitar's highest fret (\(highestFret))")
            }
            let fret = Int8(clamping: wanted.fret ?? shown?.fret ?? 0)
            if wanted.isHeld {
                guard wanted.fret != nil else {
                    throw AssistantRefusal("\(wanted.written): a dead note can't be held")
                }
                // Nothing of a played note is left hidden on a held one, as in the editor.
                if shown?.isHeld != true { note = Note(string: old.string, dynamic: old.dynamic) }
                note.value = NoteValue(kind: 2, fret: fret)
            } else {
                note.value = NoteValue(kind: 1, fret: fret)
                if wanted.fret == nil {
                    NoteEditor.set(.dead, true, on: &note)
                } else if let from = shown?.fret {
                    note.moveHarmonic(
                        from: from, to: Int(fret),
                        openPitch: NoteEditor.openPitch(
                            of: old.string, in: before.tracks[track]))
                }
            }
        }
        for mark in shown?.marks.subtracting(wanted.marks) ?? [] where mark != .tie {
            // One kind of bend made into the other keeps its size (`addMarks`).
            if Self.bends.contains(mark), !Self.bends.isDisjoint(with: wanted.marks) { continue }
            NoteEditor.set(mark, false, on: &note)
        }
        return note
    }

    /// The chord name, the hits and the text.
    private func layWords(
        _ wanted: inout WrittenBeat, over shown: WrittenBeat?, in beat: inout Beat
    ) throws(AssistantRefusal) {
        func filled(_ new: String?, _ old: String?) -> String? {
            guard let new else { return old }
            return new.isEmpty ? nil : new.precomposedStringWithCanonicalMapping
        }
        wanted.chord = filled(wanted.chord, shown?.chord)
        wanted.text = filled(wanted.text, shown?.text)
        if wanted.chord != shown?.chord {
            let name = wanted.chord?.trimmed ?? ""
            if let message = NoteEditor.refusal(ofChordName: name) {
                throw AssistantRefusal(message)
            }
            wanted.chord = name.isEmpty ? nil : name
            beat.setChordName(name)
        }
        guard wanted.text != shown?.text || wanted.hits != shown?.hits ?? [] else { return }
        var words = beat.textBesideHits
        if wanted.text != shown?.text {
            let unstorable = LyricText.unstorable(in: wanted.text ?? "")
            guard unstorable.isEmpty else {
                throw AssistantRefusal(LyricText.cannotStore(unstorable))
            }
            // A chord name stored as text makes room for the text.
            if let name = wanted.chord, words?.trimmed == name { beat.setChordName(name) }
            words = wanted.text
        }
        beat.setText(hits: wanted.hits, beside: words)
        guard beat.text?.unicodeScalars.count ?? 0 <= Int(UInt8.max) else {
            throw AssistantRefusal("the text is too long: a beat has room for 255 characters")
        }
    }

    /// For a new note where the old beat has none to go by: the note before it in its voice, else
    /// the nearest in its voice, else in the other.
    private func loudness(after beats: [Beat], in part: Part) -> Int8? {
        if let last = beats.last(where: { !$0.notes.isEmpty })?.notes.first { return last.dynamic }
        return [part.voice, 1 - part.voice].lazy.compactMap {
            NoteEditor.neighbourDynamic(
                bar: part.bar, index: -1, voice: $0, in: before.tracks[track])
        }.first
    }

    // MARK: What went with its beat

    /// The text doesn't show a tempo change, so it can't be taken away by mistake.
    private func checkSound(of beat: Beat, _ name: String) throws(AssistantRefusal) {
        guard beat.mixTableChange == nil else {
            throw AssistantRefusal(
                "\(name): a beat has to start here, because the tempo or the sound changes on it")
        }
    }

    /// In reading order. A name or text written on another beat of the bar has only moved.
    private func lost() -> [String] {
        func isFewer(_ value: String, _ words: (Beat) -> String?, inBar bar: Int) -> Bool {
            let counts = [song, before].map { song in
                song.tracks[track].measures[bar].voices.flatMap(\.beats)
                    .count { words($0) == value }
            }
            return counts[0] < counts[1]
        }
        func word(_ beat: Beat) -> [String] {
            guard beat.takesWord, let word = beat.word.syllable?.text, !word.isEmpty else {
                return []
            }
            return ["the word “\(word)” went with its note"]
        }
        let reports =
            gone.map { part, place, beat in
                var reports: [String] = []
                let (chord, text) = (beat.chordName, beat.textBesideHits)
                if let chord, isFewer(chord, \.chordName, inBar: part.bar) {
                    reports.append("the chord name “\(chord)” went with its beat")
                }
                if let text, text.trimmed != chord,
                    isFewer(text, \.textBesideHits, inBar: part.bar)
                {
                    reports.append("the text “\(text)” went with its beat")
                }
                return (part, place, reports + word(beat))
            } + wordless.map { ($0.part, $0.place, word($0.beat)) }
        return reports.sorted { ($0.0.bar, $0.0.voice, $0.1) < ($1.0.bar, $1.0.voice, $1.1) }
            .flatMap { part, place, reports in
                reports.map { "\(name(part, at: place)): \($0)" }
            }
    }

    // MARK: Checks

    /// The bar must be full, or be as it was: some files have bars that never added up.
    private func checkLength(of part: Part) throws(AssistantRefusal) {
        guard let problem = problem(song, part), problem != self.problem(before, part) else {
            return
        }
        let signature = song.timeSignature(ofBar: part.bar)
        throw AssistantRefusal(
            "\(name(part)): \(problem.text); the bar is "
                + "\(signature.numerator)/\(signature.denominator)")
    }

    private func problem(_ song: Song, _ part: Part) -> BarCheck.Problem? {
        BarCheck.fill(song: song, track: track, bar: part.bar, voice: part.voice)?.problem
    }

    /// A held note and what is just before it in its voice.
    private struct Held {
        struct Key: Hashable {
            var part: Part
            var place: Int
            var string: Int
        }

        var key: Key
        var fret: Int
        /// Why nothing is there to hold.
        var problem: String?
    }

    private func heldNotes(in song: Song, frets: [[[[Int]]]]) -> [Held] {
        var result: [Held] = []
        for voice in BarText.voices.indices {
            var last: Beat?
            for (bar, measure) in song.tracks[track].measures.enumerated()
            where measure.voices.indices.contains(voice) {
                var place = 0
                for (index, beat) in measure.voices[voice].beats.enumerated()
                where beat.status != 0 {
                    for (slot, note) in beat.notes.enumerated()
                    where beat.status != 2 && note.value?.isTie == true {
                        let source =
                            last?.status == 2
                            ? nil : last?.notes.first { $0.string == note.string }
                        let key = Held.Key(
                            part: Part(bar: bar, voice: voice), place: place, string: note.string)
                        result.append(
                            Held(
                                key: key, fret: frets[bar][voice][index][slot],
                                problem: source == nil
                                    ? "there is no note just before it on its string in this voice"
                                    : source?.value?.isDead == true
                                        ? "a dead note can't be held" : nil))
                    }
                    last = beat
                    place += BarCheck.units(beat)
                }
            }
        }
        return result
    }

    /// Every held note has its note, and those in bars that weren't rewritten still hold the same.
    private func checkHeldNotes(frets: [[[[Int]]]]) throws(AssistantRefusal) {
        let old = Dictionary(
            heldNotes(in: before, frets: oldFrets).map { ($0.key, $0) },
            uniquingKeysWith: { first, _ in first })
        for held in heldNotes(in: song, frets: frets) {
            let was = old[held.key]
            let place = name(held.key.part, at: held.key.place)
            let note = WrittenBeat.Note(string: held.key.string, fret: held.fret, marks: [.tie])
            guard let beats = asked[held.key.part] else {
                if held.fret != was?.fret || held.problem != was?.problem {
                    let same = WrittenBeat.Note(string: held.key.string, fret: was?.fret)
                    throw AssistantRefusal(
                        "\(place) holds on the \(same.name) before it: keep that note at the end "
                            + "of the bar before, or rewrite bar \(held.key.part.bar + 1) as well")
                }
                continue
            }
            // One the file had without its note may stay.
            if let problem = held.problem, was?.problem == nil {
                throw AssistantRefusal("\(place): \(note.written) can't be held: \(problem)")
            }
            let written = beats.first { $0.place == held.key.place }?.beat.notes
                .first { $0.string == held.key.string }
            if let written, written.fret != held.fret {
                throw AssistantRefusal(
                    "\(place): \(written.written) holds the note before it, which is at "
                        + "fret \(held.fret)")
            }
        }
    }

    /// A string both voices play at one moment, and what they play on it.
    private struct Shared: Hashable {
        var place: Int
        var string: Int
        var frets: [Int8]
    }

    private func sharedStrings(_ song: Song, bar: Int) -> Set<Shared> {
        var played: [[Int]: [Int8]] = [:]
        for voice in song.tracks[track].measures[bar].voices {
            var place = 0
            for beat in voice.beats {
                for note in beat.struckNotes {
                    played[[place, note.string], default: []].append(note.value?.fret ?? 0)
                }
                place += BarCheck.units(beat)
            }
        }
        return Set(
            played.filter { $0.value.count > 1 }.map {
                Shared(place: $0.key[0], string: $0.key[1], frets: $0.value)
            })
    }

    private func checkSharedStrings() throws(AssistantRefusal) {
        for bar in Set(asked.keys.map(\.bar)).sorted() {
            let new = sharedStrings(song, bar: bar).subtracting(sharedStrings(before, bar: bar))
            guard let first = new.min(by: { ($0.place, $0.string) < ($1.place, $1.string) })
            else { continue }
            let place = WrittenBeat.place(first.place, in: song.timeSignature(ofBar: bar))
            throw AssistantRefusal(
                "bar \(bar + 1) beat \(place): both voices play the "
                    + "\(WrittenBeat.strings[first.string - 1]) string")
        }
    }

    // MARK: Marks

    private static let bends: Set<Technique> = [.bend, .bendRelease]
    /// They need a size or a fret, which the text doesn't have.
    private static let sized: Set<Technique> = bends.union([
        .grace, .artificialHarmonic, .tappedHarmonic,
    ])

    /// Puts the marks on that aren't there yet, by the editor's own rules.
    private func addMarks(
        _ wanted: Asked, in part: Part, frets: [Int], on editor: inout NoteEditor
    ) throws(AssistantRefusal) {
        let beats = editor.song.tracks[track].measures[part.bar].voices[part.voice].beats
        let stored = beats[wanted.index]
        let shown = WrittenBeat(stored, frets: frets, in: before.tracks[track])
        func add(_ mark: Technique, string: Int, to name: String) throws(AssistantRefusal) {
            let cursor = TabCursor(
                bar: part.bar, tick: beats[..<wanted.index].reduce(0) { $0 + $1.ticks },
                string: string, voice: part.voice, beat: wanted.index)
            // An earlier one can have brought it.
            guard editor.techniques(at: cursor)?.on.contains(mark) != true else { return }
            let outcome = editor.toggle(mark, at: cursor)
            if !outcome.changed {
                throw AssistantRefusal(
                    "\(mark) can't be on \(name): \(outcome.message ?? "it changes nothing")")
            }
        }
        for (note, now) in zip(wanted.beat.notes, shown.notes) {
            for mark in Technique.allCases
            where note.marks.contains(mark) && !now.marks.contains(mark) {
                let isOtherBend =
                    Self.bends.contains(mark) && !now.marks.isDisjoint(with: Self.bends)
                guard !Self.sized.contains(mark) || isOtherBend else {
                    throw AssistantRefusal(
                        "a new \(mark) can't be written here, because the text doesn't give its "
                            + "size or fret")
                }
                try add(mark, string: note.string, to: note.name)
            }
        }
        let missing = wanted.beat.marks.subtracting(shown.marks)
        guard !missing.isEmpty else { return }
        // On a played note if there is one: held notes take none.
        guard
            let note = stored.notes.first(where: { $0.value?.kind == 1 })
                ?? stored.notes.first(where: \.isStruck) ?? stored.notes.first, stored.status != 2
        else {
            throw AssistantRefusal(
                "a rest can't have \(Technique.allCases.first(where: missing.contains) ?? .letRing)"
            )
        }
        for mark in Technique.allCases where missing.contains(mark) {
            try add(mark, string: note.string, to: "this beat")
        }
    }

    // MARK: The end

    func finish() throws(AssistantRefusal) -> BarText.Rewritten {
        let frets = song.tracks[track].resolvedFrets()
        try checkHeldNotes(frets: frets)
        try checkSharedStrings()
        var changed = song
        changed.keepWordsWithNotes(from: before, editing: track)
        var editor = NoteEditor(song: changed, track: track)
        for part in parts {
            for wanted in asked[part] ?? [] {
                try within(name(part, at: wanted.place)) { () throws(AssistantRefusal) in
                    try addMarks(
                        wanted, in: part, frets: frets[part.bar][part.voice][wanted.index],
                        on: &editor)
                }
            }
        }
        // Whatever the rules above missed: the bars must now say what was asked.
        for part in parts {
            let beats = editor.song.tracks[track].measures[part.bar].voices[part.voice].beats
            for wanted in asked[part] ?? [] {
                let result = WrittenBeat(
                    beats[wanted.index], frets: frets[part.bar][part.voice][wanted.index],
                    in: editor.song.tracks[track])
                guard result == wanted.beat else {
                    throw AssistantRefusal(
                        "\(name(part, at: wanted.place)): \(wanted.beat.written()) would come out "
                            + "as \(result.written()), because not all of it can go together")
                }
            }
        }
        return BarText.Rewritten(song: editor.song, lost: lost())
    }
}
