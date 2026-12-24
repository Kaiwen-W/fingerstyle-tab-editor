import Foundation

/// Everything the mixer needs to know to play one sound, worked out before it starts.
struct SoundCue {
    /// Seconds from the start of the song.
    var start = 0.0
    var stop = 0.0
    /// The hand's few milliseconds, the same at any tempo: how much later it starts, and stops.
    var late = 0.0
    var stopsLate = 0.0
    /// Among the mixer's recordings: notes, then the takes of each kind of hit.
    var recording = 0
    /// Where in the recording it starts (after the pluck, for a joined note).
    var offset = 0.0
    /// How many of the recording's samples pass for each one played.
    var speed = 1.0
    var left: Float = 0
    var right: Float = 0
    var cutoff = 20_000.0
    /// Seconds to fade in, to die away by itself (0 = as recorded), and to stop.
    var attack = 0.0005
    var decay = 0.0
    var release = 0.055
    /// A harmonic keeps every n-th overtone of a string that swings in `period` samples.
    var overtone = 1
    var period = 0.0
    /// The snap of a popped string.
    var snap: Float = 0
    /// Its points among all the cues' points.
    var bend = 0..<0
    var vibrato: PlaybackPerformance.Vibrato?
}

/// The cues of a performance, in the order they start. The hands' small unevenness is made up
/// here, always the same for the same song, so nothing is left to chance while it plays. The numbers are those of the version approved by ear (S5.0b, S5.3).
struct SoundCues {
    private(set) var cues: [SoundCue] = []
    private(set) var points: [PlaybackPerformance.PitchPoint] = []

    init(
        _ performance: PlaybackPerformance, with recordings: GuitarRecordings, sampleRate: Double
    ) {
        let step = recordings.sampleRate / sampleRate
        var takes: [Int: Int] = [:]
        for (index, sound) in performance.sounds.enumerated() {
            let take = takes[sound.string, default: 0]
            takes[sound.string] = take + 1
            var chance = Chance(seed: UInt64(index))
            guard
                var cue = Self.cue(
                    sound, take: take, recordings, step: step, chance: &chance)
            else { continue }
            if !sound.bend.isEmpty {
                cue.bend = points.count..<(points.count + sound.bend.count)
                points += sound.bend
            }
            cues.append(cue)
        }
        addHits(of: performance, recordings, step: step)
        cues.sort { $0.start < $1.start }
    }

    /// Everything is this late, so that a note can also come a little early.
    private static let lead = 0.004
    private static let volume = 0.8

    private static func cue(
        _ sound: PlaybackPerformance.Sound, take: Int, _ recordings: GuitarRecordings,
        step: Double, chance: inout Chance
    ) -> SoundCue? {
        // A harmonic is taken from its string's own note.
        let base = sound.pitch - 12 * log2(Double(sound.overtone))
        // Neighbouring recordings take turns, so a repeated note isn't the same twice.
        let nearest = recordings.notes.indices.sorted {
            abs(recordings.notes[$0].pitch - base) < abs(recordings.notes[$1].pitch - base)
        }
        guard let first = nearest.first else { return nil }
        let near = nearest.prefix(2).filter { abs(recordings.notes[$0].pitch - base) <= 3 }
        let choice = near.isEmpty ? first : near[take % near.count]
        let recording = recordings.notes[choice]

        let velocity = Double(sound.velocity)
        var cue = SoundCue(start: sound.start, stop: sound.stop, recording: choice)
        (cue.late, cue.stopsLate) = (lead, lead)
        cue.speed = step * pow(2, (base - recording.pitch + chance.next() * 0.018) / 12)
        cue.cutoff = 900 + pow(velocity / 95, 2) * 11_000
        cue.release = sound.isCutOff ? 0.012 : 0.055
        cue.vibrato = sound.vibrato
        var gain = 0.095 * pow(velocity / 79, 1.3)
        switch sound.tone {
        case .normal: gain /= recording.level
        case .harmonic:
            cue.overtone = sound.overtone
            cue.period =
                recordings.sampleRate / (440 * pow(2, (recording.pitch - 69) / 12))
            gain *= 0.8 / level(of: recording, overtone: cue.overtone, period: cue.period)
        case .palmMuted:
            cue.cutoff = min(cue.cutoff, 1500)
            cue.decay = 0.16
            gain *= 1.5 / recording.level
        case .dead:
            cue.cutoff = min(cue.cutoff, 2600)
            cue.decay = 0.022
            gain *= 2 / recording.level
        }
        switch sound.attack {
        case .plucked: break
        case .joined:
            (cue.offset, cue.attack) = (0.07 * recordings.sampleRate, 0.012)
            gain *= 0.8
        case .tapped:
            (cue.offset, cue.attack) = (0.02 * recordings.sampleRate, 0.004)
            cue.cutoff = min(cue.cutoff, 3500)
            gain *= 0.8
        case .popped:
            cue.snap = 2.2
            gain *= 1.15
        }
        if sound.attack != .joined {
            cue.late += max(-lead, min(lead, chance.next() * 0.003))
            gain *= pow(10, chance.next() * 0.7 / 20)
        }
        // The strings are spread a little from right to left.
        let place = 0.5 - (Double(sound.string) - 3.5) * 0.035
        cue.left = Float(volume * gain * cos(place * .pi / 2) * 1.41)
        cue.right = Float(volume * gain * sin(place * .pi / 2) * 1.41)
        return cue
    }

