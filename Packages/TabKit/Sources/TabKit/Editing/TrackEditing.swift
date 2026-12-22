/// A guitar tuning with a name (S3.8): open-string pitches as MIDI notes, lowest string first.
public struct TuningPreset: Equatable, Sendable {
    public var name: String
    public var pitches: [Int]

    /// For six strings, as fingerstyle players use them.
    public static let all = [
        TuningPreset(name: "Standard", pitches: [40, 45, 50, 55, 59, 64]),
        TuningPreset(name: "Drop D", pitches: [38, 45, 50, 55, 59, 64]),
        TuningPreset(name: "Double drop D", pitches: [38, 45, 50, 55, 59, 62]),
        TuningPreset(name: "DADGAD", pitches: [38, 45, 50, 55, 57, 62]),
        TuningPreset(name: "Open G", pitches: [38, 43, 50, 55, 59, 62]),
        TuningPreset(name: "Open D", pitches: [38, 45, 50, 54, 57, 62]),
        TuningPreset(name: "Half-step down", pitches: [39, 44, 49, 54, 58, 63]),
    ]
}

/// What the tuning box shows about the track.
public struct TrackSettings: Equatable, Sendable {
    /// Open-string pitches, lowest string first.
    public var pitches: [Int]
    public var capo: Int

    public init(pitches: [Int], capo: Int) {
        self.pitches = pitches
        self.capo = capo
    }
}

/// The track's tuning and capo (S3.8). The fret numbers never change, so with another tuning or
/// capo the notes sound different.
extension NoteEditor {
    /// The lowest and highest an open string can be made (A0 to F6, well past any guitar's).
    private static let pitchRange = 21...88
    public static let highestCapo = 12

    public var trackSettings: TrackSettings {
        guard song.tracks.indices.contains(track) else {
            return TrackSettings(pitches: [], capo: 0)
        }
        return TrackSettings(
            pitches: song.tracks[track].openStrings.map(Int.init),
            capo: Int(song.tracks[track].capo))
    }

    /// Tunes the open strings, lowest first.
    public mutating func setTuning(_ pitches: [Int], at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        let old = trackSettings.pitches
        guard !old.isEmpty, pitches.count == old.count else {
            return refuse("This tuning is for \(pitches.count) strings.", at: cursor)
        }
        for (pitch, before) in zip(pitches, old) where pitch != before {
            if pitch < Self.pitchRange.lowerBound {
                return refuse("This string can’t be tuned any lower.", at: cursor)
            }
            if pitch > Self.pitchRange.upperBound {
                return refuse("This string can’t be tuned any higher.", at: cursor)
            }
        }
        var changed = song
        for (index, pitch) in pitches.enumerated() {
            changed.tracks[track].tuning[pitches.count - 1 - index] = Int32(pitch)
        }
        // By string number: how far each string's sound moved.
        let moves = zip(pitches, old).map { $0 - $1 }.reversed().map { $0 }
        changed.tracks[track].moveArtificialHarmonics(by: moves)
        return finish("Tuning", changed, at: cursor)
    }

    /// 0 takes the capo off.
    public mutating func setCapo(_ fret: Int, at cursor: TabCursor) -> EditOutcome {
        stopTyping()
        guard song.tracks.indices.contains(track), (0...Self.highestCapo).contains(fret) else {
            return refuse("The capo can be at frets 1 to \(Self.highestCapo).", at: cursor)
        }
        var changed = song
        changed.tracks[track].capo = Int32(fret)
        return finish("Capo", changed, at: cursor)
    }

    private mutating func finish(
        _ name: String, _ changed: Song, at cursor: TabCursor
    ) -> EditOutcome {
        guard changed != song else {
            return EditOutcome(song: song, cursor: cursor, changed: false)
        }
        record(name, after: changed, cursorBefore: cursor, cursorAfter: cursor)
        return EditOutcome(song: song, cursor: cursor, changed: true)
    }
}

extension Track {
    /// .gp5 stores an artificial harmonic by the note that sounds: it moves with its string, so
    /// that it is still touched at the same fret. `semitones` is per string, highest first.
    fileprivate mutating func moveArtificialHarmonics(by semitones: [Int]) {
        for bar in measures.indices {
            for voice in measures[bar].voices.indices {
                for beat in measures[bar].voices[voice].beats.indices {
                    let notes = measures[bar].voices[voice].beats[beat].notes
                    for (index, note) in notes.enumerated() {
                        guard semitones.indices.contains(note.string - 1) else { continue }
                        measures[bar].voices[voice].beats[beat].notes[index]
                            .moveArtificialHarmonic(by: semitones[note.string - 1])
                    }
                }
            }
        }
    }
}

extension Note {
    /// Its string sounds this much higher: the harmonic is still touched at the same fret.
    mutating func moveArtificialHarmonic(by semitones: Int) {
        guard semitones != 0,
            case .artificial(let semitone, let accidental, let octave) = effects?.harmonic
        else { return }
        effects?.harmonic = .artificial(
            pitch: Int(semitone) + Int(accidental) + semitones, octave: octave)
    }
}
