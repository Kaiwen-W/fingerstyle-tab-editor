/// The two GP5 versions the app reads and writes.
public enum GP5Version: String, Equatable, Sendable {
    case v500 = "FICHIER GUITAR PRO v5.00"
    case v510 = "FICHIER GUITAR PRO v5.10"
}

/// Song-wide settings stored before the bars. Mirrors the file field by field, including fields
/// the app doesn't use, so saving writes back exactly what was read.
public struct SongHeader: Equatable, Sendable {
    public var version: GP5Version
    public var title: String
    public var subtitle: String
    public var artist: String
    public var album: String
    public var words: String
    public var music: String
    public var copyright: String
    public var tab: String
    public var instructions: String
    public var notice: [String]
    public var lyrics: Lyrics
    /// Stored only in 5.10 files.
    public var rseMaster: RSEMasterEffect
    public var pageSetup: PageSetup
    public var tempoName: String
    public var tempo: Int32
    /// Stored only in 5.10 files.
    public var hideTempo: Bool
    /// Number of sharps (positive) or flats (negative).
    public var key: Int8
    public var octave: Int32
    /// Always 64: 4 MIDI ports × 16 channels.
    public var midiChannels: [MidiChannel]
    /// 19 bar numbers (1-based, -1 = unused) for Coda, Double Coda, Segno, Segno Segno, Fine,
    /// then Da Capo … Da Double Coda, in file order.
    public var directions: [Int16]
    public var masterReverb: Int32
}

public struct Lyrics: Equatable, Sendable {
    public var trackChoice: Int32
    /// Always 5 lines.
    public var lines: [LyricLine]
}

public struct LyricLine: Equatable, Sendable {
    public var startingMeasure: Int32
    public var text: String
}

public struct RSEMasterEffect: Equatable, Sendable {
    public var volume: Int32 = 100
    public var reserved: Int32 = 0
    /// 10 bands then the gain, each stored as a signed byte.
    public var equalizer: [Int8] = Array(repeating: 0, count: 11)
}

public struct PageSetup: Equatable, Sendable {
    public var width: Int32
    public var height: Int32
    public var marginLeft: Int32
    public var marginRight: Int32
    public var marginTop: Int32
    public var marginBottom: Int32
    /// Percent.
    public var scoreSizeProportion: Int32
    public var headerAndFooter: Int16
    public var title: String
    public var subtitle: String
    public var artist: String
    public var album: String
    public var words: String
    public var music: String
    public var wordsAndMusic: String
    public var copyrightLine1: String
    public var copyrightLine2: String
    public var pageNumber: String
}

public struct MidiChannel: Equatable, Sendable {
    public var instrument: Int32
    public var volume: Int8
    public var balance: Int8
    public var chorus: Int8
    public var reverb: Int8
    public var phaser: Int8
    public var tremolo: Int8
    /// Two bytes kept from Guitar Pro 3; not interpreted, written back as read.
    public var spare: [UInt8]
}
