/// Note lengths, rests, and adding or removing beats (S3.4). Later beats in the voice move later
/// or earlier with each change; the bar may then not add up, which `BarCheck` reports. Nothing
/// is refused for lack of room, and no other beat is shortened or removed to make room.
extension NoteEditor {
    /// The beat the cursor is on; nil where the voice has none starting there.
    public func beat(at cursor: TabCursor) -> Beat? {
        guard case .beat(let index) = Self.locate(cursor, in: song, track: track) else {
            return nil
        }
        return song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
    }

    // MARK: Lengths

    /// Gives the beat a length as stored: -2 semibreve … 4 hemidemisemiquaver.
    public mutating func setLength(_ duration: Int8, at cursor: TabCursor) -> EditOutcome {
        change("Change Length", at: cursor) { $0.duration = duration }
    }

    public mutating func makeShorter(at cursor: TabCursor) -> EditOutcome {
        guard let beat = beat(at: cursor), beat.duration >= 4 else { return step(1, at: cursor) }
        return refuse("A hemidemisemiquaver is the shortest length.", at: cursor)
    }

    public mutating func makeLonger(at cursor: TabCursor) -> EditOutcome {
        guard let beat = beat(at: cursor), beat.duration <= -2 else { return step(-1, at: cursor) }
        return refuse("A semibreve is the longest length.", at: cursor)
    }

    private mutating func step(_ amount: Int8, at cursor: TabCursor) -> EditOutcome {
        change("Change Length", at: cursor) { $0.duration += amount }
    }

    public mutating func toggleDot(at cursor: TabCursor) -> EditOutcome {
        change("Dot", at: cursor) { $0.isDotted.toggle() }
    }

    public mutating func toggleTriplet(at cursor: TabCursor) -> EditOutcome {
        setTuplet(beat(at: cursor)?.tuplet == 3 ? nil : 3, at: cursor)
    }

    /// Marks the beat as one of a group of `count` (3 = triplet); nil makes it plain.
    public mutating func setTuplet(_ count: Int32?, at cursor: TabCursor) -> EditOutcome {
        change("Tuplet", at: cursor) { $0.tuplet = count }
    }

