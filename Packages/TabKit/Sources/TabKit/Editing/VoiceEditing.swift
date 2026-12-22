/// Notes and rests where a voice has no beat yet (S3.6): at the end of what it has, further on
/// in the bar, or in the middle of a rest. The other voice is never touched.
extension NoteEditor {
    /// The song with a note at the cursor, and the index of its beat; or why that can't be done.
    enum Placement {
        case placed(Song, beat: Int)
        case refused(String)
    }

    static let noRoom = "This bar has no room left here."

    /// Puts `note` (nil: a rest) exactly at the cursor. Straight after the voice's last beat it
    /// is just added. Further on, or inside a rest, rests fill the time before and after it.
    func placing(_ note: Note?, at cursor: TabCursor) -> Placement {
        let signature = song.timeSignature(ofBar: cursor.bar)
        let barTicks = Int(signature.numerator) * 3840 / max(1, Int(signature.denominator))
        let beats = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
        let location = Self.locate(cursor, in: song, track: track)
        /// The stored beats the new ones replace, and the time they have to fill.
        let replaced: Range<Int>
        let start: Int
        let limit: Int
        var tick = cursor.tick
        switch location {
        case .emptyVoice:
            (replaced, start, limit) = (beats.indices, 0, barTicks)
        case .free:
            let end = (beats.lastIndex { $0.status != 0 } ?? -1) + 1
            let sum = beats.reduce(0) { $0 + $1.ticks }
            // Seven in the time of four aren't whole ticks: count them exactly.
            let exact = beats.reduce(0) { $0 + BarCheck.units($1) }
            start = exact % BarCheck.parts == 0 ? exact / BarCheck.parts : sum
            (replaced, limit) = (end..<end, barTicks)
            if tick <= sum { tick = start }
        case .holding(let index) where beats[index].status == 2:
            start = beats[..<index].reduce(0) { $0 + $1.ticks }
            (replaced, limit) = (index..<(index + 1), start + beats[index].ticks)
        case .holding(let index):
            let name = NoteLength.phrase(for: beats[index])
            return .refused(
                "The \(cursor.voice == 0 ? "melody" : "thumb") is still holding \(name) here. "
                    + "Shorten it first.")
        case .beat, .failure:
            return .refused("There is nothing to edit here.")
        }
        guard
            var new = lengthBefore(cursor, index: replaced.lowerBound)
                .shortened(toFit: limit - tick)
        else { return .refused(Self.noRoom) }
        if let note { new.notes = [note] } else { new.status = 2 }

        var before: [Beat] = []
        var after: [Beat] = []
        if tick > start {
            let gap = Beat.rests(from: start, to: tick, in: signature)
            let rest = Beat.rests(from: tick + new.ticks, to: limit, in: signature)
            let splits = !replaced.isEmpty && location.isHolding
            guard gap.isExact, rest.isExact || !splits else {
                return .refused("No rest fits exactly before a note here.")
            }
            (before, after) = (gap.beats, rest.beats)
            if splits, let length = before.first {
                // What is stored on the rest (text, a tempo change) stays where it was.
                before[0] = beats[replaced.lowerBound]
                before[0].isDotted = length.isDotted
                before[0].duration = length.duration
                before[0].tuplet = length.tuplet
            }
        }

        var changed = song
        let hasNewRests = note == nil || !before.isEmpty || !after.isEmpty
        if hasNewRests, !location.isHolding {
            changed.tracks[track].playHeldNotes(inBar: cursor.bar + 1, voice: cursor.voice)
        }
        if let note, !after.isEmpty {
            changed.tracks[track].playNextNote(
                on: note.string, voice: cursor.voice, after: (cursor.bar, replaced.upperBound - 1))
        }
        changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats
            .replaceSubrange(replaced, with: before + [new] + after)
        let index = replaced.lowerBound + before.count
        if let note, after.isEmpty, let fret = note.value?.fret {
            // The held notes after it are the same note ringing on: they take the new fret.
            Self.forEachHeldNote(
                after: (cursor.bar, index), voice: cursor.voice, string: note.string,
                in: &changed.tracks[track]
            ) { beat in
                for held in beat.notes.indices where beat.notes[held].string == note.string {
                    beat.notes[held].value?.fret = fret
                }
            }
        }
        return .placed(changed, beat: index)
    }

