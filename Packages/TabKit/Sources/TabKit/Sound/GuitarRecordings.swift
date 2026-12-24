import Foundation

/// The recordings the guitar is played with: single notes, and the hand hitting it.
public struct GuitarRecordings: Sendable {
    struct Recording: Sendable {
        /// The MIDI note it sounds, exactly; 0 for a hit.
        var pitch = 0.0
        var samples: [Float]
        /// How loud it is.
        var level: Double
    }

    public struct Failure: Error, Equatable {
        /// The file that is missing or can't be read.
        public var file: String
    }

    var sampleRate: Double
    var notes: [Recording]
    /// Several takes of each.
    var hits: [PlaybackPerformance.Hit.Kind: [Recording]]

    init(sampleRate: Double, notes: [Recording], hits: [PlaybackPerformance.Hit.Kind: [Recording]])
    {
        self.sampleRate = sampleRate
        self.notes = notes
        self.hits = hits
    }

    init(sampleRate: Double, notes: [Recording], thumps: [Recording], slaps: [Recording]) {
        self.init(sampleRate: sampleRate, notes: notes, hits: [.thump: thumps, .slap: slaps])
    }

    /// Reads them from the project's `SoundBanks` folder or the app's copy. All files are checked
    /// before the slow work begins.
    public init(folder: URL) throws(Failure) {
        let rate = Self.sampleRate
        func read(_ name: String) throws(Failure) -> WaveFile {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
                let file = WaveFile(Array(data)), file.sampleRate == rate
            else { throw Failure(file: name) }
            return file
        }
        var files: [WaveFile] = []
        for note in Self.martin {
            files.append(try read("Martin-HD28/MartinGM2_\(note.file)_1.wav"))
        }
        var hits: [PlaybackPerformance.Hit.Kind: [WaveFile]] = [:]
        for kind in PlaybackPerformance.Hit.Kind.allCases {
            let name = kind == .nailSnare ? "nail-snare" : "\(kind)"
            for take in 1...4 {
                hits[kind, default: []].append(try read("My-guitar-hits/\(name)\(take).wav"))
            }
        }
        var notes: [Recording] = []
        for (note, file) in zip(Self.martin, files) {
            let samples = Self.lasting(file, hold: note.hold, decay: note.decay)
            notes.append(
                Recording(
                    pitch: Double(note.key) - Double(note.centsFlat) / 100, samples: samples,
                    level: Self.level(samples[...])))
        }
        self.init(
            sampleRate: rate, notes: notes,
            hits: hits.mapValues { files in
                files.map { Recording(samples: $0.samples, level: Self.loudest($0.samples)) }
            })
    }

    private static let sampleRate = 44_100.0
    /// As long as a note can ring.
    private static let longest = 10.0

    /// A Martin HD-28 by Jeff Learman (CC0). `hold` and `decay` (seconds) are the author's: how
    /// long the recording lasts before its loop, which then dies away by 80 dB. How flat the
    /// guitar was tuned was measured for each note (S5.0b).
    private static let martin:
        [(file: String, key: Int, centsFlat: Int, hold: Double, decay: Double)] =
            [
                ("040__E2", 40, 13, 4.423, 22), ("043__G2", 43, 6, 1.981, 21),
                ("046_Bb2", 46, 8, 4.304, 20), ("049_Db3", 49, 10, 2.552, 19),
                ("052__E3", 52, 10, 3.548, 18), ("055__G3", 55, 8, 2.251, 17),
                ("058_Bb3", 58, 12, 3.268, 16), ("061_Db4", 61, 11, 2.723, 15),
                ("064__E4", 64, 15, 1.901, 14), ("068_Ab4", 68, 11, 1.653, 13),
                ("071__B4", 71, 12, 1.199, 12), ("074__D5", 74, 14, 0.885, 11),
                ("077__F5", 77, 12, 1.484, 10), ("080_Ab5", 80, 14, 1.114, 9),
                ("083__B5", 83, 15, 0.665, 8),
            ]

    /// The recording with its loop repeated while it dies away, starting at the pluck.
    private static func lasting(_ file: WaveFile, hold: Double, decay: Double) -> [Float] {
        var samples = file.samples
        let count = Int(longest * file.sampleRate)
        if let loop = file.loop {
            samples = Array(samples[..<loop.upperBound])
            let part = Array(samples[loop])
            samples.reserveCapacity(count + part.count)
            while samples.count < count { samples += part }
        }
        samples = Array(samples.prefix(count))
        let perSample = Float(pow(10, -80 / decay / 20 / file.sampleRate))
        var gain: Float = 1
        for index in samples.indices.dropFirst(Int(hold * file.sampleRate)) {
            gain *= perSample
            samples[index] *= gain
        }
        let fade = min(samples.count, Int(0.5 * file.sampleRate))
        for index in 0..<fade { samples[samples.count - 1 - index] *= Float(index) / Float(fade) }
        let peak = samples.reduce(0) { max($0, abs($1)) }
        let attack = samples.firstIndex { abs($0) > 0.08 * peak } ?? 0
        return Array(samples[max(0, attack - 60)...])
    }

    /// Over the first third of a second.
    static func level(_ samples: ArraySlice<Float>) -> Double {
        let part = samples.prefix(Int(sampleRate / 3))
        guard !part.isEmpty else { return 1e-9 }
        let sum = part.reduce(0) { $0 + Double($1) * Double($1) }
        return (sum / Double(part.count)).squareRoot() + 1e-9
    }

    /// Of a hit's loudest 60 ms, without the rumble that small speakers can't play.
    private static func loudest(_ samples: [Float]) -> Double {
        var filter = LowPass(cutoff: 120, sampleRate: sampleRate)
        let heard = samples.map { sample -> Double in
            let rest = Double(sample - filter.next(sample))
            return rest * rest
        }
        let window = Int(0.06 * sampleRate)
        var sum = heard.prefix(window).reduce(0, +)
        var most = sum
        for index in heard.indices.dropFirst(window) {
            sum += heard[index] - heard[index - window]
            most = max(most, sum)
        }
        return (most / Double(window)).squareRoot() + 1e-9
    }
}

/// Dulls a sound: what is above `cutoff` gets quieter, 12 dB an octave.
struct LowPass {
    private var b0: Float
    private var b1: Float
    private var a1: Float
    private var a2: Float
    private var z1: Float = 0
    private var z2: Float = 0

    init(cutoff: Double, sampleRate: Double) {
        let w = tan(.pi * min(cutoff, sampleRate * 0.45) / sampleRate)
        let n = 1 / (1 + 2.0.squareRoot() * w + w * w)
        b0 = Float(w * w * n)
        b1 = 2 * b0
        a1 = Float(2 * (w * w - 1) * n)
        a2 = Float((1 - 2.0.squareRoot() * w + w * w) * n)
    }

    @inline(__always) mutating func next(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b0 * x - a2 * y
        return y
    }
}
