/// The 19 signs and instructions a song can have once each, in the order GP5 stores them.
public enum SongDirection: Int, CaseIterable, Sendable {
    case coda, doubleCoda, segno, segnoSegno, fine
    case daCapo, daCapoAlCoda, daCapoAlDoubleCoda, daCapoAlFine
    case dalSegno, dalSegnoAlCoda, dalSegnoAlDoubleCoda, dalSegnoAlFine
    case dalSegnoSegno, dalSegnoSegnoAlCoda, dalSegnoSegnoAlDoubleCoda, dalSegnoSegnoAlFine
    case toCoda, toDoubleCoda

    /// As printed in music: "D.S. al Coda".
    public var title: String {
        [
            "Coda", "Double Coda", "Segno", "Segno Segno", "Fine", "D.C.", "D.C. al Coda",
            "D.C. al Double Coda", "D.C. al Fine", "D.S.", "D.S. al Coda", "D.S. al Double Coda",
            "D.S. al Fine", "D.S.S.", "D.S.S. al Coda", "D.S.S. al Double Coda",
            "D.S.S. al Fine", "To Coda", "To Double Coda",
        ][rawValue]
    }
}

/// Everything the bar panel shows about one bar (S3.5). All of it applies to every track.
public struct BarSettings: Equatable, Sendable {
    /// 0-based.
    public var bar: Int
    public var barCount: Int
    public var trackCount: Int
    /// The section that starts here, as shown above the tab; nil when none does.
    public var sectionName: String?
    public var beatsPerBar: Int
    public var beatUnit: Int
    public var timeSignatureChangesHere: Bool
    /// Sharps (positive) or flats (negative).
    public var keySharps: Int
    public var keyIsMinor: Bool
    public var keyChangesHere: Bool
    /// Crotchets a minute at the bar's start.
    public var tempo: Int
    public var tempoChangesHere: Bool
    public var feel: Feel
    public var feelChangesHere: Bool
    public var repeatStarts: Bool
    /// How often the passage is played when a repeat ends here.
    public var repeatTimes: Int?
    /// 1 = 1st ending, 2 = 2nd…
    public var endings: Set<Int>
    public var directions: [SongDirection]
    public var hasDoubleBar: Bool
}
