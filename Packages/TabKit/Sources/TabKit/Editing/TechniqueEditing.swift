/// Putting techniques on the note at the cursor and taking them off (S3.7). Each call is one undo
/// step. Hammer-ons and slides are stored on the first of the two notes they join.
extension NoteEditor {
    /// The bend sizes offered, in quarter tones.
    public static let bendSizes = [1, 2, 4, 6, 8, 10, 12]
    /// What B steps through before the bend goes: ½, full, 1½.
    private static let bendSteps = [2, 4, 6]
    /// How far above the note a harmonic can be touched.
    public static let harmonicPlaces = [12, 7, 5]

    private static let noNote = "There is no note here."
    private static let held = "This note is held. Use the note it starts from."

    /// What the note at the cursor has; nil where there is none.
    public func techniques(at cursor: TabCursor) -> NoteTechniques? {
        guard let place = place(at: cursor) else { return nil }
        return NoteTechniques(
            place.note, in: place.beat, fret: place.fret, openPitch: openPitch(of: cursor.string))
    }

    /// Why `technique` can't be put on the note at the cursor; nil when it can, or when the note
    /// has it already (taking it off is always possible).
    public func refusal(of technique: Technique, at cursor: TabCursor) -> String? {
        if technique == .tie {
            if techniques(at: cursor)?.on.contains(.tie) == true { return nil }
            return tieRefusal(at: cursor)
        }
        guard let place = place(at: cursor), let has = techniques(at: cursor) else {
            return Self.noNote
        }
        if has.on.contains(technique) { return nil }
        // One for the whole beat goes on its played notes, if it has any.
        let isHeld =
            technique.isForWholeBeat
            ? place.beat.notes.allSatisfy { $0.value?.isTie == true }
            : place.note.value?.isTie == true
        if isHeld { return Self.held }
        switch technique {
        case .hammer, .legatoSlide, .shiftSlide:
            switch noteAfter(place, at: cursor) {
            case nil: return "There is no note after this one on this string to join to."
            case .some(let next) where next.value?.isTie == true:
                return "This note is held into the next beat, so it can’t join to another note."
            default: return nil
            }
        case .dead:
            let next = noteAfter(place, at: cursor)
            return next?.value?.isTie == true ? "This note is held. A dead note can’t be." : nil
        default: return nil
        }
    }

    /// Puts `technique` on the note, or takes it off. B goes through the bend sizes first. A
    /// grace note is only taken off here: `setGrace` adds one.
    public mutating func toggle(_ technique: Technique, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        if let message = refusal(of: technique, at: cursor) { return refuse(message, at: cursor) }
        if technique == .tie { return toggleTie(at: cursor) }
        let has = techniques(at: cursor) ?? NoteTechniques()
        let isOn = has.on.contains(technique)
        switch technique {
        case .bend:
            // On a bend and release: the same size without the release.
            let size =
                isOn
                ? Self.bendSteps.first { $0 > has.bendQuarterTones ?? 0 }
                : has.bendQuarterTones ?? Self.bendSteps[0]
            return change(technique, at: cursor) { note, beat in
                note.changeEffects { $0.bend = size.map { Bend(quarterTones: $0) } }
                if size != nil { note.givePitch() }
            }
        case .bendRelease:
            let size = isOn ? nil : has.bendQuarterTones ?? 4
            return change(technique, at: cursor) { note, beat in
                note.changeEffects {
                    $0.bend = size.map { Bend(quarterTones: $0, isReleased: true) }
                }
                if size != nil { note.givePitch() }
            }
        case .artificialHarmonic, .tappedHarmonic:
            if !isOn {
                return setHarmonic(technique, fretsAbove: Self.harmonicPlaces[0], at: cursor)
            }
            return change(technique, at: cursor) { note, _ in
                note.changeEffects { $0.harmonic = nil }
            }
        case .grace:
            guard isOn else { return EditOutcome(song: song, cursor: cursor, changed: false) }
            return change(technique, at: cursor) { note, _ in
                note.changeEffects { $0.grace = nil }
            }
        default:
            return change(technique, at: cursor) { note, beat in
                Self.set(technique, !isOn, on: &note, in: &beat)
            }
        }
    }

    /// Gives the note a bend of this size, or its bend (and release) another size.
    public mutating func setBend(quarterTones: Int, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        let isReleased = techniques(at: cursor)?.on.contains(.bendRelease) == true
        let technique = isReleased ? Technique.bendRelease : .bend
        if let message = refusal(of: technique, at: cursor) { return refuse(message, at: cursor) }
        return change(technique, at: cursor) { note, _ in
            note.changeEffects {
                $0.bend = Bend(quarterTones: quarterTones, isReleased: isReleased)
            }
            note.givePitch()
        }
    }

