import Foundation

/// One track as notes on a treble staff that sounds an octave lower than written, as guitar music
/// is printed. The capo isn't counted, so the notes agree with the fret numbers and chord names.
public struct StaffNotes: Equatable, Sendable {
    public struct Sign: Equatable, Sendable {
        /// 1 sharp, -1 flat, 0 natural.
        public var alteration: Int
        /// In brackets: a sign in the bar before no longer applies.
        public var isReminder: Bool
    }

    public struct Note: Equatable, Sendable {
        /// 1 = highest string.
        public var string: Int
        public var pitch: WrittenPitch
        public var sign: Sign?
        /// Tied from an earlier note, so not struck again.
        public var isHeld: Bool
        public var isDead: Bool
        public var isHarmonic = false
    }

    /// One beat of one voice.
    public struct Beat: Equatable, Sendable {
        public var voice: Int
        /// Ticks from the bar's start.
        public var tick: Int
        /// As stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver…
        public var duration: Int8
        /// Lowest first; none on a rest.
        public var notes: [Note]
    }

    /// Per bar: its key, and its beats (voice 1 first).
    public var keys: [StaffKey] = []
    public var bars: [[Beat]] = []

    public init(song: Song, track index: Int) {
        guard song.tracks.indices.contains(index) else { return }
        let track = song.tracks[index]
        let count = min(song.measureHeaders.count, track.measures.count)
        keys = Self.keys(song, count: count)
        bars = Array(repeating: [], count: count)
        let frets = track.resolvedFrets()
        let voices = track.measures.prefix(count).map(\.voices.count).max() ?? 0
        for voice in 0..<voices { read(voice, of: track, frets: frets) }
        for bar in bars.indices { addSigns(bar) }
    }

    private static func keys(_ song: Song, count: Int) -> [StaffKey] {
        var key = StaffKey(sharps: Int(song.header.key))
        return song.measureHeaders.prefix(count).map { header in
            if let change = header.keyChange {
                key = StaffKey(sharps: Int(change.root), isMinor: change.type == 1)
            }
            return key
        }
    }

    // MARK: Pitches

    /// A beat before its notes are named: the MIDI note to write for each.
    private struct Heard {
        struct Note {
            var string: Int
            var midi: Int
            var isHeld: Bool
            var isDead: Bool
            var isHarmonic: Bool
        }

        var bar: Int
        var tick: Int
        var duration: Int8
        var notes: [Note]
    }

    private mutating func read(_ voice: Int, of track: Track, frets: [[[[Int]]]]) {
        let strings = track.openStrings.count
        var line: [Heard] = []
        for bar in bars.indices where track.measures[bar].voices.indices.contains(voice) {
            var tick = 0
            for (beat, beatFrets) in zip(track.measures[bar].voices[voice].beats, frets[bar][voice])
            where beat.status != 0 {
                let notes = zip(beat.notes, beatFrets).filter {
                    (1...max(strings, 1)).contains($0.0.string)
                }.map { note, fret in
                    let open = Int(track.tuning[note.string - 1])
                    let harmonic = note.effects?.harmonic
                    return Heard.Note(
                        string: note.string,
                        midi: open + Self.semitones(harmonic, fret: fret, openPitch: open) + 12,
                        isHeld: note.value?.isTie == true, isDead: note.value?.isDead == true,
                        isHarmonic: harmonic != nil)
                }
                line.append(
                    Heard(
                        bar: bar, tick: tick, duration: beat.duration,
                        notes: beat.status == 2 ? [] : notes))
                tick += beat.ticks
            }
        }
        // What was last struck on each string: a held note stays that note, spelled the same.
        var struck: [Int: (pitch: WrittenPitch, isHarmonic: Bool)] = [:]
        for (position, beat) in line.enumerated() {
            let notes = beat.notes.map { note in
                let held = note.isHeld ? struck[note.string] : nil
                let pitch = held?.pitch ?? self.pitch(of: note, at: position, in: line)
                let isHarmonic = held?.isHarmonic ?? note.isHarmonic
                struck[note.string] = (pitch, isHarmonic)
                return Note(
                    string: note.string, pitch: pitch, isHeld: note.isHeld, isDead: note.isDead,
                    isHarmonic: isHarmonic)
            }
            bars[beat.bar].append(
                Beat(
                    voice: voice, tick: beat.tick, duration: beat.duration,
                    notes: notes.sorted {
                        ($0.pitch.place, $1.string) < ($1.pitch.place, $0.string)
                    }))
        }
    }

