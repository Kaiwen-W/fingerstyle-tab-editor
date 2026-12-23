import Foundation
import Synchronization

/// Plays a performance with the recordings: mixes every string that sounds, counting the time in
/// samples. `render` is called by the audio system, on its own thread; everything else by the app.
///
/// The audio thread must never wait or ask for memory, or the sound breaks up. So all of it is set
/// aside beforehand, a new command is only picked up when that needs no waiting, and the app frees
/// a finished performance itself. (`@unchecked`: `state` belongs to the audio thread, `kept` to the
/// app; they share only the locked command and the atomic clock.)
public final class GuitarMixer: @unchecked Sendable {
    private static let voiceCount = 64
    /// Pitch and stops are followed in steps this short (0.7 ms at 48 kHz).
    private static let step = 32

    private let recordings: GuitarRecordings
    private let sampleRate: Double
    private let samples: UnsafeMutablePointer<UnsafeMutableBufferPointer<Float>>
    private let sampleCount: Int
    private let state: UnsafeMutablePointer<State>
    private let voices: UnsafeMutablePointer<Voice>
    private let command = Mutex<Command?>(nil)
    private let clock = SharedClock()
    /// Performances the audio thread may still be playing, and the start of the newest.
    private var kept: [Performance] = []
    private var newest: (number: UInt64, start: Double) = (0, 0)

    private enum Command {
        case play(Performance)
        case stop
    }

    /// The cues in plain memory, which can be read without any upkeep.
    private final class Performance: @unchecked Sendable {
        let number: UInt64
        let start: Double
        let cues: UnsafeMutableBufferPointer<SoundCue>
        let points: UnsafeMutableBufferPointer<PlaybackPerformance.PitchPoint>

        init(_ list: SoundCues, number: UInt64, start: Double) {
            (self.number, self.start) = (number, start)
            cues = .allocate(capacity: list.cues.count)
            _ = cues.initialize(from: list.cues)
            points = .allocate(capacity: list.points.count)
            _ = points.initialize(from: list.points)
        }

        deinit {
            cues.deinitialize()
            cues.deallocate()
            points.deinitialize()
            points.deallocate()
        }
    }

    private struct State {
        var performance: Unmanaged<Performance>?
        var next = 0
        /// Samples since the performance's start.
        var played = 0
    }

    private struct Voice {
        var isOn = false
        var cue = SoundCue()
        var samples = UnsafeMutableBufferPointer<Float>(start: nil, count: 0)
        var points: UnsafeMutablePointer<PlaybackPerformance.PitchPoint>?
        var place = 0.0
        /// The song's time, for its bend and vibrato.
        var time = 0.0
        /// Samples until it starts, and from then until it stops.
        var wait = 0
        var left = 0
        var filter = LowPass(cutoff: 1000, sampleRate: 48_000)
        var (fade, fadeStep): (Float, Float) = (0, 1)
        var (level, decay, release): (Float, Float, Float) = (1, 1, 1)
        /// What is above the snap's edge, dying away quickly.
        var (dull, dullStep, snap, snapDecay): (Float, Float, Float, Float) = (0, 0, 0, 1)
    }

    public init(_ recordings: GuitarRecordings, sampleRate: Double) {
        (self.recordings, self.sampleRate) = (recordings, sampleRate)
        let all = recordings.notes + recordings.thumps + recordings.slaps
        sampleCount = all.count
        samples = .allocate(capacity: max(1, all.count))
        for (index, recording) in all.enumerated() {
            let copy = UnsafeMutableBufferPointer<Float>.allocate(
                capacity: recording.samples.count)
            _ = copy.initialize(from: recording.samples)
            (samples + index).initialize(to: copy)
        }
        state = .allocate(capacity: 1)
        state.initialize(to: State())
        voices = .allocate(capacity: Self.voiceCount)
        voices.initialize(repeating: Voice(), count: Self.voiceCount)
    }

    deinit {
        for index in 0..<sampleCount { samples[index].deallocate() }
        samples.deallocate()
        state.deallocate()
        voices.deallocate()
    }

    // MARK: Called by the app

    /// Starts playing from a moment (in seconds); what was playing dies away.
    public func play(_ performance: PlaybackPerformance, from start: Double) {
        newest = (newest.number + 1, start)
        let cues = SoundCues(performance, from: start, with: recordings, sampleRate: sampleRate)
        let new = Performance(cues, number: newest.number, start: start)
        // Those before the one being played aren't used any more.
        let playing = clock.read().number
        kept.removeAll { $0.number < playing }
        kept.append(new)
        command.withLock { $0 = .play(new) }
    }

