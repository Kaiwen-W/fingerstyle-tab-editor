import Foundation
import Testing

@testable import TabKit

/// The sound itself, worked out without a loudspeaker (S5.4). The test guitar's recordings are
/// plain tones, so pitch and timing can be measured.
@Suite struct GuitarMixerTests {
    typealias Sound = PlaybackPerformance.Sound
    private static let rate = 48_000.0

    private static func tone(_ pitch: Double, seconds: Double = 3, rate: Double = 44_100)
        -> GuitarRecordings.Recording
    {
        let step = 2 * Double.pi * 440 * pow(2, (pitch - 69) / 12) / rate
        let samples = (0..<Int(seconds * rate)).map { Float(0.5 * sin(Double($0) * step)) }
        return .init(pitch: pitch, samples: samples, level: 0.5 / 2.0.squareRoot())
    }

    private static let guitar = GuitarRecordings(
        sampleRate: 44_100, notes: [40, 52, 64, 76].map { tone($0) },
        thumps: [tone(30, seconds: 0.2)], slaps: [tone(90, seconds: 0.2)])

    private func sound(
        _ pitch: Double, _ start: Double, _ stop: Double, string: Int = 1, velocity: Int = 95,
        attack: PlaybackPerformance.Attack = .plucked, tone: PlaybackPerformance.Tone = .normal,
        bend: [PlaybackPerformance.PitchPoint] = []
    ) -> Sound {
        Sound(
            bar: 0, tick: 0, voice: 0, string: string, fret: 0, pitch: pitch, overtone: 1,
            velocity: velocity, attack: attack, tone: tone, isGrace: false, start: start,
            stop: stop, isReplayed: false, bend: bend)
    }

    /// Plays in blocks of 512 as the audio system does, from `clock` 100.
    private func render(
        _ mixer: GuitarMixer, seconds: Double, from clock: Double = 100, block: Int = 512
    ) -> [Float] {
        let count = Int(seconds * Self.rate)
        var (left, right) = (
            [Float](repeating: 9, count: count), [Float](repeating: 9, count: count)
        )
        left.withUnsafeMutableBufferPointer { left in
            right.withUnsafeMutableBufferPointer { right in
                guard let left = left.baseAddress, let right = right.baseAddress else { return }
                for at in stride(from: 0, to: count, by: block) {
                    mixer.render(
                        left: left + at, right: right + at, frames: min(block, count - at),
                        clock: clock + Double(at) / Self.rate)
                }
            }
        }
        return zip(left, right).map { ($0 + $1) / 2 }
    }

    private func play(
        _ sounds: [Sound], hits: [PlaybackPerformance.Hit] = [], from start: Double = 0,
        seconds: Double, block: Int = 512
    ) -> [Float] {
        let mixer = GuitarMixer(Self.guitar, sampleRate: Self.rate)
        mixer.play(PlaybackPerformance(sounds: sounds, hits: hits), from: start)
        return render(mixer, seconds: seconds, block: block)
    }

    private func level(_ samples: [Float], _ from: Double, _ to: Double) -> Double {
        let part = samples[Int(from * Self.rate)..<Int(to * Self.rate)]
        return (part.reduce(0) { $0 + Double($1 * $1) } / Double(max(1, part.count))).squareRoot()
    }

    /// From the times it crosses zero going up.
    private func pitch(_ samples: [Float], _ from: Double, _ to: Double) -> Double {
        var times: [Double] = []
        for index in Int(from * Self.rate)..<Int(to * Self.rate)
        where samples[index] < 0 && samples[index + 1] >= 0 {
            let share = Double(-samples[index] / (samples[index + 1] - samples[index]))
            times.append((Double(index) + share) / Self.rate)
        }
        guard let first = times.first, let last = times.last, last > first else { return 0 }
        return 69 + 12 * log2(Double(times.count - 1) / (last - first) / 440)
    }

    @Test func aNoteStartsAndStopsOnTime() {
        let samples = play([sound(64, 0.5, 1)], seconds: 1.5)
        #expect(level(samples, 0, 0.495) == 0)
        #expect(level(samples, 0.52, 0.6) > 0.02)
        #expect(level(samples, 0.9, 0.99) > 0.02)
        #expect(level(samples, 1.4, 1.5) < 0.001)
        // Within 10 ms (the hands' small unevenness), whatever the size of the blocks.
        for block in [64, 512, 4096] {
            let samples = play([sound(64, 0.5, 1)], seconds: 1, block: block)
            let first = Double(samples.firstIndex { abs($0) > 0.001 } ?? 0) / Self.rate
            #expect((0.5...0.511).contains(first))
        }
    }

    @Test func pitchesAreRight() {
        for wanted in [40.0, 47, 57, 64, 70, 79, 86] {
            let samples = play([sound(wanted, 0, 1)], seconds: 1)
            #expect(abs(pitch(samples, 0.1, 0.9) - wanted) < 0.06)
        }
    }