    /// Changes only the beat at the cursor.
    private mutating func change(
        _ name: String, at cursor: TabCursor, _ edit: (inout Beat) -> Void
    ) -> EditOutcome {
        stopTyping()
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message): return refuse(message, at: cursor)
        case .emptyVoice, .free: return refuse(Self.noBeat, at: cursor)
        case .holding: return refuse(Self.noBeatStarts(cursor), at: cursor)
        case .beat(let index):
            var changed = song
            edit(&changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index])
            guard changed != song else {
                return EditOutcome(song: song, cursor: cursor, changed: false)
            }
            return finish(name, changed, from: cursor, to: cursor)
        }
    }

    // MARK: Rests and beats

    /// Turns the beat into a rest of the same length, removing its notes in this voice and the
    /// held notes that continue them.
    public mutating func makeRest(at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message): return refuse(message, at: cursor)
        case .emptyVoice, .free: return refuse(Self.noBeat, at: cursor)
        case .holding: return refuse(Self.noBeatStarts(cursor), at: cursor)
        case .beat(let index):
            var changed = song
            let beats = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
            guard beats[index].status != 2 else {
                return refuse("This beat is already a rest.", at: cursor)
            }
            removeHeldNotes(
                continuing: beats[index].notes, after: index, at: cursor, in: &changed)
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index].notes = []
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index].status = 2
            return finish("Make Rest", changed, from: cursor, to: cursor)
        }
    }

    /// Puts a rest as long as the beat at the cursor before it (a crotchet rest in an empty
    /// voice). The cursor stays at the same moment, now on the new rest. In a free place the rest goes
    /// after the voice's last beat.
    public mutating func insertBeat(at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        var changed = song
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message): return refuse(message, at: cursor)
        case .emptyVoice:
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats = [
                Beat(status: 2, duration: 0)
            ]
            return finish(
                "Insert Beat", changed, from: cursor, to: place(cursor, beat: 0, in: changed))
        case .holding: return refuse(Self.noBeatStarts(cursor), at: cursor)
        case .free:
            // After the voice's last beat, as long as its last note.
            var end = cursor
            end.tick = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
                .reduce(0) { $0 + $1.ticks }
            switch placing(nil, at: end) {
            case .refused(let message): return refuse(message, at: cursor)
            case .placed(let changed, let beat):
                return finish(
                    "Insert Beat", changed, from: cursor, to: place(cursor, beat: beat, in: changed)
                )
            }
        case .beat(let index):
            var beat = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
            let rest = Beat(
                isDotted: beat.isDotted, status: 2, duration: beat.duration, tuplet: beat.tuplet)
            // The rest cuts a held note off from the note it continues: it is played again.
            if beat.notes.contains(where: { $0.value?.isTie == true }) {
                let frets = song.tracks[track].resolvedFrets()[cursor.bar][cursor.voice][index]
                for (position, fret) in zip(beat.notes.indices, frets)
                where beat.notes[position].value?.isTie == true {
                    beat.notes[position].value = NoteValue(kind: 1, fret: Int8(fret))
                }
            }
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
                .replaceSubrange(index...index, with: [rest, beat])
            return finish("Insert Beat", changed, from: cursor, to: cursor)
        }
    }

    /// Takes the beat out of this voice; later beats move earlier. The held notes that continue
    /// its notes go too. The cursor lands on the beat that takes its place, or the one before.
    public mutating func deleteBeat(at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message): return refuse(message, at: cursor)
        case .emptyVoice, .free: return refuse(Self.noBeat, at: cursor)
        case .holding: return refuse(Self.noBeatStarts(cursor), at: cursor)
        case .beat(let index):
            var changed = song
            let beat = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
            // A beat that only holds a note leaves the rest of that note where it is.
            removeHeldNotes(
                continuing: beat.notes.filter { $0.value?.isTie != true }, after: index,
                at: cursor, in: &changed)
            var left = changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
            left.remove(at: index)
            if left.allSatisfy({ $0.status == 0 }) { left = [] }
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats = left
            let next =
                left.indices.first { $0 >= index && left[$0].status != 0 }
                ?? left.indices.last { left[$0].status != 0 }
            var outcome = finish(
                "Delete Beat", changed, from: cursor, to: place(cursor, beat: next, in: changed))
            outcome.message = Self.alsoDeleted(with: beat)
            return outcome
        }
    }

    // MARK: Helpers

    private static let noBeat = "This voice has no beat here. Press I to add one."

    /// Says which other things were stored on a deleted beat, so nothing goes unnoticed.
    private static func alsoDeleted(with beat: Beat) -> String? {
        var things: [String] = []
        if let name = beat.chord?.name, !name.isEmpty { things.append("the chord name \(name)") }
        if let word = beat.word.syllable?.text, !word.isEmpty {
            things.append("the word “\(word)”")
        }
        things += beat.hits.map { "the \($0.title.lowercased())" }
        if let text = beat.textBesideHits, !text.isEmpty { things.append("the text “\(text)”") }
        if beat.mixTableChange != nil { things.append("a tempo or sound change") }
        guard !things.isEmpty else { return nil }
        return "Deleted with this beat: \(things.joined(separator: ", ")). ⌘Z brings it back."
    }

    private func removeHeldNotes(
        continuing notes: [Note], after index: Int, at cursor: TabCursor, in song: inout Song
    ) {
        for string in notes.map(\.string) {
            Self.forEachHeldNote(
                after: (cursor.bar, index), voice: cursor.voice, string: string,
                in: &song.tracks[track]
            ) { $0 = Self.removing(string, from: $0) }
        }
    }

    /// `cursor` moved to where `beat` starts in its voice (nil: the empty voice, at the start).
    private func place(_ cursor: TabCursor, beat: Int?, in song: Song) -> TabCursor {
        var moved = cursor
        moved.beat = beat
        let beats = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
        moved.tick = beats.prefix(beat ?? 0).reduce(0) { $0 + $1.ticks }
        return moved
    }

    private mutating func finish(
        _ name: String, _ changed: Song, from before: TabCursor, to after: TabCursor
    ) -> EditOutcome {
        record(name, after: changed, cursorBefore: before, cursorAfter: after)
        return EditOutcome(song: song, cursor: after, changed: true)
    }
}
