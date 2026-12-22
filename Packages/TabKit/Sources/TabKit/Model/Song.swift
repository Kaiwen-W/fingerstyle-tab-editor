/// A whole GP5 song. Mirrors the file: optional fields are nil when the file doesn't store them,
/// and filler bytes are kept so saving writes back exactly what was read.
public struct Song: Equatable, Sendable {
    public var header: SongHeader
    public var measureHeaders: [MeasureHeader]
    public var tracks: [Track]
    /// Filler after the track list: 2 bytes in 5.00 files, 1 in 5.10.
    public var trackListTrailer: [UInt8]
    /// Anything stored after the last bar; kept as read.
    public var trailingBytes: [UInt8] = []

    /// The time signature in effect in a bar (0-based index). Bars that don't store one
    /// carry over the previous bar's.
    public func timeSignature(ofBar index: Int) -> TimeSignature {
        let upToBar = measureHeaders.prefix(index + 1)
        return TimeSignature(
            numerator: upToBar.last { $0.numerator != nil }?.numerator ?? 4,
            denominator: upToBar.last { $0.denominator != nil }?.denominator ?? 4
        )
    }
}

public struct TimeSignature: Equatable, Sendable {
    public var numerator: Int8
    public var denominator: Int8

    var beatTicks: Int { 3840 / max(1, Int(denominator)) }
    /// A whole bar.
    var ticks: Int { Int(numerator) * beatTicks }
}

/// Bar-level settings shared by all tracks. Each optional is present only when the file stores it
/// (one flag bit each); absent values carry over from the previous bar.
public struct MeasureHeader: Equatable, Sendable {
    /// Filler byte stored before every bar header except the first.
    public var blankBefore: UInt8 = 0
    public var numerator: Int8?
    public var denominator: Int8?
    public var isRepeatOpen = false
    /// Stored repeat count (as in the file).
    public var repeatClose: Int8?
    public var marker: Marker?
    public var keyChange: KeyChange?
    /// Alternate endings as a bitmask: ending 1 = 1, ending 2 = 2, endings 1 and 3 = 5, …
    public var repeatAlternative: UInt8?
    public var hasDoubleBar = false
    /// 4 beaming groups, stored only when the bar stores a time signature.
    public var beams: [UInt8] = []
    /// Filler byte stored only when the bar has no alternate ending.
    public var blankAfter: UInt8 = 0
    /// 0 none, 1 eighth-note triplet feel, 2 sixteenth-note triplet feel.
    public var tripletFeel: UInt8 = 0
}

public struct Marker: Equatable, Sendable {
    public var title: String
    public var color: Color
}

public struct Color: Equatable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    /// Filler byte after the colour.
    public var spare: UInt8 = 0
}

public struct KeyChange: Equatable, Sendable {
    /// Number of sharps (positive) or flats (negative).
    public var root: Int8
    /// 0 major, 1 minor.
    public var type: Int8
}

public struct Track: Equatable, Sendable {
    /// Filler byte stored before track 1, and before every track in 5.00 files.
    public var blankBefore: UInt8 = 0
    /// Percussion 0x01, 12-string 0x02, banjo 0x04, visible 0x08, solo 0x10, mute 0x20,
    /// RSE 0x40, show tuning 0x80.
    public var flags: UInt8
    /// At most 40 bytes.
    public var name: String
    public var stringCount: Int32
    /// 7 slots as MIDI notes, highest string first; the first `stringCount` are used.
    public var tuning: [Int32]
    public var port: Int32
    /// 1-based MIDI channel, as stored.
    public var channel: Int32
    public var effectChannel: Int32
    public var fretCount: Int32
    public var capo: Int32
    public var color: Color
    public var settingsFlags: Int16
    public var autoAccentuation: UInt8
    public var bank: UInt8
    public var humanize: UInt8
    public var clefTranspose: Int32
    public var clefTransposeSecondary: Int32
    public var unknown: Int32
    /// 12 bytes Guitar Pro stores but nobody has decoded.
    public var reserved: [UInt8]
    public var rse: TrackRSE
    /// One per bar header.
    public var measures: [Measure] = []

    /// Open-string pitches (MIDI notes), lowest string first.
    public var openStrings: [Int32] {
        Array(tuning.prefix(max(0, min(Int(stringCount), tuning.count))).reversed())
    }
}

/// Guitar Pro 5's audio-engine settings for a track: kept, not used.
public struct TrackRSE: Equatable, Sendable {
    public var instrument: Int32
    public var unknown: Int32
    public var soundBank: Int32
    /// Stored as 2 bytes (plus a filler byte) in 5.00 files, 4 bytes in 5.10.
    public var effectNumber: Int32
    public var blank: UInt8 = 0
    /// 5.10 only: 3 bands then the gain.
    public var equalizer: [Int8] = []
    /// 5.10 only.
    public var effect = ""
    public var effectCategory = ""
}