    /// Gives the note an artificial or tapped harmonic, touched `fretsAbove` it (12, 7 or 5).
    public mutating func setHarmonic(
        _ technique: Technique, fretsAbove: Int, at cursor: TabCursor
    ) -> EditOutcome {
        stopTyping()
        if let message = refusal(of: technique, at: cursor) { return refuse(message, at: cursor) }
        guard let fret = place(at: cursor)?.fret else { return refuse(Self.noNote, at: cursor) }
        let pitch = openPitch(of: cursor.string) + fret
        let harmonic =
            technique == .tappedHarmonic
            ? Harmonic.tapped(fret: UInt8(clamping: fret + fretsAbove))
            : .artificial(fretsAbove: fretsAbove, playedPitch: pitch)
        return change(technique, at: cursor) { note, _ in
            note.changeEffects { $0.harmonic = harmonic }
            note.givePitch()
        }
    }

    /// Puts a grace note before the note (or replaces the one it has).
    public mutating func setGrace(
        fret: Int, join: GraceJoin, at cursor: TabCursor
    ) -> EditOutcome {
        stopTyping()
        if let message = refusal(of: .grace, at: cursor) { return refuse(message, at: cursor) }
        guard fret >= 0 else { return refuse("Type the grace note’s fret.", at: cursor) }
        guard fret <= highestFret else {
            return refuse(
                "Fret \(fret) is above this guitar's highest fret (\(highestFret)).", at: cursor)
        }
        return change(.grace, at: cursor) { note, _ in
            // As loud as its note (forte when none is stored), before the beat, very short.
            let grace = Grace(
                fret: UInt8(fret), dynamic: UInt8(clamping: note.dynamic ?? 6),
                transition: join.rawValue, duration: 2, flags: 0)
            note.changeEffects { $0.grace = grace }
        }
    }

    /// Why no finger can be marked here; nil when one can.
    public func fingerRefusal(at cursor: TabCursor) -> String? {
        guard let place = place(at: cursor) else { return Self.noNote }
        return place.note.value?.isTie == true ? Self.held : nil
    }

    /// Marks the note with a finger, or takes that finger off.
    public mutating func toggleFinger(_ finger: Finger, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        guard let place = place(at: cursor) else { return refuse(Self.noNote, at: cursor) }
        var fingering = place.note.fingering ?? Fingering(left: -1, right: -1)
        let hand: WritableKeyPath<Fingering, Int8> = finger.hand == .left ? \.left : \.right
        let isOn = fingering[keyPath: hand] == finger.value
        if !isOn, place.note.value?.isTie == true { return refuse(Self.held, at: cursor) }
        fingering[keyPath: hand] = isOn ? -1 : finger.value
        let isEmpty = fingering == Fingering(left: -1, right: -1)
        return change(
            named: finger.hand == .left ? "Fretting Finger" : "Picking Finger", at: cursor
        ) { note, _ in note.fingering = isEmpty ? nil : fingering }
    }

    // MARK: Ties

    /// The beat a tie at the cursor would hold a note from, and that note.
    private struct Source {
        var bar: Int
        var index: Int
        var note: Note
        var fret: Int
    }

    private func tieRefusal(at cursor: TabCursor) -> String? {
        switch Self.locate(cursor, in: song, track: track) {
        case .failure(let message): return message
        case .holding: return Self.noBeatStarts(cursor)
        case .beat, .free, .emptyVoice: break
        }
        guard let source = source(at: cursor) else {
            return "There is no note just before this one on this string to hold."
        }
        if source.note.value?.isDead == true { return "A dead note can’t be held." }
        return place(at: cursor) == nil ? otherVoiceMessage(at: cursor) : nil
    }

    /// The note on the cursor's string in the beat just before it in its voice.
    private func source(at cursor: TabCursor) -> Source? {
        let measures = song.tracks[track].measures
        var bar = cursor.bar
        var end: Int
        switch Self.locate(cursor, in: song, track: track) {
        case .beat(let index): end = index
        default:
            end = measures[bar].voices[cursor.voice].beats.count
            // Further on in the bar, rests would come between.
            let ticks = measures[bar].voices[cursor.voice].beats.reduce(0) { $0 + $1.ticks }
            guard cursor.tick <= ticks else { return nil }
        }
        while true {
            let beats =
                measures[bar].voices.indices.contains(cursor.voice)
                ? measures[bar].voices[cursor.voice].beats : []
            if let index = beats[..<min(end, beats.count)].lastIndex(where: { $0.status != 0 }) {
                guard beats[index].status != 2,
                    let position = beats[index].notes.firstIndex(where: {
                        $0.string == cursor.string
                    })
                else { return nil }
                let fret = song.tracks[track].resolvedFrets()[bar][cursor.voice][index][position]
                return Source(
                    bar: bar, index: index, note: beats[index].notes[position], fret: fret)
            }
            // Nothing earlier in this bar: only a bar full of nothing lies between.
            guard bar > 0 else { return nil }
            bar -= 1
            end = .max
        }
    }