    /// Only its own string slides: the other keeps its pitch.
    @Test func aBendMovesOneStringAlone() {
        let bend: [PlaybackPerformance.PitchPoint] = [
            .init(time: 0.3, semitones: 0), .init(time: 0.5, semitones: 2),
        ]
        let bent = play([sound(64, 0, 1, bend: bend)], seconds: 1)
        #expect(abs(pitch(bent, 0.05, 0.28) - 64) < 0.08)
        #expect(abs(pitch(bent, 0.55, 0.95) - 66) < 0.08)
        let other = sound(52, 0, 1, string: 5)
        let both = play([sound(64, 0, 1, bend: bend), other], seconds: 1)
        let rest = zip(both, bent).map { $0 - $1 }
        #expect(abs(pitch(rest, 0.55, 0.95) - 52) < 0.08)
    }

    /// Keeping every third overtone of a plain tone leaves nothing; of a real string, the harmonic.
    @Test func aHarmonicKeepsOnlyItsOvertones() {
        let rate = 44_100.0
        let base = 440 * pow(2, (52.0 - 69) / 12)
        let samples = (0..<Int(3 * rate)).map { index -> Float in
            let time = Double(index) / rate
            return Float(
                0.3 * sin(2 * .pi * base * time) + 0.1 * sin(2 * .pi * base * 3 * time))
        }
        let string = GuitarRecordings(
            sampleRate: rate, notes: [.init(pitch: 52, samples: samples, level: 0.22)], thumps: [],
            slaps: [])
        let mixer = GuitarMixer(string, sampleRate: Self.rate)
        var harmonic = sound(52 + 12 * log2(3), 0, 1, tone: .harmonic)
        harmonic.overtone = 3
        mixer.play(PlaybackPerformance(sounds: [harmonic], hits: []), from: 0)
        let heard = render(mixer, seconds: 1)
        #expect(abs(pitch(heard, 0.2, 0.9) - (52 + 12 * log2(3))) < 0.08)
        #expect(level(heard, 0.2, 0.9) > 0.01)
    }

    @Test func mutedAndDeadNotesDieAway() {
        let plain = play([sound(52, 0, 1)], seconds: 1)
        let muted = play([sound(52, 0, 1, tone: .palmMuted)], seconds: 1)
        let dead = play([sound(52, 0, 0.1, tone: .dead)], seconds: 1)
        #expect(level(plain, 0.5, 0.7) > 0.02)
        #expect(level(muted, 0.5, 0.7) < level(plain, 0.5, 0.7) / 5)
        #expect(level(muted, 0.02, 0.1) > 0.02)
        #expect(level(dead, 0.3, 0.5) < 0.001)
        #expect(level(dead, 0.01, 0.03) > 0.01)
    }

    @Test func louderNotesAreLouder() {
        let levels = [31, 63, 95, 127].map { velocity in
            level(play([sound(64, 0, 1, velocity: velocity)], seconds: 1), 0.1, 0.9)
        }
        #expect(levels == levels.sorted() && levels[3] > levels[0] * 3)
    }

    @Test func thumpsAndSlapsSound() {
        for kind in [PlaybackPerformance.Hit.Kind.thump, .slap] {
            let hit = PlaybackPerformance.Hit(kind: kind, bar: 0, velocity: 95, start: 0.25)
            let samples = play([], hits: [hit], seconds: 0.6)
            #expect(level(samples, 0, 0.245) == 0 && level(samples, 0.27, 0.4) > 0.02)
        }
    }

    /// However much is played, it never goes past full scale.
    @Test func manyLoudNotesDoNotClip() {
        let all = (0..<60).map {
            sound(Double(40 + $0 % 40), Double($0) / 200, 2, string: $0 % 6 + 1, velocity: 127)
        }
        let samples = play(all, seconds: 1.5)
        #expect(samples.allSatisfy { abs($0) <= 1 && $0.isFinite })
        #expect(level(samples, 0.5, 1) > 0.1)
    }

    // MARK: Starting, stopping and the clock

    @Test func playingStartsPartWay() {
        let list = [sound(52, 0, 0.9), sound(64, 1, 2)]
        let samples = play(list, from: 1, seconds: 0.8)
        #expect(level(samples, 0.02, 0.1) > 0.02)
        #expect(abs(pitch(samples, 0.1, 0.7) - 64) < 0.06)
    }

    @Test func thePositionFollowsTheClock() {
        let mixer = GuitarMixer(Self.guitar, sampleRate: Self.rate)
        mixer.play(PlaybackPerformance(sounds: [sound(64, 0, 9)], hits: []), from: 3)
        #expect(mixer.position(at: 50) == 3)  // not started yet
        _ = render(mixer, seconds: 0.5, from: 100)
        #expect(abs(mixer.position(at: 100.5) - 3.5) < 0.0001)
        #expect(abs(mixer.position(at: 100.49) - 3.49) < 0.0001)
        // Never before the start, nor far ahead of what has been worked out.
        #expect(mixer.position(at: 90) >= 3 && mixer.position(at: 200) < 4)
        mixer.play(PlaybackPerformance(sounds: [sound(64, 0, 9)], hits: []), from: 7)
        #expect(mixer.position(at: 100.6) == 7)
        _ = render(mixer, seconds: 0.1, from: 101)
        #expect(abs(mixer.position(at: 101.1) - 7.1) < 0.0001)
    }

