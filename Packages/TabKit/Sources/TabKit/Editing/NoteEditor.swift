/// What an edit did: the song and cursor afterwards, and a message for the status bar when
/// nothing could be done.
public struct EditOutcome: Equatable, Sendable {
    public var song: Song
    public var cursor: TabCursor
    public var changed: Bool
    public var message: String?
}

/// Typing frets, deleting notes, undo and redo for one track (S3.2). These change notes only:
/// no beat is added, removed or made longer, so nothing after them moves in time. (The one
/// exception: typing where the voice has no beat yet adds one, see VoiceEditing.swift.)
/// Lengths and beats are in DurationEditing.swift.
public struct NoteEditor: Sendable {
    /// How long a 1 or a 2 waits for a second digit, in seconds (1 then 2 = 12).
    public static let joinWindow = 0.8

    private struct Entry: Sendable {
        var name: String
        var before: Song
        var after: Song
        var cursorBefore: TabCursor
        var cursorAfter: TabCursor
    }

    /// A first digit that a second one may still join.
    private struct Waiting: Sendable {
        var digit: Int
        var time: Double
        /// Where the cursor was when the digit was typed, and where it is now.
        var start: TabCursor
        var cursor: TabCursor
        /// Whether typing the digit changed the song (and so is the last undo entry).
        var recorded: Bool
    }

    public private(set) var song: Song
    public let track: Int
    private var done: [Entry] = []
    private var undone: [Entry] = []
    private var waiting: Waiting?

    public init(song: Song, track: Int) {
        self.song = song
        self.song.attachWords()
        self.track = track
    }

    /// "Typing" or "Delete Note": what ⌘Z would take back, nil when there's nothing.
    public var undoName: String? { done.last?.name }
    public var redoName: String? { undone.last?.name }

    /// The highest fret the guitar has (20 in Soft Spot, 24 in No Punctuation).
    public var highestFret: Int {
        guard song.tracks.indices.contains(track) else { return 24 }
        return min(max(Int(song.tracks[track].fretCount), 1), 99)
    }

    // MARK: Typing

    /// Types a digit at the cursor. A 1 or a 2 can grow: a second digit within `joinWindow`
    /// seconds at the same place joins it, as one edit, if the guitar has that fret.
    public mutating func type(digit: Int, at cursor: TabCursor, time: Double) -> EditOutcome {
        if let first = waiting, first.cursor == cursor, time >= first.time,
            time - first.time <= Self.joinWindow, first.digit * 10 + digit <= highestFret
        {
            waiting = nil
            var start = first.start
            if first.recorded, let entry = done.popLast() {
                song = entry.before
                start = entry.cursorBefore
            }
            return apply(fret: first.digit * 10 + digit, at: start)
        }
        waiting = nil
        let outcome = apply(fret: digit, at: cursor)
        let refused = !outcome.changed && outcome.message != nil
        if !refused, digit >= 1, digit * 10 <= highestFret {
            waiting = Waiting(
                digit: digit, time: time, start: cursor, cursor: outcome.cursor,
                recorded: outcome.changed)
        }
        return outcome
    }

    /// Esc just after a 1 or a 2: puts back what was there. Nil when no digit is waiting.
    public mutating func cancelTyping(time: Double) -> EditOutcome? {
        guard let first = waiting else { return nil }
        waiting = nil
        guard time >= first.time, time - first.time <= Self.joinWindow else { return nil }
        guard first.recorded, let entry = done.popLast() else {
            return EditOutcome(song: song, cursor: first.start, changed: false)
        }
        song = entry.before
        return EditOutcome(song: song, cursor: entry.cursorBefore, changed: true)
    }

    /// The cursor moved: a waiting digit is final.
    public mutating func stopTyping() {
        waiting = nil
    }

    /// While a 1 or a 2 is waiting at `cursor`: the frets a second digit can make, "10–19".
    public func waitingHint(at cursor: TabCursor, time: Double) -> String? {
        guard let first = waiting, first.cursor == cursor, time >= first.time,
            time - first.time <= Self.joinWindow
        else { return nil }
        let low = first.digit * 10
        let high = min(low + 9, highestFret)
        return low == high ? "\(low)" : "\(low)–\(high)"
    }

    // MARK: Deleting