    private mutating func toggleTie(at cursor: TabCursor) -> EditOutcome {
        var changed = song
        var after = cursor
        if let place = place(at: cursor), place.note.value?.isTie == true {
            // Played again, at the fret it was holding.
            changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[place.index]
                .notes[place.position].value = NoteValue(kind: 1, fret: Int8(clamping: place.fret))
            record(Technique.tie.title, after: changed, cursorBefore: cursor, cursorAfter: cursor)
            return EditOutcome(song: song, cursor: cursor, changed: true)
        }
        guard let source = source(at: cursor) else { return refuse(Self.noNote, at: cursor) }
        let held = NoteValue(kind: 2, fret: Int8(clamping: source.fret))
        let new = Note(string: cursor.string, value: held, dynamic: source.note.dynamic)
        guard case .beat(let index) = Self.locate(cursor, in: song, track: track) else {
            switch placing(new, at: cursor) {
            case .refused(let message): return refuse(message, at: cursor)
            case .placed(let song, let beat):
                changed = song
                after.beat = beat
            }
            Self.endJoins(from: source.bar, source.index, at: cursor, in: &changed.tracks[track])
            record(Technique.tie.title, after: changed, cursorBefore: cursor, cursorAfter: after)
            return EditOutcome(song: song, cursor: after, changed: true)
        }
        var beat = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
        if beat.status == 2 {
            beat.status = nil
            beat.notes = []
        }
        if let position = beat.notes.firstIndex(where: { $0.string == cursor.string }) {
            // Its own techniques would no longer be drawn, so none is left hidden on it.
            var note = beat.notes[position]
            for technique in Technique.allCases
            where technique != .tie && technique != .wideVibrato && !technique.isForWholeBeat {
                Self.set(technique, false, on: &note, in: &beat)
            }
            note.changeEffects { effects in
                for technique in [Technique.palmMute, .letRing] {
                    effects.setBit(of: technique, false)
                }
            }
            note.fingering = nil
            note.value = held
            beat.notes[position] = note
            // Nothing is played in the beat any more: no strum or slap either.
            if beat.notes.allSatisfy({ $0.value?.isTie == true }) {
                for technique in beat.wholeBeatTechniques { beat.set(technique, false) }
            }
        } else {
            beat.notes.append(new)
            beat.notes.sort { $0.string < $1.string }
        }
        changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index] = beat
        Self.endJoins(from: source.bar, source.index, at: cursor, in: &changed.tracks[track])
        Self.forEachHeldNote(
            after: (cursor.bar, index), voice: cursor.voice, string: cursor.string,
            in: &changed.tracks[track]
        ) { beat in
            for position in beat.notes.indices where beat.notes[position].string == cursor.string {
                beat.notes[position].value?.fret = held.fret
            }
        }
        record(Technique.tie.title, after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }

    /// A note held into the next beat no longer joins to it.
    private static func endJoins(
        from bar: Int, _ index: Int, at cursor: TabCursor, in track: inout Track
    ) {
        var beat = track.measures[bar].voices[cursor.voice].beats[index]
        for position in beat.notes.indices where beat.notes[position].string == cursor.string {
            for technique in [Technique.hammer, .legatoSlide, .shiftSlide] {
                set(technique, false, on: &beat.notes[position])
            }
        }
        track.measures[bar].voices[cursor.voice].beats[index] = beat
    }

    // MARK: Helpers

    /// The note at the cursor and where it is stored.
    private struct Place {
        var index: Int
        var position: Int
        var beat: Beat
        var fret: Int
        var note: Note { beat.notes[position] }
    }

    private func place(at cursor: TabCursor) -> Place? {
        guard case .beat(let index) = Self.locate(cursor, in: song, track: track) else {
            return nil
        }
        let beat = song.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[index]
        guard beat.status != 2,
            let position = beat.notes.firstIndex(where: { $0.string == cursor.string })
        else { return nil }
        var fret = Int(beat.notes[position].value?.fret ?? 0)
        if beat.notes[position].value?.isTie == true {
            fret = song.tracks[track].resolvedFrets()[cursor.bar][cursor.voice][index][position]
        }
        return Place(index: index, position: position, beat: beat, fret: fret)
    }

