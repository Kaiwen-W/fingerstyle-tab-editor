extension SongChanges {
    /// One of the two songs, laid out for comparing: bar by bar, what sounds and what is written.
    struct Reading {
        /// What starts at one moment, in whichever voice.
        struct Moment: Equatable {
            var hits: Set<GuitarHit> = []
            var chords: [String] = []
            var texts: [String] = []
            var marks: Set<Technique> = []
            var diagrams: [Chord] = []
            var tremoloBars: [Bend] = []
            var pickStrokes: [Int8] = []
            var fadesIn = false
            var tempo: Int32?
            /// Instrument and levels, when any of them changes.
            var sound: [Int8]?
        }

        let song: Song
        let track: Int
        let notes: [[SoundingNote]]
        /// By place in the bar, in `BarCheck.units`.
        let moments: [[Int: Moment]]

        var measures: [Measure] { song.tracks[track].measures }
        var barCount: Int { min(song.measureHeaders.count, measures.count) }

        init(_ song: Song, track: Int) {
            self.song = song
            self.track = track
            notes = Self.notes(of: song, track: track)
            moments = Self.moments(of: song, track: track)
        }

        /// "2.5", in beats of the time signature from 1.
        func place(_ start: Int, inBar bar: Int) -> String {
            WrittenBeat.place(start, in: song.timeSignature(ofBar: bar))
        }

        /// Held parts belong to the note they hold, as in playback. A held note with nothing
        /// before it to hold isn't heard, so it is left out.
        private static func notes(of song: Song, track index: Int) -> [[SoundingNote]] {
            let track = song.tracks[index]
            var result: [[SoundingNote]] = track.measures.map { _ in [] }
            for voice in 0..<2 {
                var barStart = 0
                /// By string: which note rings, and when it ends.
                var ringing: [Int: (bar: Int, index: Int, end: Int)] = [:]
                for (bar, measure) in track.measures.enumerated()
                where measure.voices.indices.contains(voice) {
                    var start = 0
                    for (position, beat) in measure.voices[voice].beats.enumerated()
                    where beat.status != 0 {
                        let units = BarCheck.units(beat)
                        for note in beat.status == 2 ? [] : beat.notes {
                            if note.value?.isTie == true {
                                guard let held = ringing[note.string], held.end == barStart + start
                                else { continue }
                                result[held.bar][held.index].hold(note, in: beat, for: units)
                                ringing[note.string]?.end += units
                                continue
                            }
                            let open = NoteEditor.openPitch(of: note.string, in: track)
                            ringing[note.string] = (
                                bar, result[bar].count, barStart + start + units
                            )
                            result[bar].append(
                                SoundingNote(
                                    note, in: beat, openPitch: open, bar: bar, voice: voice,
                                    beat: position, start: start, units: units))
                        }
                        start += units
                    }
                    barStart +=
                        song.measureHeaders.indices.contains(bar)
                        ? PlaybackEvents.barLength(bar, in: song) : start
                }
            }
            return result
        }

        private static func moments(of song: Song, track index: Int) -> [[Int: Moment]] {
            let track = song.tracks[index]
            let frets = track.resolvedFrets()
            return track.measures.enumerated().map { bar, measure in
                var moments: [Int: Moment] = [:]
                for (voice, content) in measure.voices.enumerated() {
                    var start = 0
                    for (beat, beatFrets) in zip(content.beats, frets[bar][voice])
                    where beat.status != 0 {
                        moments[start, default: Moment()].add(
                            beat, WrittenBeat(beat, frets: beatFrets, in: track))
                        start += BarCheck.units(beat)
                    }
                }
                return moments
            }
        }
    }
}

extension SongChanges.Reading.Moment {
    fileprivate mutating func add(_ beat: Beat, _ written: WrittenBeat) {
        hits.formUnion(written.hits)
        marks.formUnion(written.marks)
        // Both voices may have the same one: it is drawn once.
        if let chord = written.chord, !chords.contains(chord) { chords.append(chord) }
        if let text = written.text, !text.isEmpty, !texts.contains(text) { texts.append(text) }
        if let chord = beat.chord, !chord.name.isEmpty { diagrams.append(chord) }
        if let bar = beat.effects?.tremoloBar { tremoloBars.append(bar) }
        if let stroke = beat.effects?.pickStroke { pickStrokes.append(stroke) }
        if beat.effects?.isFadeIn == true { fadesIn = true }
        guard let change = beat.mixTableChange else { return }
        if change.tempo > 0 { tempo = tempo ?? change.tempo }
        let levels = [change.instrument] + change.levels
        if levels.contains(where: { $0 != -1 }) { sound = sound ?? levels }
    }
}