    private static func level(
        of recording: GuitarRecordings.Recording, overtone: Int, period: Double
    ) -> Double {
        let count = min(recording.samples.count, 14_700)
        let heard = recording.samples.withUnsafeBufferPointer { samples -> [Float] in
            guard let base = samples.baseAddress else { return [] }
            // One less: a place between two samples needs the one after it.
            return (0..<max(0, count - 1)).map { place in
                SoundCue.harmonic(base, at: Double(place), overtone: overtone, period: period)
            }
        }
        return GuitarRecordings.level(heard[...])
    }

    private mutating func addHits(
        of performance: PlaybackPerformance, _ recordings: GuitarRecordings, step: Double
    ) {
        var last: [PlaybackPerformance.Hit.Kind: Int] = [:]
        var first: [PlaybackPerformance.Hit.Kind: Int] = [:]
        var count = recordings.notes.count
        for kind in PlaybackPerformance.Hit.Kind.allCases {
            first[kind] = count
            count += recordings.hits[kind]?.count ?? 0
        }
        for (index, hit) in performance.hits.enumerated() {
            guard let takes = recordings.hits[hit.kind], !takes.isEmpty else { continue }
            var chance = Chance(seed: UInt64(index) + 1 << 32)
            // Never the same take twice running.
            let previous = last[hit.kind]
            let free = takes.indices.filter { $0 != previous || takes.count == 1 }
            let take = free[Int(chance.bits() % UInt64(free.count))]
            last[hit.kind] = take
            var cue = SoundCue(start: hit.start, stop: .infinity)
            cue.recording = (first[hit.kind] ?? 0) + take
            cue.speed = step * pow(2, chance.next() * 0.12 / 12)
            let gain =
                Self.volume * 0.16 * (hit.kind == .slap ? 0.95 : 1) / takes[take].level
                * pow(Double(hit.velocity) / 95, 1.3) * pow(10, chance.next() * 0.8 / 20)
            (cue.left, cue.right) = (Float(gain), Float(gain))
            cues.append(cue)
        }
    }
}

/// The metronome's two clicks: short and dry, like a wood block, the first beat's higher.
enum ClickSound {
    static func samples(isFirst: Bool, sampleRate: Double) -> [Float] {
        let pitch = isFirst ? 1760.0 : 1175.0
        return (0..<Int(0.06 * sampleRate)).map { index in
            let time = Double(index) / sampleRate
            return Float(sin(2 * .pi * pitch * time) * exp(-time / 0.011))
        }
    }

    static func cue(_ click: PlaybackEvents.Click, first: Int, step: Double) -> SoundCue {
        var cue = SoundCue(start: click.start, stop: .infinity)
        cue.recording = click.isFirst ? first : first + 1
        cue.speed = step
        (cue.left, cue.right) = click.isFirst ? (0.3, 0.3) : (0.24, 0.24)
        return cue
    }
}

extension SoundCue {
    /// Touching a string at 1/n of its length leaves every n-th overtone: the same as adding up
    /// the string's sound at n moments spread evenly over one swing.
    @inline(__always) static func harmonic(
        _ samples: UnsafePointer<Float>, at place: Double, overtone: Int, period: Double
    ) -> Float {
        var sum: Float = 0
        for turn in 0..<overtone {
            let at = place - Double(turn) * period / Double(overtone)
            guard at >= 0 else { break }
            let index = Int(at)
            let share = Float(at - Double(index))
            sum += samples[index] * (1 - share) + samples[index + 1] * share
        }
        return sum / Float(overtone)
    }
}

/// Repeatable chance: the same seed gives the same numbers.
struct Chance {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func bits() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Mostly between -1 and 1, near 0 most often (a bell curve), never beyond 2.5.
    mutating func next() -> Double {
        let (a, b) = (Double(bits() >> 11) / 0x1p53, Double(bits() >> 11) / 0x1p53)
        let value = (-2 * log(max(a, 1e-12))).squareRoot() * cos(2 * .pi * b)
        return max(-2.5, min(2.5, value))
    }
}
