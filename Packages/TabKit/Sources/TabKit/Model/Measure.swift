/// One track's bar: two voices. Mirrors the file; optionals are nil when not stored.
public struct Measure: Equatable, Sendable {
    /// Always 2 in GP5 (voice 1, voice 2).
    public var voices: [Voice]
    /// 0 none, 1 line break, 2 protected. Missing (nil) only at the very end of some files.
    public var lineBreak: UInt8?
}

public struct Voice: Equatable, Sendable {
    public var beats: [Beat]
}

public struct Beat: Equatable, Sendable {
    public var isDotted = false
    /// Flag bit 0x80, which nobody has decoded; kept as read.
    public var unknownFlag = false
    /// 0 empty, 1 normal, 2 rest. nil = not stored (normal).
    public var status: UInt8?
    /// Stored duration: -2 whole, -1 half, 0 quarter, 1 eighth, … 4 sixty-fourth.
    public var duration: Int8 = 0
    /// Tuplet as stored: 3 triplet, 5, 6, 7, 9–13. nil = none.
    public var tuplet: Int32?
    public var chord: Chord?
    public var text: String?
    public var effects: BeatEffects?
    public var mixTableChange: MixTableChange?
    /// Bits of the string byte for strings the track doesn't have; kept as read.
    public var unusedStringBits: UInt8 = 0
    /// In string order (string 1 = highest).
    public var notes: [Note] = []
    /// Display flags (beams, brackets, ottava).
    public var displayFlags: Int16 = 0
    /// Stored only when display flag 0x0800 is set.
    public var breakSecondary: UInt8?
    /// Its word while the song is edited; the file has it in the song's lyrics (LyricsEditing.swift).
    var word = CarriedWord()
}

public struct Note: Equatable, Sendable {
    /// 1 = highest string.
    public var string: Int
    public var isHeavyAccent = false
    public var isGhost = false
    public var isAccent = false
    /// Kind and fret are stored together.
    public var value: NoteValue?
    /// 1 ppp … 8 fff. nil = not stored.
    public var dynamic: Int8?
    public var fingering: Fingering?
    public var durationPercent: Double?
    /// Second flag byte (0x02 = swap accidentals); kept as read.
    public var flags2: UInt8 = 0
    public var effects: NoteEffects?
}

public struct NoteValue: Equatable, Sendable {
    /// 1 normal, 2 tie, 3 dead.
    public var kind: UInt8
    /// For a tie, the stored fret is not used: a tie continues the previous note on its string.
    public var fret: Int8
}

public struct Fingering: Equatable, Sendable {
    /// -1 none, 0 thumb, 1 index, 2 middle, 3 ring, 4 little.
    public var left: Int8
    public var right: Int8
}

/// Note techniques. `flags1`/`flags2` hold the on/off technique bits (and any unknown bits) as
/// read; the bits that say "data follows" are not stored here: they follow from the optionals.
public struct NoteEffects: Equatable, Sendable {
    /// Bend 0x01, grace 0x10.
    static let dataBits1: UInt8 = 0x11
    /// Tremolo picking 0x04, slide 0x08, harmonic 0x10, trill 0x20.
    static let dataBits2: UInt8 = 0x3C

    public var flags1: UInt8 = 0
    public var flags2: UInt8 = 0
    public var bend: Bend?
    public var grace: Grace?
    public var tremoloPicking: Int8?
    /// Bitmask: shift 0x01, legato 0x02, out down 0x04, out up 0x08, in from below 0x10, in from above 0x20.
    public var slide: UInt8?
    public var harmonic: Harmonic?
    public var trill: Trill?

    public var isHammer: Bool { flags1 & 0x02 != 0 }
    public var isLetRing: Bool { flags1 & 0x08 != 0 }
    public var isStaccato: Bool { flags2 & 0x01 != 0 }
    public var isPalmMute: Bool { flags2 & 0x02 != 0 }
    public var isVibrato: Bool { flags2 & 0x40 != 0 }
}

public struct Bend: Equatable, Sendable {
    public var type: Int8
    public var value: Int32
    public var points: [BendPoint]
}

