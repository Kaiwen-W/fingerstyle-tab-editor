/// Which bars don't add up to their time signature, voice by voice (S3.4). A voice with nothing
/// in it is fine. Lengths are counted exactly: seven semiquavers in the time of four don't come
/// to whole ticks, but they do fill their beat.
public struct BarCheck: Equatable, Sendable {
    public struct Problem: Equatable, Sendable {
        /// 0-based.
        public var bar: Int
        /// 0 = voice 1, 1 = voice 2.
        public var voice: Int
        public var isTooLong: Bool
        /// "½", "1", "1½", in beats of the time signature.
        public var amount: String
        /// "½ beat too long", "1 beat missing".
        public var text: String
        /// "+½", "−1".
        public var badge: String
    }

    /// How one voice fills its bar, for the beat ruler. Everything is in beats.
    public struct Fill: Equatable, Sendable {
        public struct Piece: Equatable, Sendable {
            /// Index into the voice's stored beats.
            public var beat: Int
            public var start: Double
            public var length: Double
            public var isRest: Bool
        }

        public var pieces: [Piece]
        public var beatsInBar: Int
        public var total: Double
        public var problem: Problem?
    }

    /// By bar (0-based), voice 1 first. Bars that add up aren't listed.
    public private(set) var problems: [Int: [Problem]] = [:]

    public init(song: Song, track: Int) {
        guard song.tracks.indices.contains(track) else { return }
        let measures = song.tracks[track].measures
        for bar in 0..<min(song.measureHeaders.count, measures.count) {
            let signature = song.timeSignature(ofBar: bar)
            let found = measures[bar].voices.indices.compactMap { voice in
                Self.problem(
                    measures[bar].voices[voice].beats, signature: signature, bar: bar,
                    voice: voice)
            }
            if !found.isEmpty { problems[bar] = found }
        }
    }

    /// Nil when the voice has nothing in the bar.
    public static func fill(song: Song, track: Int, bar: Int, voice: Int) -> Fill? {
        guard song.tracks.indices.contains(track), song.measureHeaders.indices.contains(bar),
            song.tracks[track].measures.indices.contains(bar),
            song.tracks[track].measures[bar].voices.indices.contains(voice)
        else { return nil }
        let beats = song.tracks[track].measures[bar].voices[voice].beats
        let signature = song.timeSignature(ofBar: bar)
        let unit = Double(beatUnits(signature))
        var start = 0
        var pieces: [Fill.Piece] = []
        for (index, beat) in beats.enumerated() where beat.status != 0 {
            let length = units(beat)
            pieces.append(
                .init(
                    beat: index, start: Double(start) / unit, length: Double(length) / unit,
                    isRest: beat.status == 2))
            start += length
        }
        guard !pieces.isEmpty else { return nil }
        return Fill(
            pieces: pieces, beatsInBar: max(1, Int(signature.numerator)),
            total: Double(start) / unit,
            problem: problem(beats, signature: signature, bar: bar, voice: voice))
    }

    /// What to say after saving a song with bars that are too long, in any track; nil when there
    /// are none. MuseScore refuses such a file, however small the excess.
    public static func tooLongWarning(for song: Song) -> String? {
        let byTrack = song.tracks.indices.map { track in
            BarCheck(song: song, track: track).problems.filter {
                $0.value.contains(where: \.isTooLong)
            }
            .keys.map { $0 + 1 }
        }
        let bars = Set(byTrack.joined()).sorted()
        guard let first = bars.first else { return nil }
        let tracks = byTrack.indices.filter { !byTrack[$0].isEmpty }
        let subject: String
        switch bars.count {
        case 1 where tracks.count > 1:
            subject = "Bar \(first) is too long in \(tracks.count) tracks"
        case 1:
            let name = song.tracks.count > 1 ? " of \(song.tracks[tracks[0]].name)" : ""
            subject = "Bar \(first)\(name) is too long"
        case 2, 3:
            let others = bars.dropLast().map(String.init).joined(separator: ", ")
            subject = "Bars \(others) and \(bars[bars.count - 1]) are too long"
        default:
            subject = "\(bars.count) bars are too long, starting with bar \(first)"
        }
        return subject + ", so MuseScore won't open this file."
    }

    // MARK: Counting

    /// Parts per tick, divisible by every tuplet size (3, 5, 6, 7, 9–13).
    private static let parts = 180_180

    private static func units(_ beat: Beat) -> Int {
        var plain = beat
        plain.tuplet = nil
        let (enters, times) = beat.tupletRatio
        return plain.ticks * parts / enters * times
    }

    private static func beatUnits(_ signature: TimeSignature) -> Int {
        3840 / max(1, Int(signature.denominator)) * parts
    }

    private static func problem(
        _ beats: [Beat], signature: TimeSignature, bar: Int, voice: Int
    ) -> Problem? {
        guard beats.contains(where: { $0.status != 0 }) else { return nil }
        let unit = beatUnits(signature)
        let difference = beats.reduce(0) { $0 + units($1) } - unit * Int(signature.numerator)
        guard difference != 0 else { return nil }
        let size = abs(difference)
        let amount = Self.amount(size, of: unit)
        let isTooLong = difference > 0
        return Problem(
            bar: bar, voice: voice, isTooLong: isTooLong, amount: amount,
            text: amount + (size > unit ? " beats" : " beat")
                + (isTooLong ? " too long" : " missing"),
            badge: (isTooLong ? "+" : "−") + amount)
    }

    /// `size` as a number of `unit`s: "2", "1½", "3/16", "1 3/16".
    private static func amount(_ size: Int, of unit: Int) -> String {
        let whole = size / unit
        let rest = size % unit
        guard rest > 0 else { return "\(whole)" }
        var (a, b) = (unit, rest)
        while b > 0 { (a, b) = (b, a % b) }
        let fraction = "\(rest / a)/\(unit / a)"
        let sign = signs[fraction]
        guard whole > 0 else { return sign ?? fraction }
        return sign.map { "\(whole)\($0)" } ?? "\(whole) \(fraction)"
    }

    private static let signs = [
        "1/2": "½", "1/4": "¼", "3/4": "¾", "1/3": "⅓", "2/3": "⅔", "1/8": "⅛", "3/8": "⅜",
        "5/8": "⅝", "7/8": "⅞", "1/6": "⅙", "5/6": "⅚",
    ]
}