    /// The next note on the string in this voice, in this bar or the next, with no rest between.
    private func noteAfter(_ place: Place, at cursor: TabCursor) -> Note? {
        let measures = song.tracks[track].measures
        for bar in cursor.bar...(cursor.bar + 1) where measures.indices.contains(bar) {
            guard measures[bar].voices.indices.contains(cursor.voice) else { continue }
            let beats = measures[bar].voices[cursor.voice].beats
            for beat in beats.dropFirst(bar == cursor.bar ? place.index + 1 : 0)
            where beat.status != 0 {
                if beat.status == 2 { return nil }
                if let note = beat.notes.first(where: { $0.string == cursor.string }) {
                    return note
                }
            }
        }
        return nil
    }

    private func openPitch(of string: Int) -> Int {
        Self.openPitch(of: string, in: song.tracks[track])
    }

    static func openPitch(of string: Int, in track: Track) -> Int {
        track.tuning.indices.contains(string - 1) ? Int(track.tuning[string - 1]) : 0
    }

    /// Changes the note at the cursor and its beat, as one undo step named after the technique.
    private mutating func change(
        _ technique: Technique, at cursor: TabCursor,
        _ edit: (inout Note, inout Beat) -> Void
    ) -> EditOutcome {
        change(named: technique.title, at: cursor, edit)
    }

    private mutating func change(
        named name: String, at cursor: TabCursor, _ edit: (inout Note, inout Beat) -> Void
    ) -> EditOutcome {
        guard let place = place(at: cursor) else { return refuse(Self.noNote, at: cursor) }
        var note = place.note
        var beat = place.beat
        edit(&note, &beat)
        beat.notes[place.position] = note
        var changed = song
        changed.tracks[track].measures[cursor.bar].voices[cursor.voice].beats[place.index] = beat
        guard changed != song else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        record(name, after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }

    /// Puts one that needs no value on a note or takes any off, with what it replaces. `beat`
    /// still holds the note as it was.
    private static func set(
        _ technique: Technique, _ isOn: Bool, on note: inout Note, in beat: inout Beat
    ) {
        if technique.isForWholeBeat {
            beat.set(technique, isOn)
            if let same = beat.notes.first(where: { $0.string == note.string }) { note = same }
            return
        }
        switch technique {
        case .vibrato where isOn: beat.setWideVibrato(false)
        case .wideVibrato:
            beat.setWideVibrato(isOn)
            if isOn {
                // It is over the whole beat, so it replaces each note's own.
                note.changeEffects { $0.flags2 &= ~0x40 }
                for position in beat.notes.indices {
                    beat.notes[position].changeEffects { $0.flags2 &= ~0x40 }
                }
                note.givePitch()
            }
        case .dead where isOn:
            // The beat's wide vibrato goes with its last note that has a pitch.
            let string = note.string
            if beat.notes.allSatisfy({ $0.string == string || $0.value?.isDead == true }) {
                beat.setWideVibrato(false)
            }
        default: break
        }
        set(technique, isOn, on: &note)
    }

    private static func set(_ technique: Technique, _ isOn: Bool, on note: inout Note) {
        func slide(_ bit: UInt8, replacing other: UInt8 = 0) {
            note.changeEffects { effects in
                let bits = (effects.slide ?? 0) & ~bit & ~(isOn ? other : 0) | (isOn ? bit : 0)
                effects.slide = bits == 0 ? nil : bits
            }
        }
        switch technique {
        case .hammer:
            note.changeEffects { $0.flags1 = $0.flags1 & ~0x02 | (isOn ? 0x02 : 0) }
        case .shiftSlide: slide(0x01, replacing: 0x02)
        case .legatoSlide: slide(0x02, replacing: 0x01)
        case .slideOutDown: slide(0x04)
        case .slideOutUp: slide(0x08)
        case .slideInFromBelow: slide(0x10)
        case .slideInFromAbove: slide(0x20)
        case .vibrato:
            note.changeEffects { $0.flags2 = $0.flags2 & ~0x40 | (isOn ? 0x40 : 0) }
            if isOn { note.givePitch() }
        case .staccato:
            note.changeEffects { $0.flags2 = $0.flags2 & ~0x01 | (isOn ? 0x01 : 0) }
        case .naturalHarmonic:
            note.changeEffects { $0.harmonic = isOn ? .natural : nil }
            if isOn { note.givePitch() }
        case .dead:
            note.value?.kind = isOn ? 3 : 1
            if isOn {
                note.changeEffects { effects in
                    effects.harmonic = nil
                    effects.bend = nil
                    effects.flags2 &= ~0x40
                }
            }
        case .ghost: note.isGhost = isOn
        case .accent:
            note.isAccent = isOn
            if isOn { note.isHeavyAccent = false }
        case .heavyAccent:
            note.isHeavyAccent = isOn
            if isOn { note.isAccent = false }
        case .bend, .bendRelease: if !isOn { note.changeEffects { $0.bend = nil } }
        case .grace: if !isOn { note.changeEffects { $0.grace = nil } }
        case .artificialHarmonic, .tappedHarmonic:
            if !isOn { note.changeEffects { $0.harmonic = nil } }
        case .wideVibrato, .tie, .palmMute, .letRing, .tap, .slap, .pop, .brushDown, .brushUp,
            .rolledDown, .rolledUp, .rasgueado:
            break
        }
    }
}

extension Note {
    /// Changes the note's effects; none are stored when nothing is left.
    fileprivate mutating func changeEffects(_ change: (inout NoteEffects) -> Void) {
        let before = effects ?? NoteEffects()
        var after = before
        change(&after)
        guard after != before else { return }
        effects = after == NoteEffects() ? nil : after
    }