public struct BendPoint: Equatable, Sendable {
    /// 0–60 across the note.
    public var position: Int32
    /// Pitch change as stored: 25 per quarter tone (a full tone is 100).
    public var value: Int32
    public var vibrato: Bool
}

public struct Grace: Equatable, Sendable {
    public var fret: UInt8
    public var dynamic: UInt8
    public var transition: UInt8
    public var duration: UInt8
    /// 0x01 dead, 0x02 on the beat.
    public var flags: UInt8
}

public enum Harmonic: Equatable, Sendable {
    case natural
    case artificial(semitone: UInt8, accidental: Int8, octave: UInt8)
    case tapped(fret: UInt8)
    case pinch
    case semi
}

public struct Trill: Equatable, Sendable {
    public var fret: Int8
    public var period: Int8
}

/// Beat techniques; flag bits handled as in `NoteEffects`.
public struct BeatEffects: Equatable, Sendable {
    /// Slap 0x20, stroke 0x40.
    static let dataBits1: UInt8 = 0x60
    /// Pick stroke 0x02, tremolo bar 0x04.
    static let dataBits2: UInt8 = 0x06

    public var flags1: UInt8 = 0
    public var flags2: UInt8 = 0
    /// 1 tapping, 2 slapping, 3 popping.
    public var slap: Int8?
    public var tremoloBar: Bend?
    public var stroke: Stroke?
    public var pickStroke: Int8?

    public var isVibrato: Bool { flags1 & 0x02 != 0 }
    public var isFadeIn: Bool { flags1 & 0x10 != 0 }
    public var isRasgueado: Bool { flags2 & 0x01 != 0 }
}

/// Strum speeds as stored (0 = none); in GP5 the stored "down" value means an upward strum.
public struct Stroke: Equatable, Sendable {
    public var down: Int8
    public var up: Int8
}

/// A chord on a beat: its name and, optionally, a fret diagram.
public struct Chord: Equatable, Sendable {
    public enum Format: Equatable, Sendable {
        /// Guitar Pro 3 layout: name, first fret, 6 frets when a diagram is set.
        case old(firstFret: Int32, frets: [Int32])
        case new(NewChord)
    }

    public var name: String
    public var format: Format
}

/// The Guitar Pro 4/5 chord layout, kept field by field.
public struct NewChord: Equatable, Sendable {
    public var sharp: Bool
    public var skipped: [UInt8]
    public var root: UInt8
    public var type: UInt8
    public var chordExtension: UInt8
    public var bass: Int32
    public var tonality: Int32
    public var add: Bool
    public var fifth: UInt8
    public var ninth: UInt8
    public var eleventh: UInt8
    public var firstFret: Int32
    /// 7 strings, -1 = not played.
    public var frets: [Int32]
    public var barreCount: UInt8
    public var barreFrets: [UInt8]
    public var barreStarts: [UInt8]
    public var barreEnds: [UInt8]
    public var omissions: [Bool]
    public var skippedAfterOmissions: UInt8
    public var fingerings: [Int8]
    public var show: Bool
}

/// A change of instrument, volume, effects or tempo at a beat.
public struct MixTableChange: Equatable, Sendable {
    public var instrument: Int8
    public var rseInstrument: RSEInstrument
    /// 5.00 only.
    public var blank: UInt8 = 0
    /// Volume, balance, chorus, reverb, phaser, tremolo; -1 = unchanged.
    public var levels: [Int8]
    public var tempoName: String
    /// -1 = unchanged.
    public var tempo: Int32
    /// One per changed level (in order), then one for the tempo if it changes.
    public var transitions: [Int8]
    /// 5.10 only, and only when the tempo changes.
    public var hideTempo = false
    public var flags: UInt8
    public var wah: Int8
    /// 5.10 only.
    public var rseEffect = ""
    public var rseEffectCategory = ""
}

public struct RSEInstrument: Equatable, Sendable {
    public var instrument: Int32
    public var unknown: Int32
    public var soundBank: Int32
    /// Stored as 2 bytes plus a filler byte in 5.00 files, 4 bytes in 5.10.
    public var effectNumber: Int32
    public var blank: UInt8 = 0
}
