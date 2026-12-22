extension Track {
    /// The fret of every note, indexed [bar][voice][beat][note]. A tied note takes the fret of the
    /// note it continues: the most recent note on the same string in the same voice (empty beats
    /// skipped), as Guitar Pro and PyGuitarPro read it. Frets outside 0–99 read as 0.
    public func resolvedFrets() -> [[[[Int]]]] {
        var last: [[Int: Int]] = [[:], [:]]
        return measures.map { measure in
            measure.voices.enumerated().map { voiceIndex, voice in
                voice.beats.map { beat in
                    let previous = voiceIndex < last.count ? last[voiceIndex] : [:]
                    let frets = beat.notes.map { note -> Int in
                        let raw =
                            note.value.map {
                                $0.kind == 2 ? previous[note.string] ?? -1 : Int($0.fret)
                            } ?? 0
                        return (0..<100).contains(raw) ? raw : 0
                    }
                    if beat.status != 0 && voiceIndex < last.count {
                        for (note, fret) in zip(beat.notes, frets) {
                            last[voiceIndex][note.string] = fret
                        }
                    }
                    return frets
                }
            }
        }
    }

    /// True for drum tracks (flag, or MIDI channel 10 as PyGuitarPro treats it).
    public var isPercussion: Bool {
        flags & 0x01 != 0 || channel - 1 == 9
    }
}

extension NoteValue {
    public var isTie: Bool { kind == 2 }
    public var isDead: Bool { kind == 3 }
}

public enum StrumDirection: Equatable, Sendable {
    case up, down
}

extension Chord {
    /// Fret per string (highest first) for a track with `strings` strings; -1 = not played.
    public func frets(strings: Int) -> [Int32] {
        let stored: [Int32] =
            switch format {
            case .old(_, let frets): frets
            case .new(let chord): chord.frets
            }
        return (0..<max(0, strings)).map { $0 < stored.count ? stored[$0] : -1 }
    }
}

extension Beat {
    /// GP5 stores the two strum bytes swapped: a non-zero "up" byte is a downward strum.
    public var strum: StrumDirection? {
        guard let stroke = effects?.stroke else { return nil }
        if stroke.up > 0 { return .down }
        if stroke.down > 0 { return .up }
        return nil
    }

    /// GP5 stores a strum's speed, not whether it is rolled: a 16th or slower is a roll.
    public var isRolled: Bool {
        max(effects?.stroke?.up ?? 0, effects?.stroke?.down ?? 0) >= 4
    }

    /// Length in ticks (a quarter note is 960). Empty beats take no time.
    public var ticks: Int {
        guard status != 0 else { return 0 }
        let shift = Int(duration) + 2
        guard (0..<12).contains(shift) else { return 0 }
        var ticks = 3840 / (1 << shift)
        if isDotted { ticks = ticks * 3 / 2 }
        let (enters, times) = tupletRatio
        return ticks * times / enters
    }

    /// Notes played per notes' worth of time, e.g. (3, 2) for a triplet. (1, 1) when none.
    public var tupletRatio: (enters: Int, times: Int) {
        switch tuplet {
        case 3: (3, 2)
        case 5: (5, 4)
        case 6: (6, 4)
        case 7: (7, 4)
        case 9: (9, 8)
        case 10: (10, 8)
        case 11: (11, 8)
        case 12: (12, 8)
        case 13: (13, 8)
        default: (1, 1)
        }
    }
}