    /// Everything dies away at once.
    public func stop() {
        command.withLock { $0 = .stop }
    }

    /// Where the music is at a time of the computer's clock (in seconds), while it plays.
    public func position(at time: Double) -> Double {
        let now = clock.read()
        guard now.number == newest.number else { return newest.start }  // not started yet
        return max(newest.start, now.position + min(0.2, time - now.clock))
    }

    // MARK: Called by the audio system

    /// Fills the next part of the sound, which will be heard at `clock`.
    public func render(
        left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int,
        clock time: Double
    ) {
        left.update(repeating: 0, count: frames)
        right.update(repeating: 0, count: frames)
        takeCommand()
        if let performance = state.pointee.performance?._withUnsafeGuaranteedRef({
            ($0.number, $0.start)
        }) {
            clock.write(
                number: performance.0, clock: time,
                position: performance.1 + Double(state.pointee.played) / sampleRate)
        }
        var at = 0
        while at < frames {
            let count = min(Self.step, frames - at)
            startCues(within: count)
            for index in 0..<Self.voiceCount where voices[index].isOn {
                mix(voices + index, into: left + at, right + at, count)
            }
            at += count
        }
        for index in 0..<frames {
            left[index] = Self.limited(left[index])
            right[index] = Self.limited(right[index])
        }
    }

    /// Loud peaks are rounded off below full scale.
    @inline(__always) private static func limited(_ value: Float) -> Float {
        let size = abs(value)
        guard size > 0.7 else { return value }
        return (value < 0 ? -1 : 1) * (0.7 + 0.3 * tanhf((size - 0.7) / 0.3))
    }

    private func takeCommand() {
        // If the app is just giving one, it is there next time (10 ms later).
        let new = command.withLockIfAvailable { waiting -> Command? in
            defer { waiting = nil }
            return waiting
        }
        guard let new = new ?? nil else { return }
        let quick = Float(exp(-1 / (0.012 * sampleRate)))
        for index in 0..<Self.voiceCount where voices[index].isOn {
            // Its points go with its performance, so it keeps the pitch it has.
            let shift = shift(of: voices + index)
            voices[index].cue.speed *= pow(2, shift / 12)
            voices[index].cue.bend = 0..<0
            voices[index].cue.vibrato = nil
            if voices[index].wait > 0 { voices[index].isOn = false }
            voices[index].left = 0
            voices[index].release = min(voices[index].release, quick)
        }
        switch new {
        case .play(let performance):
            // `kept` owns it for as long as it is needed here.
            state.pointee = State(performance: .passUnretained(performance))
        case .stop:
            state.pointee.performance = nil
        }
    }

    private func startCues(within count: Int) {
        guard let performance = state.pointee.performance else { return }
        performance._withUnsafeGuaranteedRef { performance in
            while state.pointee.next < performance.cues.count {
                let cue = performance.cues[state.pointee.next]
                let wait =
                    Int(((cue.start - performance.start) * sampleRate).rounded())
                    - state.pointee.played
                guard wait < count else { break }
                state.pointee.next += 1
                start(cue, wait: max(0, wait), points: performance.points.baseAddress)
            }
        }
        state.pointee.played += count
    }

    private func start(
        _ cue: SoundCue, wait: Int, points: UnsafeMutablePointer<PlaybackPerformance.PitchPoint>?
    ) {
        // A free voice, or else the one that has almost died away.
        var chosen = 0
        for index in 0..<Self.voiceCount {
            guard voices[index].isOn else {
                chosen = index
                break
            }
            if voices[index].level < voices[chosen].level { chosen = index }
        }
        var voice = Voice()
        voice.isOn = true
        voice.cue = cue
        voice.samples = samples[cue.recording]
        voice.points = points
        voice.place = cue.offset
        voice.time = cue.start
        voice.wait = wait
        let lasts = (cue.stop - cue.start) * sampleRate
        voice.left = lasts < 1e9 ? max(0, Int(lasts)) : .max
        voice.filter = LowPass(cutoff: cue.cutoff, sampleRate: sampleRate)
        voice.fadeStep = Float(1 / (cue.attack * sampleRate))
        voice.release = Float(exp(-1 / (cue.release * sampleRate)))
        if cue.decay > 0 { voice.decay = Float(exp(-1 / (cue.decay * sampleRate))) }
        voice.snap = cue.snap
        voice.snapDecay = Float(exp(-1 / (0.05 * sampleRate)))
        voice.dullStep = Float(1 - exp(-2 * .pi * 1800 / sampleRate))
        voices[chosen] = voice
    }