extension SongChanges.SoundingNote {
    fileprivate init(
        _ note: Note, in beat: Beat, openPitch: Int, bar: Int, voice: Int, beat index: Int,
        start: Int, units: Int
    ) {
        let fret = Int(note.value?.fret ?? 0)
        let techniques = NoteTechniques(note, in: beat, fret: fret, openPitch: openPitch)
        self.init(
            bar: bar, voice: voice, beat: index, tick: start / BarCheck.parts, string: note.string,
            fret: fret, length: 0, marks: [], level: note.level, fingers: techniques.fingers,
            start: start, units: 0, pitch: openPitch + fret)
        details.playedLength = note.durationPercent
        hold(note, in: beat, for: units)
    }

    /// Adds the stored note, or one that holds it on.
    fileprivate mutating func hold(_ note: Note, in beat: Beat, for more: Int) {
        units += more
        length = PlaybackEvents.crotchets(units)
        marks.formUnion(
            NoteTechniques(note, in: beat, fret: fret, openPitch: pitch - fret).on
                .filter { !WrittenBeat.isForWholeBeat($0) && $0 != .tie })
        guard let effects = note.effects else { return }
        if let bend = effects.bend { details.bends.append(bend) }
        if let grace = effects.grace { details.graces.append(grace) }
        if let harmonic = effects.harmonic { details.harmonics.append(harmonic) }
        if let trill = effects.trill { details.trills.append(trill) }
        if let tremolo = effects.tremoloPicking { details.tremolos.append(tremolo) }
    }
}

/// Which bar of one song is which of the other, as a diff matches lines.
enum BarMatching {
    /// Dearer than half of any change, so that two bars with nothing in common are still one
    /// changed bar and not a deleted and an added one.
    private static let gap = 0.6
    /// How far bars are looked for beyond what was added or deleted; it keeps long songs quick.
    private static let reach = 40

    static func pairs(
        _ old: SongChanges.Reading, _ new: SongChanges.Reading
    ) -> [SongChanges.BarPair] {
        func isSame(_ from: Int, _ to: Int) -> Bool {
            old.measures[from] == new.measures[to]
                && old.song.measureHeaders[from].marker == new.song.measureHeaders[to].marker
        }
        let (oldCount, newCount) = (old.barCount, new.barCount)
        var top = 0
        while top < min(oldCount, newCount), isSame(top, top) { top += 1 }
        var bottom = 0
        while bottom < min(oldCount, newCount) - top,
            isSame(oldCount - 1 - bottom, newCount - 1 - bottom)
        {
            bottom += 1
        }
        let (rows, columns) = (oldCount - top - bottom, newCount - top - bottom)
        let oldKeys = (0..<rows).map { keys(old.notes[top + $0]) }
        let newKeys = (0..<columns).map { keys(new.notes[top + $0]) }

        /// What turning one bar into the other costs: 0 when they are the same, at most 1.
        func change(_ row: Int, _ column: Int) -> Double {
            if isSame(top + row, top + column) { return 0 }
            let (from, to) = (oldKeys[row], newKeys[column])
            let most = max(from.count, to.count)
            guard most > 0 else { return 0.1 }
            return 1 - 0.9 * Double(from.intersection(to).count) / Double(most)
        }

        let width = abs(rows - columns) + reach
        var cost = Array(
            repeating: Array(repeating: Double.infinity, count: columns + 1), count: rows + 1)
        for row in 0...rows {
            for column in 0...columns where abs(row - column) <= width {
                if row == 0 || column == 0 {
                    cost[row][column] = Double(row + column) * gap
                    continue
                }
                cost[row][column] = min(
                    cost[row - 1][column - 1] + change(row - 1, column - 1),
                    cost[row - 1][column] + gap, cost[row][column - 1] + gap)
            }
        }

        var middle: [SongChanges.BarPair] = []
        var (row, column) = (rows, columns)
        while row > 0 || column > 0 {
            if row > 0, column > 0,
                cost[row][column] == cost[row - 1][column - 1] + change(row - 1, column - 1)
            {
                (row, column) = (row - 1, column - 1)
                middle.append(.init(before: top + row, after: top + column))
            } else if column > 0, row == 0 || cost[row][column] == cost[row][column - 1] + gap {
                column -= 1
                middle.append(.init(before: nil, after: top + column))
            } else {
                row -= 1
                middle.append(.init(before: top + row, after: nil))
            }
        }
        return (0..<top).map { .init(before: $0, after: $0) } + middle.reversed()
            + (0..<bottom).reversed().map {
                .init(before: oldCount - 1 - $0, after: newCount - 1 - $0)
            }
    }

    private static func keys(_ notes: [SongChanges.SoundingNote]) -> Set<[Int]> {
        Set(notes.map { [$0.start, $0.voice, $0.string, $0.fret] })
    }
}