    @Test func stoppingIsQuickButDoesNotClick() {
        let mixer = GuitarMixer(Self.guitar, sampleRate: Self.rate)
        mixer.play(PlaybackPerformance(sounds: [sound(40, 0, 9)], hits: []), from: 0)
        let before = render(mixer, seconds: 0.5)
        mixer.stop()
        let after = render(mixer, seconds: 0.5, from: 100.5)
        #expect(level(after, 0.15, 0.5) < 0.0005)
        let joined = before.suffix(200) + after
        let jump = zip(joined, joined.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        let usual = zip(before, before.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(jump < usual * 1.5)
        // And again, any number of times.
        for _ in 0..<20 {
            mixer.play(PlaybackPerformance(sounds: [sound(64, 0, 9)], hits: []), from: 0)
            mixer.stop()
        }
        mixer.play(PlaybackPerformance(sounds: [sound(64, 0, 9)], hits: []), from: 0)
        #expect(level(render(mixer, seconds: 0.5), 0.1, 0.5) > 0.02)
    }

    /// Played twice, a song sounds the same.
    @Test func aSongSoundsTheSameEachTime() throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let performance = PlaybackPerformance(song: song, track: 0)
        let twice = (0..<2).map { _ in
            let mixer = GuitarMixer(Self.guitar, sampleRate: Self.rate)
            mixer.play(performance, from: 40)
            return render(mixer, seconds: 2)
        }
        #expect(twice[0] == twice[1] && level(twice[0], 0, 2) > 0.01)
    }

    // MARK: The files

    private func wave(
        _ samples: [Int16], channels: UInt16 = 1, bits: UInt16 = 16, loop: (UInt32, UInt32)? = nil
    ) -> [UInt8] {
        func bytes<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
            withUnsafeBytes(of: value.littleEndian) { Array($0) }
        }
        func chunk(_ name: String, _ content: [UInt8]) -> [UInt8] {
            Array(name.utf8) + bytes(UInt32(content.count)) + content
                + (content.count % 2 == 1 ? [0] : [])
        }
        var format = bytes(UInt16(1)) + bytes(channels) + bytes(UInt32(44_100))
        format += bytes(UInt32(88_200)) + bytes(UInt16(2)) + bytes(bits)
        var chunks = chunk("fmt ", format) + chunk("junk", [1, 2, 3])
        if let loop {
            var sampler = [UInt8](repeating: 0, count: 28) + bytes(UInt32(1)) + bytes(UInt32(0))
            sampler += bytes(UInt32(0)) + bytes(UInt32(0)) + bytes(loop.0) + bytes(loop.1)
            chunks += chunk("smpl", sampler + bytes(UInt32(0)) + bytes(UInt32(0)))
        }
        chunks += chunk("data", samples.flatMap { bytes($0) })
        return Array("RIFF".utf8) + bytes(UInt32(4 + chunks.count)) + Array("WAVE".utf8) + chunks
    }

    @Test func waveFilesAreRead() throws {
        let plain = try #require(WaveFile(wave([0, 16_384, -32_768], loop: (1, 2))))
        #expect(plain.samples == [0, 0.5, -1] && plain.sampleRate == 44_100 && plain.loop == 1..<3)
        let stereo = try #require(WaveFile(wave([16_384, 0, -16_384, -16_384], channels: 2)))
        #expect(stereo.samples == [0.25, -0.5] && stereo.loop == nil)
    }

    @Test func damagedWaveFilesAreRefused() {
        #expect(WaveFile([]) == nil && WaveFile(Array("RIFF".utf8)) == nil)
        #expect(WaveFile(wave([1, 2, 3], bits: 24)) == nil)
        #expect(WaveFile(wave([1, 2, 3], channels: 0)) == nil && WaveFile(wave([])) == nil)
        let whole = wave([1, 2, 3, 4], loop: (0, 3))
        for length in 0..<whole.count { _ = WaveFile(Array(whole[..<length])) }
        #expect(WaveFile(wave([1, 2], loop: (5, 9)))?.loop == nil)  // a loop outside the sound
    }

    @Test func aMissingRecordingIsNamed() {
        let nowhere = URL(fileURLWithPath: "/nowhere/SoundBanks")
        #expect(throws: GuitarRecordings.Failure(file: "Martin-HD28/MartinGM2_040__E2_1.wav")) {
            _ = try GuitarRecordings(folder: nowhere)
        }
    }
}