    /// How far its bend and vibrato have it from its pitch, in semitones.
    private func shift(of voice: UnsafeMutablePointer<Voice>) -> Double {
        let time = voice.pointee.time
        var shift = 0.0
        let bend = voice.pointee.cue.bend
        if !bend.isEmpty, let points = voice.pointee.points {
            var after = bend.lowerBound
            while after < bend.upperBound, points[after].time <= time { after += 1 }
            if after == bend.lowerBound {
                shift = points[after].semitones
            } else if after == bend.upperBound {
                shift = points[after - 1].semitones
            } else {
                let (from, to) = (points[after - 1], points[after])
                let share = (time - from.time) / (to.time - from.time)
                shift = from.semitones + (to.semitones - from.semitones) * share
            }
        }
        if let vibrato = voice.pointee.cue.vibrato, time > vibrato.start {
            let since = time - vibrato.start
            let grown = max(0, min(1, (since - 0.15) / 0.3))
            shift +=
                grown * (vibrato.isWide ? 0.45 : 0.16) * (1 - cos(2 * .pi * 5.2 * since))
        }
        return shift
    }

    private func mix(
        _ pointer: UnsafeMutablePointer<Voice>, into left: UnsafeMutablePointer<Float>,
        _ right: UnsafeMutablePointer<Float>, _ count: Int
    ) {
        var speed = pointer.pointee.cue.speed
        if !pointer.pointee.cue.bend.isEmpty || pointer.pointee.cue.vibrato != nil {
            speed *= pow(2, shift(of: pointer) / 12)
        }
        var voice = pointer.pointee
        guard let samples = voice.samples.baseAddress else { return }
        let last = Double(voice.samples.count - 2)
        let (leftGain, rightGain) = (voice.cue.left, voice.cue.right)
        let (overtone, period) = (voice.cue.overtone, voice.cue.period)
        var index = min(voice.wait, count)
        voice.wait -= index
        voice.time += Double(count - index) / sampleRate
        while index < count {
            guard voice.place <= last else {
                voice.isOn = false
                break
            }
            var value: Float
            if overtone == 1 {
                let at = Int(voice.place)
                let share = Float(voice.place - Double(at))
                value = samples[at] * (1 - share) + samples[at + 1] * share
            } else {
                value = SoundCue.harmonic(
                    samples, at: voice.place, overtone: overtone, period: period)
            }
            value = voice.filter.next(value)
            if voice.snap > 0.001 {
                voice.dull += (value - voice.dull) * voice.dullStep
                value += (value - voice.dull) * voice.snap
                voice.snap *= voice.snapDecay
            }
            if voice.fade < 1 { voice.fade = min(1, voice.fade + voice.fadeStep) }
            voice.level *= voice.decay
            if voice.left > 0 { voice.left -= 1 } else { voice.level *= voice.release }
            value *= voice.level * voice.fade
            left[index] += value * leftGain
            right[index] += value * rightGain
            voice.place += speed
            index += 1
        }
        if voice.level < 1e-4 { voice.isOn = false }
        pointer.pointee = voice
    }
}

/// Where the music was at the start of the newest part of the sound. The audio thread writes it
/// and the app reads it, neither waiting: a count that is odd while writing tells the app to read
/// again.
private final class SharedClock: Sendable {
    private let count = Atomic<UInt64>(0)
    private let number = Atomic<UInt64>(0)
    private let clock = Atomic<UInt64>(0)
    private let position = Atomic<UInt64>(0)

    func write(number: UInt64, clock: Double, position: Double) {
        count.add(1, ordering: .sequentiallyConsistent)
        self.number.store(number, ordering: .sequentiallyConsistent)
        self.clock.store(clock.bitPattern, ordering: .sequentiallyConsistent)
        self.position.store(position.bitPattern, ordering: .sequentiallyConsistent)
        count.add(1, ordering: .sequentiallyConsistent)
    }

    func read() -> (number: UInt64, clock: Double, position: Double) {
        while true {
            let before = count.load(ordering: .sequentiallyConsistent)
            let values = (
                number.load(ordering: .sequentiallyConsistent),
                Double(bitPattern: clock.load(ordering: .sequentiallyConsistent)),
                Double(bitPattern: position.load(ordering: .sequentiallyConsistent))
            )
            if before % 2 == 0, before == count.load(ordering: .sequentiallyConsistent) {
                return values
            }
        }
    }
}
