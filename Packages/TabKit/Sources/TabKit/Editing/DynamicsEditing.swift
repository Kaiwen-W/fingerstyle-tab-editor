/// Changing how loud notes are (S8.1, choices 1a 2a). Without a selection it is for every note the
/// cursor's voice plays on the beat; with one, for every selected note. Each call is one undo step.
extension NoteEditor {
    /// The loudness of the note at the cursor; on a string with none, of the beat's loudest note.
    public func dynamic(at cursor: TabCursor) -> Dynamic? {
        let struck = places(at: cursor, in: nil).map(note)
        return
            (struck.first { $0.string == cursor.string }
            ?? struck.max { $0.level.rawValue < $1.level.rawValue })?
            .level
    }

    /// Louder (1) or softer (-1).
    public mutating func changeLoudness(
        by steps: Int, at cursor: TabCursor, in selection: TabSelection? = nil
    ) -> EditOutcome {
        stopTyping()
        let places = places(at: cursor, in: selection)
        guard !places.isEmpty else { return refuseNothing(at: cursor, in: selection) }
        return move(
            places, by: steps, named: steps > 0 ? "Louder" : "Softer", at: cursor,
            isSelection: selection != nil)
    }

    /// One beat: every note gets exactly this level. A selection: the passage moves to it, every
    /// note by the same number of steps, so accents and the softer thumb stay.
    public mutating func setDynamic(
        _ level: Dynamic, at cursor: TabCursor, in selection: TabSelection? = nil
    ) -> EditOutcome {
        stopTyping()
        let places = places(at: cursor, in: selection)
        guard !places.isEmpty else { return refuseNothing(at: cursor, in: selection) }
        guard selection != nil else {
            return change(places, named: "Dynamics", at: cursor) { _ in level.rawValue }
        }
        // The passage's level is the melody's, as in its letter.
        let melody = places.filter { $0.voice == 0 }
        let now = DynamicMarks.usual((melody.isEmpty ? places : melody).map { note($0).level })
        let steps = Int(level.rawValue) - Int((now ?? level).rawValue)
        guard steps != 0 else { return EditOutcome(song: song, cursor: cursor, changed: false) }
        return move(places, by: steps, named: "Dynamics", at: cursor, isSelection: true)
    }

    // MARK: Helpers

    /// A plucked note: where it is stored.
    private struct NotePlace {
        var bar: Int
        var voice: Int
        var beat: Int
        var position: Int
    }

    private func note(_ place: NotePlace) -> Note {
        song.tracks[track].measures[place.bar].voices[place.voice].beats[place.beat]
            .notes[place.position]
    }

    private func places(at cursor: TabCursor, in selection: TabSelection?) -> [NotePlace] {
        guard song.tracks.indices.contains(track) else { return [] }
        var beats: [SelectedBeat] = []
        var strings: ClosedRange<Int>?
        if let selection {
            beats = CursorMap(song: song, track: track).beats(in: selection)
            strings = selection.strings(of: Int(song.tracks[track].stringCount))
        } else if case .beat(let index) = Self.locate(cursor, in: song, track: track) {
            beats = [
                SelectedBeat(bar: cursor.bar, voice: cursor.voice, beat: index, tick: cursor.tick)
            ]
        }
        return beats.flatMap { place in
            let beat = beat(at: place)
            guard !beat.struckNotes.isEmpty else { return [NotePlace]() }
            return beat.notes.indices.filter {
                beat.notes[$0].isStruck && strings?.contains(beat.notes[$0].string) != false
            }.map {
                NotePlace(bar: place.bar, voice: place.voice, beat: place.beat, position: $0)
            }
        }
    }

    private func refuseNothing(at cursor: TabCursor, in selection: TabSelection?) -> EditOutcome {
        refuse(
            selection == nil ? "There is no note here." : "There are no notes selected.",
            at: cursor)
    }

    /// Notes at an end of the scale stay there.
    private mutating func move(
        _ places: [NotePlace], by steps: Int, named name: String, at cursor: TabCursor,
        isSelection: Bool
    ) -> EditOutcome {
        let end: Dynamic = steps > 0 ? .fff : .ppp
        let goal = places.map { Int(note($0).level.rawValue) + steps }
        let isCut = goal.contains { !(1...8).contains($0) }
        if places.allSatisfy({ note($0).level == end }) {
            return refuse(
                "\(isSelection ? "These notes are" : "This is") already as "
                    + "\(steps > 0 ? "loud" : "soft") as "
                    + "\(isSelection ? "they go" : "it goes") (\(end.label)).", at: cursor)
        }
        var outcome = change(places, named: name, at: cursor) { level in
            Int8(min(8, max(1, Int(level.rawValue) + steps)))
        }
        if isCut {
            outcome.message =
                "Some notes went only as far as \(end.label), the "
                + "\(steps > 0 ? "loudest" : "softest") there is."
        }
        return outcome
    }

    /// Gives each note its new level, with its grace note and the held notes that continue it.
    private mutating func change(
        _ places: [NotePlace], named name: String, at cursor: TabCursor,
        _ newLevel: (Dynamic) -> Int8
    ) -> EditOutcome {
        var changed = song
        for place in places {
            let old = note(place)
            let new = newLevel(old.level)
            guard new != old.dynamic else { continue }
            let moved = Int(new) - Int(old.level.rawValue)
            var note = old
            note.dynamic = new
            if let grace = note.effects?.grace {
                note.effects?.grace?.dynamic = UInt8(min(8, max(1, Int(grace.dynamic) + moved)))
            }
            changed.tracks[track].measures[place.bar].voices[place.voice].beats[place.beat]
                .notes[place.position] = note
            Self.forEachHeldNote(
                after: (place.bar, place.beat), voice: place.voice, string: note.string,
                in: &changed.tracks[track]
            ) { beat in
                for position in beat.notes.indices
                where beat.notes[position].string == note.string {
                    beat.notes[position].dynamic = new
                }
            }
        }
        guard changed != song else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        record(name, after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }
}