    /// Removes the note on the cursor's string, and the held notes that continue it. A beat left
    /// with no notes becomes a rest of the same length.
    public mutating func deleteNote(at cursor: TabCursor) -> EditOutcome {
        waiting = nil
        var changed = song
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message):
            return refuse(message, at: cursor)
        case .emptyVoice, .free:
            return refuse("There is nothing to delete here.", at: cursor)
        case .holding:
            return refuse(Self.noBeatStarts(cursor), at: cursor)
        case .beat(let index):
            let beat = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
            if beat.status == 2 {
                return refuse("This beat is a rest. There is no note to delete.", at: cursor)
            }
            guard beat.notes.contains(where: { $0.string == cursor.string }) else {
                return refuse("There is no note on this string here.", at: cursor)
            }
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index] =
                Self.removing(cursor.string, from: beat)
            Self.forEachHeldNote(
                after: (cursor.bar, index), voice: cursor.voice, string: cursor.string,
                in: &changed.tracks[track]
            ) { beat in beat = Self.removing(cursor.string, from: beat) }
        }
        record("Delete Note", after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }

    // MARK: A whole edit at once (S9.7)

    /// Puts in another version of the song, as one step for ⌘Z.
    public mutating func replaceSong(
        with new: Song, named name: String, at cursor: TabCursor
    ) -> EditOutcome {
        waiting = nil
        let place = CursorMap(song: new, track: track).nearest(to: cursor)
        guard new != song else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        // Not `record`, which would put words under other notes than those shown.
        store(name, after: new, cursorBefore: cursor, cursorAfter: place)
        return EditOutcome(song: song, cursor: place, changed: true)
    }

    // MARK: Undo and redo

    /// Takes back the last edit; returns where the cursor was for it.
    public mutating func undo() -> TabCursor? {
        waiting = nil
        guard let entry = done.popLast() else { return nil }
        song = entry.before
        undone.append(entry)
        return entry.cursorBefore
    }

    /// Does the last undone edit again; returns where the cursor was after it.
    public mutating func redo() -> TabCursor? {
        waiting = nil
        guard let entry = undone.popLast() else { return nil }
        song = entry.after
        done.append(entry)
        return entry.cursorAfter
    }

    // MARK: Helpers

    /// Remembers an edit for ⌘Z. Words stay under their notes (S4.4).
    mutating func record(
        _ name: String, after: Song, cursorBefore: TabCursor, cursorAfter: TabCursor
    ) {
        var after = after
        after.keepWordsWithNotes(from: song, editing: track)
        store(name, after: after, cursorBefore: cursorBefore, cursorAfter: cursorAfter)
    }

    /// `record` for an edit of the words themselves.
    mutating func store(
        _ name: String, after: Song, cursorBefore: TabCursor, cursorAfter: TabCursor
    ) {
        done.append(
            Entry(
                name: name, before: song, after: after, cursorBefore: cursorBefore,
                cursorAfter: cursorAfter))
        undone.removeAll()
        song = after
    }

    func refuse(_ message: String, at cursor: TabCursor) -> EditOutcome {
        EditOutcome(song: song, cursor: cursor, changed: false, message: message)
    }

    /// Puts `fret` on the cursor's string, as the rules say.
    mutating func apply(fret: Int, at cursor: TabCursor) -> EditOutcome {
        guard fret <= highestFret else {
            return refuse(
                "Fret \(fret) is above this guitar's highest fret (\(highestFret)).", at: cursor)
        }
        let value = NoteValue(kind: 1, fret: Int8(fret))
        var changed = song
        var after = cursor
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message):
            return refuse(message, at: cursor)
        case .emptyVoice, .free, .holding:
            if let message = otherVoiceMessage(at: cursor) { return refuse(message, at: cursor) }
            let beats = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
            var tick = 0
            let index = beats.firstIndex { beat in
                tick += beat.ticks
                return tick > cursor.tick
            }
            let note = Note(
                string: cursor.string, value: value,
                dynamic: Self.neighbourDynamic(
                    bar: cursor.bar, index: index ?? beats.count, voice: cursor.voice,
                    in: song.tracks[track]))
            switch placing(note, at: cursor) {
            case .refused(let message): return refuse(message, at: cursor)
            case .placed(let song, let beat):
                changed = song
                after.beat = beat
            }
        case .beat(let index):
            if let message = otherVoiceMessage(at: cursor) { return refuse(message, at: cursor) }
            var beat = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
            if beat.status == 2 {
                beat.status = nil
                beat.notes = []
            }
            if let existing = beat.notes.firstIndex(where: { $0.string == cursor.string }) {
                guard beat.notes[existing].value != value else {
                    return EditOutcome(song: song, cursor: cursor, changed: false)
                }
                let old = beat.notes[existing].value.map { Int($0.fret) } ?? 0
                beat.notes[existing].value = value
                beat.notes[existing].moveHarmonic(
                    from: old, to: fret,
                    openPitch: Self.openPitch(of: cursor.string, in: song.tracks[track]))
            } else {
                let note = Note(
                    string: cursor.string, value: value,
                    dynamic: beat.notes.first.map(\.dynamic)
                        ?? Self.neighbourDynamic(
                            bar: cursor.bar, index: index, voice: cursor.voice,
                            in: song.tracks[track]))
                beat.notes.append(note)
                beat.notes.sort { $0.string < $1.string }
                beat.matchWholeBeat(onString: cursor.string)
            }
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index] = beat
            // The held notes after it are the same note ringing on: they take the new fret.
            Self.forEachHeldNote(
                after: (cursor.bar, index), voice: cursor.voice, string: cursor.string,
                in: &changed.tracks[track]
            ) { beat in
                for held in beat.notes.indices where beat.notes[held].string == cursor.string {
                    beat.notes[held].value?.fret = Int8(fret)
                }
            }
        }
        record("Typing", after: changed, cursorBefore: cursor, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true)
    }

    enum Location {
        case beat(Int)
        /// The voice has nothing in the bar.
        case emptyVoice
        /// After the voice's last beat.
        case free
        /// While this beat, which started earlier, still lasts.
        case holding(Int)
        case failure(String)
    }

    /// The stored beat the cursor is on, checking that it starts at the cursor's moment.
    static func locate(_ cursor: TabCursor, in song: Song, track: Int) -> Location {
        guard song.tracks.indices.contains(track),
            song.tracks[track].measures.indices.contains(cursor.bar),
            song.tracks[track].measures[cursor.bar].voices.indices.contains(cursor.voice),
            (1...max(1, song.tracks[track].openStrings.count)).contains(cursor.string)
        else { return .failure("There is nothing to edit here.") }
        let beats = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
        if beats.allSatisfy({ $0.status == 0 }) { return .emptyVoice }
        guard let index = cursor.beat else {
            var tick = 0
            for (index, beat) in beats.enumerated() where beat.status != 0 {
                if tick == cursor.tick { return .beat(index) }
                tick += beat.ticks
                if tick > cursor.tick { return .holding(index) }
            }
            return .free
        }
        guard beats.indices.contains(index), beats[index].status != 0,
            beats[..<index].reduce(0, { $0 + $1.ticks }) == cursor.tick
        else { return .failure(noBeatStarts(cursor)) }
        return .beat(index)
    }

    static func noBeatStarts(_ cursor: TabCursor) -> String {
        "Voice \(cursor.voice + 1) has no beat starting here."
    }

    /// A message when the other voice already has a number (not a held note) on the cursor's
    /// string at its moment.
    func otherVoiceMessage(at cursor: TabCursor) -> String? {
        let other = 1 - cursor.voice
        let voices = song.tracks[track].measures[cursor.bar].voices
        guard voices.indices.contains(other) else { return nil }
        var tick = 0
        for beat in voices[other].beats {
            defer { tick += beat.ticks }
            guard tick == cursor.tick, beat.status != 0 else { continue }
            guard let note = beat.notes.first(where: { $0.string == cursor.string }),
                let value = note.value, !value.isTie
            else { return nil }
            let what = value.isDead ? "a dead note" : "fret \(value.fret)"
            return "Voice \(other + 1) already has \(what) on this string here. "
                + "Press Tab to type in that voice."
        }
        return nil
    }

    static func removing(_ string: Int, from beat: Beat) -> Beat {
        var beat = beat
        beat.notes.removeAll { $0.string == string }
        if beat.notes.isEmpty { beat.status = 2 }
        return beat
    }

    /// Calls `change` on each beat after `start` (in this voice, across bar lines) that holds a
    /// note on `string` from before, stopping at the first that doesn't. Empty beats are skipped.
    static func forEachHeldNote(
        after start: (bar: Int, index: Int), voice: Int, string: Int, in track: inout Track,
        _ change: (inout Beat) -> Void
    ) {
        var bar = start.bar
        var index = start.index + 1
        while track.measures.indices.contains(bar) {
            let beats =
                track.measures[bar].voices.indices.contains(voice)
                ? track.measures[bar].voices[voice].beats : []
            while index < beats.count {
                defer { index += 1 }
                guard beats[index].status != 0 else { continue }
                guard beats[index].status != 2,
                    beats[index].notes.contains(where: {
                        $0.string == string && $0.value?.isTie == true
                    })
                else { return }
                change(&track.measures[bar].voices[voice].beats[index])
            }
            bar += 1
            index = 0
        }
    }

    /// The loudness for a new note: the voice's previous played note, else its next one.
    static func neighbourDynamic(
        bar: Int, index: Int, voice: Int, in track: Track
    ) -> Int8? {
        var before: [Note] = []
        var after: [Note] = []
        for (barIndex, measure) in track.measures.enumerated()
        where measure.voices.indices.contains(voice) {
            for (beatIndex, beat) in measure.voices[voice].beats.enumerated()
            where beat.status != 0 && beat.status != 2 {
                guard let note = beat.notes.first else { continue }
                let place = barIndex == bar ? beatIndex - index : barIndex - bar
                if place < 0 { before.append(note) } else if place > 0 { after.append(note) }
            }
        }
        return (before.last ?? after.first)?.dynamic
    }
}
