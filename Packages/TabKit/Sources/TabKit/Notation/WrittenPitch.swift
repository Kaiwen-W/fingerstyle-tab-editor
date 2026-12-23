/// A note's name and height on the staff: a letter, an octave, and how far a sign moves it.
public struct WrittenPitch: Equatable, Sendable {
    /// 0 = C … 6 = B.
    public var letter: Int
    /// Middle C starts octave 4.
    public var octave: Int
    /// 1 sharp, -1 flat, 0 natural.
    public var alteration: Int

    public init(letter: Int, octave: Int, alteration: Int) {
        self.letter = letter
        self.octave = octave
        self.alteration = alteration
    }

    /// The MIDI note `midi` written on `letter`.
    init(_ midi: Int, letter: Int, alteration: Int) {
        // C♭5 sounds in the octave below its name, B♯4 in the one above.
        let natural = midi - alteration
        self.init(
            letter: letter, octave: (natural - Self.semitones[letter]) / 12 - 1,
            alteration: alteration)
    }

    /// Semitones above C, by letter.
    static let semitones = [0, 2, 4, 5, 7, 9, 11]

    /// Lines and spaces above the treble staff's bottom line, which is E4 as written.
    public var place: Int { letter + 7 * octave - 30 }

    /// "G♯4".
    public var name: String {
        let sign =
            switch alteration {
            case 1: "♯"
            case -1: "♭"
            default: ""
            }
        return "\(["C", "D", "E", "F", "G", "A", "B"][letter])\(sign)\(octave)"
    }
}

/// A key signature.
public struct StaffKey: Equatable, Sendable {
    /// Sharps, or flats when negative: -7…7.
    public var sharps: Int
    public var isMinor: Bool

    public init(sharps: Int, isMinor: Bool = false) {
        self.sharps = min(max(sharps, -7), 7)
        self.isMinor = isMinor
    }

    /// F C G D A E B, the order sharps are added; flats go backwards.
    private static let sharpOrder = [3, 0, 4, 1, 5, 2, 6]

    /// Where its signs go on the staff, in the order they are written.
    public var places: [Int] {
        sharps >= 0
            ? Array([8, 5, 9, 6, 3, 7, 4].prefix(sharps))
            : Array([4, 7, 3, 6, 2, 5, 1].prefix(-sharps))
    }

    /// What the key does to a letter.
    public func alteration(ofLetter letter: Int) -> Int {
        if sharps > 0 { return Self.sharpOrder.prefix(sharps).contains(letter) ? 1 : 0 }
        return Self.sharpOrder.suffix(-sharps).contains(letter) ? -1 : 0
    }

    /// The usual name of a MIDI note in this key. Outside the key, a note with a plain letter has
    /// that (E, not F♭); the others are the flat 2nd, 3rd, 6th and 7th and the sharp 4th in a
    /// major key, and a minor key's raised 3rd, 6th and 7th.
    public func usualPitch(_ midi: Int) -> WrittenPitch {
        // Names in a row of fifths (… B♭ F C G D …, C = 0): twelve in a row are all twelve notes,
        // and these start five fifths below the keynote.
        let first = sharps + (isMinor ? 3 : 0) - 5
        let note = (midi % 12 + 12) % 12
        let fifths = (first..<(first + 12)).first { (($0 * 7) % 12 + 12) % 12 == note } ?? 0
        let letter = ((fifths * 4) % 7 + 7) % 7
        let alteration = Int((Double(fifths + 1) / 7).rounded(.down))
        if alteration != self.alteration(ofLetter: letter),
            let plain = WrittenPitch.semitones.firstIndex(of: note)
        {
            return WrittenPitch(midi, letter: plain, alteration: 0)
        }
        return WrittenPitch(midi, letter: letter, alteration: alteration)
    }
}