    /// A dead note that gets a bend, vibrato or harmonic is a played note again.
    fileprivate mutating func givePitch() {
        if value?.isDead == true { value?.kind = 1 }
    }

    /// The same note at another fret: a harmonic's touch point moves with it.
    mutating func moveHarmonic(from old: Int, to new: Int, openPitch: Int) {
        switch effects?.harmonic {
        case .tapped(let fret):
            effects?.harmonic = .tapped(fret: UInt8(clamping: Int(fret) + new - old))
        case .artificial(let semitone, let accidental, let octave):
            let above = Harmonic.artificialFretsAbove(
                semitone: semitone, accidental: accidental, octave: octave,
                playedPitch: openPitch + old)
            effects?.harmonic = .artificial(fretsAbove: above, playedPitch: openPitch + new)
        default: break
        }
    }
}

extension NoteEffects {
    /// Palm mute and let ring.
    fileprivate mutating func setBit(of technique: Technique, _ isOn: Bool) {
        switch technique {
        case .palmMute: flags2 = flags2 & ~0x02 | (isOn ? 0x02 : 0)
        case .letRing: flags1 = flags1 & ~0x08 | (isOn ? 0x08 : 0)
        default: break
        }
    }
}

extension Beat {
    /// One of the techniques for the whole beat. Those of its kind replace each other; held notes
    /// don't get any.
    fileprivate mutating func set(_ technique: Technique, _ isOn: Bool) {
        var after = effects ?? BeatEffects()
        switch technique {
        case .palmMute, .letRing:
            for position in notes.indices where !isOn || notes[position].value?.isTie != true {
                notes[position].changeEffects { $0.setBit(of: technique, isOn) }
            }
        case .tap: after.slap = isOn ? 1 : nil
        case .slap: after.slap = isOn ? 2 : nil
        case .pop: after.slap = isOn ? 3 : nil
        // The speed is a 64th for a brush, as in the user's songs, and a 16th for a roll; .gp5
        // has the two bytes swapped (see `strum`).
        case .brushDown: after.stroke = isOn ? Stroke(down: 0, up: 2) : nil
        case .brushUp: after.stroke = isOn ? Stroke(down: 2, up: 0) : nil
        case .rolledDown: after.stroke = isOn ? Stroke(down: 0, up: 4) : nil
        case .rolledUp: after.stroke = isOn ? Stroke(down: 4, up: 0) : nil
        case .rasgueado: after.flags2 = after.flags2 & ~0x01 | (isOn ? 0x01 : 0)
        default: return
        }
        if after != effects ?? BeatEffects() {
            effects = after == BeatEffects() ? nil : after
        }
    }

    /// Palm mute and let ring for a note added to the beat, when the beat has them.
    mutating func matchWholeBeat(onString string: Int) {
        for technique in [Technique.palmMute, .letRing]
        where wholeBeatTechniques.contains(technique) {
            for position in notes.indices where notes[position].string == string {
                notes[position].changeEffects { $0.setBit(of: technique, true) }
            }
        }
    }

    fileprivate mutating func setWideVibrato(_ isOn: Bool) {
        guard (effects?.isVibrato ?? false) != isOn else { return }
        var after = effects ?? BeatEffects()
        after.flags1 = after.flags1 & ~0x02 | (isOn ? 0x02 : 0)
        effects = after == BeatEffects() ? nil : after
    }
}