    /// How far above its open string a note is written: its fret, or for a harmonic what is
    /// heard.
    private static func semitones(_ harmonic: Harmonic?, fret: Int, openPitch: Int) -> Int {
        guard let harmonic else { return fret }
        let overtone = harmonic.overtone(fret: fret, openPitch: openPitch)
        let above = Int((12 * log2(Double(overtone))).rounded())
        return harmonic == .natural && overtone > 1 ? above : fret + above
    }

    /// A note outside the key is a sharp when its voice next steps up, a flat when it steps down
    /// (one or two semitones, in this bar or the next). After a jump it has its usual name, and
    /// so do notes with a plain letter of their own.
    private func pitch(of note: Heard.Note, at position: Int, in line: [Heard]) -> WrittenPitch {
        let bar = line[position].bar
        let usual = keys[bar].usualPitch(note.midi)
        let isOutside = usual.alteration != keys[bar].alteration(ofLetter: usual.letter)
        let hasPlainLetter = WrittenPitch.semitones.contains(note.midi % 12)
        guard isOutside, !hasPlainLetter, !note.isDead else { return usual }
        for next in line[(position + 1)...] {
            guard next.bar <= bar + 1 else { break }
            let steps = next.notes.filter { !$0.isHeld && !$0.isDead }.map { $0.midi - note.midi }
            guard let step = steps.min(by: { abs($0) < abs($1) }), step != 0 else { continue }
            guard abs(step) <= 2 else { break }
            let alteration = step.signum()
            guard
                let letter = WrittenPitch.semitones.firstIndex(of: (note.midi - alteration) % 12)
            else { break }
            return WrittenPitch(note.midi, letter: letter, alteration: alteration)
        }
        return usual
    }

    // MARK: Signs

    /// A sign is written where a note differs from the key or from the last sign on its line or
    /// space in the bar, whichever voice that was in. Held and dead notes have none.
    private mutating func addSigns(_ bar: Int) {
        let key = keys[bar]
        let before = bar > 0 && keys[bar - 1] == key ? lastAlterations(bar - 1) : [:]
        var inForce: [Int: Int] = [:]  // by place
        for (beat, note) in struckNotes(bar) {
            let pitch = bars[bar][beat].notes[note].pitch
            let normal = key.alteration(ofLetter: pitch.letter)
            let isReminder =
                inForce[pitch.place] == nil && pitch.alteration == normal
                && before[pitch.place] ?? normal != normal
            guard isReminder || (inForce[pitch.place] ?? normal) != pitch.alteration else {
                continue
            }
            inForce[pitch.place] = pitch.alteration
            bars[bar][beat].notes[note].sign = Sign(
                alteration: pitch.alteration, isReminder: isReminder)
        }
    }

    /// Notes that can carry a sign, as positions, in the order they are read: by time, then from
    /// the top down.
    private func struckNotes(_ bar: Int) -> [(beat: Int, note: Int)] {
        let beats = bars[bar]
        return beats.indices.flatMap { beat in beats[beat].notes.indices.map { (beat, $0) } }
            .filter { !beats[$0.0].notes[$0.1].isHeld && !beats[$0.0].notes[$0.1].isDead }
            .sorted { one, other in
                let (first, second) = (beats[one.0], beats[other.0])
                return (first.tick, second.notes[other.1].pitch.place, first.voice)
                    < (second.tick, first.notes[one.1].pitch.place, second.voice)
            }
    }

    /// How the last note struck on each line and space of a bar was altered.
    private func lastAlterations(_ bar: Int) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for (beat, note) in struckNotes(bar) {
            let pitch = bars[bar][beat].notes[note].pitch
            result[pitch.place] = pitch.alteration
        }
        return result
    }
}