    /// A beat with the length of the voice's last note before `index`, in this bar or the one
    /// before; a crotchet when there is none.
    private func lengthBefore(_ cursor: TabCursor, index: Int) -> Beat {
        let measures = song.tracks[track].measures
        var earlier = Array(measures[cursor.bar].voices[cursor.voice].beats[..<index])
        if cursor.bar > 0, measures[cursor.bar - 1].voices.indices.contains(cursor.voice) {
            earlier = measures[cursor.bar - 1].voices[cursor.voice].beats + earlier
        }
        let last = earlier.last { $0.status != 0 && $0.status != 2 && !$0.notes.isEmpty }
        return Beat(
            isDotted: last?.isDotted ?? false, duration: last?.duration ?? 0, tuplet: last?.tuplet)
    }
}

extension NoteEditor.Location {
    var isHolding: Bool {
        if case .holding = self { return true }
        return false
    }
}

extension NoteLength {
    /// "a minim", "a dotted crotchet".
    static func phrase(for beat: Beat) -> String {
        let name = (name(of: beat.duration) ?? "note").lowercased()
        return beat.isDotted ? "a dotted \(name)" : "a \(name)"
    }
}

extension Beat {
    /// This length, or the longest one that fits in `room` ticks (one that fills it, if any);
    /// nil when none does.
    fileprivate func shortened(toFit room: Int) -> Beat? {
        guard ticks > room else { return self }
        var best: Beat?
        for duration in Int8(-2)...4 {
            for (isDotted, tuplet) in [(true, nil), (false, nil), (false, 3)] as [(Bool, Int32?)] {
                let length = Beat(isDotted: isDotted, duration: duration, tuplet: tuplet)
                if length.ticks == room { return length }
                if tuplet == nil, length.ticks < room, length.ticks > best?.ticks ?? 0 {
                    best = length
                }
            }
        }
        return best
    }

    /// Rests from one moment of a bar to another, each starting where a note of its length would
    /// be expected: on beat 2 of 4/4, a crotchet rest and then a minim rest. Off the plain grid
    /// (inside a triplet) they are triplet rests up to the next crotchet.
    fileprivate static func rests(
        from start: Int, to end: Int, in signature: TimeSignature
    ) -> (beats: [Beat], isExact: Bool) {
        // 6/8, 9/8, 12/8: beats of three quavers.
        let isCompound =
            signature.denominator >= 8 && signature.numerator > 3 && signature.numerator % 3 == 0
        let compoundBeat = 3 * 3840 / max(1, Int(signature.denominator))
        var beats: [Beat] = []
        var place = start
        while place < end {
            let nextCrotchet = min(end, (place / 960 + 1) * 960)
            let isPlain = place % 60 == 0 && (nextCrotchet - place) % 60 == 0
            var choices: [Beat] = []
            for duration in Int8(-2)...4 {
                if isPlain, isCompound {
                    choices.append(Beat(isDotted: true, status: 2, duration: duration))
                }
                choices.append(Beat(status: 2, duration: duration, tuplet: isPlain ? nil : 3))
            }
            let found = choices.first { rest in
                guard rest.ticks > 0, place % rest.ticks == 0 else { return false }
                guard isPlain else { return rest.ticks <= nextCrotchet - place }
                guard isCompound else { return rest.ticks <= end - place }
                // Whole beats, or parts of one.
                return rest.ticks <= end - place
                    && (rest.isDotted
                        ? rest.ticks % compoundBeat == 0
                        : rest.ticks <= (place / compoundBeat + 1) * compoundBeat - place)
            }
            guard let found else { return (beats, false) }
            beats.append(found)
            place += found.ticks
        }
        return (beats, true)
    }
}
