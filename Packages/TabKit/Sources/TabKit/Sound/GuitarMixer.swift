import Foundation
import Synchronization

/// Plays a performance with the recordings: mixes every string that sounds, counting the time in
/// samples. The song's time runs at `speed`, the recordings at their own, so slower isn't lower.
/// `render` is called by the audio system, on its own thread; everything else by the app.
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
    private let waiting = Mutex(Waiting())
    private let clock = SharedClock()
    /// Performances the audio thread may still be playing, and the start of the newest.
    private var kept: [Performance] = []
    private var newest: (number: UInt64, start: Double) = (0, 0)

    private enum Command {
        case play(Performance)
        /// In place of the one being played, whose times differ by this.
        case carryOn(Performance, Double)
        case stop
    }

    /// What the app asks for.
    private struct Waiting {
        var command: Command?
        var settings = Settings()
    }

    private struct Settings {
        var speed = 1.0
        var isMetronomeOn = false
    }

    /// The cues in plain memory, which can be read without any upkeep.
    private final class Performance: @unchecked Sendable {
        let number: UInt64
        /// Where the music starts, and the count-in before it.
        let start: Double
        let countStart: Double
        /// Where it goes back to 0.
        let loopLength: Double
        let cues: UnsafeMutableBufferPointer<SoundCue>
        let points: UnsafeMutableBufferPointer<PlaybackPerformance.PitchPoint>
        /// The count-in's, then the metronome's.
        let clicks: UnsafeMutableBufferPointer<SoundCue>
        let countIn: Int

        init(
            _ list: SoundCues, clicks: [SoundCue], countIn: Int, number: UInt64, start: Double,
            loopLength: Double
        ) {
            (self.number, self.start, self.loopLength) = (number, start, loopLength)
            self.countIn = countIn
            countStart = countIn > 0 ? min(start, clicks[0].start) : start
            self.clicks = .allocate(capacity: clicks.count)
            _ = self.clicks.initialize(from: clicks)
            cues = .allocate(capacity: list.cues.count)
            _ = cues.initialize(from: list.cues)
            points = .allocate(capacity: list.points.count)
            _ = points.initialize(from: list.points)
        }

        deinit {
            clicks.deinitialize()
            clicks.deallocate()
            cues.deinitialize()
            cues.deallocate()
            points.deinitialize()
            points.deallocate()
        }
    }

    private struct State {
        var performance: Unmanaged<Performance>?
        var next = 0
        var nextClick = 0
        /// The song's time.
        var now = 0.0
        /// Nothing due before this is played (the notes before the place where play was pressed).
        var from = 0.0
        var hasGoneRound = false
        var settings = Settings()
    }

    private struct Voice {
        var isOn = false
        var cue = SoundCue()
        var samples = UnsafeMutableBufferPointer<Float>(start: nil, count: 0)
        var points: UnsafeMutablePointer<PlaybackPerformance.PitchPoint>?
        var place = 0.0
        /// The song's time, for its bend and its end.
        var time = 0.0
        /// How long its vibrato has gone on: the hand doesn't get slower with the song.
        var shaking = 0.0
        /// Samples until it starts.
        var wait = 0
        var filter = LowPass(cutoff: 1000, sampleRate: 48_000)
        var (fade, fadeStep): (Float, Float) = (0, 1)
        var (level, decay, release): (Float, Float, Float) = (1, 1, 1)
        /// What is above the snap's edge, dying away quickly.
        var (dull, dullStep, snap, snapDecay): (Float, Float, Float, Float) = (0, 0, 0, 1)
    }

    public init(_ recordings: GuitarRecordings, sampleRate: Double) {
        (self.recordings, self.sampleRate) = (recordings, sampleRate)
        let clicks = [true, false].map {
            GuitarRecordings.Recording(
                samples: ClickSound.samples(isFirst: $0, sampleRate: recordings.sampleRate),
                level: 1)
        }
        let all =
            recordings.notes
            + PlaybackPerformance.Hit.Kind.allCases.flatMap { recordings.hits[$0] ?? [] } + clicks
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

    /// How fast the song goes: 1 as written, 0.5 half as fast. It can change while playing.
    public var speed: Double {
        get { waiting.withLock { $0.settings.speed } }
        set { waiting.withLock { $0.settings.speed = max(0.05, newValue) } }
    }

    /// Whether the `clicks` given to `play` are heard. It can change while playing.
    public var isMetronomeOn: Bool {
        get { waiting.withLock { $0.settings.isMetronomeOn } }
        set { waiting.withLock { $0.settings.isMetronomeOn = newValue } }
    }

    /// Starts playing from a moment (in seconds); what was playing dies away. With a `loopLength`
    /// it goes back to 0 each time it gets there. `countIn` clicks lead up to the start.
    public func play(
        _ performance: PlaybackPerformance, from start: Double, loopLength: Double? = nil,
        clicks: [PlaybackEvents.Click] = [], countIn: [PlaybackEvents.Click] = []
    ) {
        let new = prepare(
            performance, from: start, loopLength: loopLength, clicks: clicks, countIn: countIn)
        waiting.withLock { $0.command = .play(new) }
    }

    /// Goes on with another list of the same music, such as a loop of the bars being played,
    /// without a break: strings that ring go on, and nothing is struck twice. `shift` is how much
    /// later the same moment is in the new list.
    public func carryOn(
        with performance: PlaybackPerformance, shiftedBy shift: Double,
        loopLength: Double? = nil, clicks: [PlaybackEvents.Click] = []
    ) {
        let start = max(0, newestPosition + shift)
        let new = prepare(
            performance, from: start, loopLength: loopLength, clicks: clicks, countIn: [])
        waiting.withLock { waiting in
            switch waiting.command {
            // Not even picked up yet: then it starts there.
            case .play(let missed):
                let start = missed.start + shift
                let again = prepare(
                    performance, from: start, loopLength: loopLength, clicks: clicks, countIn: [])
                waiting.command = .play(again)
            case .carryOn(_, let missed): waiting.command = .carryOn(new, missed + shift)
            case .stop, nil: waiting.command = .carryOn(new, shift)
            }
        }
    }

    private var newestPosition: Double {
        let now = clock.read()
        return now.number == newest.number ? now.position : newest.start
    }

    private func prepare(
        _ performance: PlaybackPerformance, from start: Double, loopLength: Double?,
        clicks: [PlaybackEvents.Click], countIn: [PlaybackEvents.Click]
    ) -> Performance {
        let first = sampleCount - 2
        let step = recordings.sampleRate / sampleRate
        let new = Performance(
            SoundCues(performance, with: recordings, sampleRate: sampleRate),
            clicks: (countIn + clicks).map { ClickSound.cue($0, first: first, step: step) },
            countIn: countIn.count, number: newest.number + 1, start: start,
            loopLength: loopLength ?? .infinity)
        newest = (new.number, new.countStart)
        // Those before the one being played aren't used any more.
        let playing = clock.read().number
        kept.removeAll { $0.number < playing }
        kept.append(new)
        return new
    }

    /// Everything dies away at once.
    public func stop() {
        waiting.withLock { $0.command = .stop }
    }

    /// Where the music is at a time of the computer's clock (in seconds), while it plays. Before
    /// the start of the music while it counts in.
    public func position(at time: Double) -> Double {
        let now = clock.read()
        guard now.number == newest.number else { return newest.start }  // not started yet
        var place = now.position + min(0.2, time - now.clock) * now.speed
        if place >= now.loopLength { place -= now.loopLength }
        // Heard now, but the next time round has already been worked out.
        if now.hasGoneRound { return place < 0 ? place + now.loopLength : place }
        return max(newest.start, place)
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
        let state = state
        if let (number, loopLength) = state.pointee.performance?._withUnsafeGuaranteedRef({
            ($0.number, $0.loopLength)
        }) {
            clock.write(
                .init(
                    number: number, clock: time, position: state.pointee.now,
                    speed: state.pointee.settings.speed, loopLength: loopLength,
                    hasGoneRound: state.pointee.hasGoneRound))
        }
        var at = 0
        while at < frames {
            let count = min(Self.step, frames - at, samplesToLoopEnd())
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
        let new = waiting.withLockIfAvailable { waiting -> Waiting in
            defer { waiting.command = nil }
            return waiting
        }
        guard let new else { return }
        state.pointee.settings = new.settings
        guard let command = new.command else { return }
        for index in 0..<Self.voiceCount where voices[index].isOn {
            // Its points go with its performance, so it keeps the pitch it has.
            if !voices[index].cue.bend.isEmpty {
                let bent = bend(of: voices + index)
                voices[index].cue.speed *= pow(2, bent / 12)
                voices[index].cue.bend = 0..<0
            }
            voices[index].points = nil
        }
        // `kept` owns the performance for as long as it is needed here.
        switch command {
        case .play(let performance):
            silence(everything: true)
            begin(performance, at: performance.countStart)
            state.pointee.from = performance.start - 1e-6
        case .carryOn(let performance, let shift):
            let from = state.pointee.from + shift
            begin(performance, at: state.pointee.now + shift)
            state.pointee.from = from
            // Those that have started ring on already.
            while state.pointee.next < performance.cues.count,
                performance.cues[state.pointee.next].start < state.pointee.now
            {
                state.pointee.next += 1
            }
            while state.pointee.nextClick < performance.clicks.count,
                performance.clicks[state.pointee.nextClick].start < state.pointee.now
            {
                state.pointee.nextClick += 1
            }
        case .stop:
            silence(everything: true)
            state.pointee.performance = nil
        }
    }

    private func begin(_ performance: Performance, at now: Double) {
        let settings = state.pointee.settings
        state.pointee = State(performance: .passUnretained(performance), now: now)
        state.pointee.settings = settings
    }

    /// The strings are stopped at once; the hand's hits and the clicks may ring out.
    private func silence(everything: Bool) {
        let quick = Float(exp(-1 / (0.012 * sampleRate)))
        for index in 0..<Self.voiceCount where voices[index].isOn {
            guard everything || voices[index].cue.stop < .infinity else { continue }
            if voices[index].wait > 0 { voices[index].isOn = false }
            voices[index].cue.stop = -.infinity
            voices[index].release = min(voices[index].release, quick)
        }
    }

    /// Goes back to the loop's start when it is time, and says how long that will be.
    private func samplesToLoopEnd() -> Int {
        guard let performance = state.pointee.performance else { return .max }
        return performance._withUnsafeGuaranteedRef { performance in
            let length = performance.loopLength
            guard length < .infinity, length > 0.01 else { return .max }
            let perSample = state.pointee.settings.speed / sampleRate
            if state.pointee.now >= length - perSample / 2 {
                silence(everything: false)
                state.pointee.now = max(0, state.pointee.now - length)
                state.pointee.hasGoneRound = true
                state.pointee.from = -1e-6
                state.pointee.next = 0
                state.pointee.nextClick = performance.countIn
            }
            return max(1, Int(((length - state.pointee.now) / perSample).rounded()))
        }
    }

    private func startCues(within count: Int) {
        guard let performance = state.pointee.performance else { return }
        performance._withUnsafeGuaranteedRef { performance in
            let points = performance.points.baseAddress
            while let wait = wait(performance.cues, state.pointee.next, within: count) {
                let cue = performance.cues[state.pointee.next]
                state.pointee.next += 1
                if cue.start >= state.pointee.from { start(cue, wait: wait, points: points) }
            }
            while let wait = wait(performance.clicks, state.pointee.nextClick, within: count) {
                let index = state.pointee.nextClick
                let cue = performance.clicks[index]
                state.pointee.nextClick += 1
                let isHeard =
                    index < performance.countIn
                    || (state.pointee.settings.isMetronomeOn && cue.start >= state.pointee.from)
                if isHeard { start(cue, wait: wait, points: nil) }
            }
        }
        state.pointee.now += Double(count) * state.pointee.settings.speed / sampleRate
    }

    /// How many samples it is until this cue, if that is soon enough.
    @inline(__always) private func wait(
        _ cues: UnsafeMutableBufferPointer<SoundCue>, _ index: Int, within count: Int
    ) -> Int? {
        guard index < cues.count else { return nil }
        let time = (cues[index].start - state.pointee.now) / state.pointee.settings.speed
        let wait = (time * sampleRate).rounded()
        return wait < Double(count) ? max(0, Int(wait)) : nil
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
        voice.time =
            cue.start + (cue.late - cue.stopsLate) * state.pointee.settings.speed
        voice.wait = wait + Int((cue.late * sampleRate).rounded())
        voice.filter = LowPass(cutoff: cue.cutoff, sampleRate: sampleRate)
        voice.fadeStep = Float(1 / (cue.attack * sampleRate))
        voice.release = Float(exp(-1 / (cue.release * sampleRate)))
        if cue.decay > 0 { voice.decay = Float(exp(-1 / (cue.decay * sampleRate))) }
        voice.snap = cue.snap
        voice.snapDecay = Float(exp(-1 / (0.05 * sampleRate)))
        voice.dullStep = Float(1 - exp(-2 * .pi * 1800 / sampleRate))
        voices[chosen] = voice
    }

    /// How far its bend has it from its pitch, in semitones.
    private func bend(of voice: UnsafeMutablePointer<Voice>) -> Double {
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
        return shift
    }

    /// The same for its vibrato.
    private func vibrato(of voice: UnsafeMutablePointer<Voice>) -> Double {
        guard let vibrato = voice.pointee.cue.vibrato else { return 0 }
        let since = voice.pointee.shaking
        let grown = max(0, min(1, (since - 0.15) / 0.3))
        return grown * (vibrato.isWide ? 0.45 : 0.16) * (1 - cos(2 * .pi * 5.2 * since))
    }

    private func mix(
        _ pointer: UnsafeMutablePointer<Voice>, into leftOut: UnsafeMutablePointer<Float>,
        _ rightOut: UnsafeMutablePointer<Float>, _ count: Int
    ) {
        var speed = pointer.pointee.cue.speed
        if !pointer.pointee.cue.bend.isEmpty || pointer.pointee.cue.vibrato != nil {
            speed *= pow(2, (bend(of: pointer) + vibrato(of: pointer)) / 12)
        }
        var voice = pointer.pointee
        guard let samples = voice.samples.baseAddress else { return }
        let last = Double(voice.samples.count - 2)
        let (leftGain, rightGain) = (voice.cue.left, voice.cue.right)
        let (overtone, period) = (voice.cue.overtone, voice.cue.period)
        var index = min(voice.wait, count)
        voice.wait -= index
        let perSample = state.pointee.settings.speed / sampleRate
        let lasts = (voice.cue.stop - voice.time) / perSample
        var left = lasts < 1e9 ? max(0, Int(max(0, lasts).rounded())) : .max
        if let vibrato = voice.cue.vibrato, voice.time > vibrato.start {
            voice.shaking += Double(count - index) / sampleRate
        }
        voice.time += Double(count - index) * perSample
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
            if left > 0 { left -= 1 } else { voice.level *= voice.release }
            value *= voice.level * voice.fade
            leftOut[index] += value * leftGain
            rightOut[index] += value * rightGain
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
    struct Reading {
        var number: UInt64 = 0
        var clock = 0.0
        var position = 0.0
        var speed = 1.0
        var loopLength = Double.infinity
        var hasGoneRound = false
    }

    private let count = Atomic<UInt64>(0)
    private let number = Atomic<UInt64>(0)
    private let clock = Atomic<UInt64>(0)
    private let position = Atomic<UInt64>(0)
    private let speed = Atomic<UInt64>(0)
    private let loopLength = Atomic<UInt64>(0)
    private let hasGoneRound = Atomic<Bool>(false)

    func write(_ new: Reading) {
        count.add(1, ordering: .sequentiallyConsistent)
        number.store(new.number, ordering: .sequentiallyConsistent)
        clock.store(new.clock.bitPattern, ordering: .sequentiallyConsistent)
        position.store(new.position.bitPattern, ordering: .sequentiallyConsistent)
        speed.store(new.speed.bitPattern, ordering: .sequentiallyConsistent)
        loopLength.store(new.loopLength.bitPattern, ordering: .sequentiallyConsistent)
        hasGoneRound.store(new.hasGoneRound, ordering: .sequentiallyConsistent)
        count.add(1, ordering: .sequentiallyConsistent)
    }

    func read() -> Reading {
        func value(_ atomic: borrowing Atomic<UInt64>) -> Double {
            Double(bitPattern: atomic.load(ordering: .sequentiallyConsistent))
        }
        while true {
            let before = count.load(ordering: .sequentiallyConsistent)
            let reading = Reading(
                number: number.load(ordering: .sequentiallyConsistent), clock: value(clock),
                position: value(position), speed: value(speed), loopLength: value(loopLength),
                hasGoneRound: hasGoneRound.load(ordering: .sequentiallyConsistent))
            if before % 2 == 0, before == count.load(ordering: .sequentiallyConsistent) {
                return reading
            }
        }
    }
}
