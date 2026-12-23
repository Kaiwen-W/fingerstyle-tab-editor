import Foundation
import Testing

@testable import TabKit

/// Practising: slower and faster at the same pitch, loops, metronome and count-in (S5.5).
@Suite struct PracticeTests {
    private let tools = GuitarMixerTests()
    private static let rate = GuitarMixerTests.rate

    private func mixer() -> GuitarMixer {
        GuitarMixer(GuitarMixerTests.guitar, sampleRate: Self.rate)
    }

    private func performance(
        _ sounds: [PlaybackPerformance.Sound], hits: [PlaybackPerformance.Hit] = []
    ) -> PlaybackPerformance {
        PlaybackPerformance(sounds: sounds, hits: hits)
    }

    private func isClose(_ a: Double?, _ b: Double, _ most: Double = 1e-6) -> Bool {
        a.map { abs($0 - b) < most } == true
    }

    /// When each sound starts, in samples: the first after a silence.
    private func onsets(_ samples: [Float]) -> [Int] {
        var found: [Int] = []
        var quiet = 1000
        for (index, sample) in samples.enumerated() {
            if abs(sample) > 1e-4 {
                if quiet >= 1000 { found.append(index) }
                quiet = 0
            } else {
                quiet += 1
            }
        }
        return found
    }

    // MARK: Tempo

    @Test func slowerIsLaterAndLongerAtTheSamePitch() {
        let mixer = mixer()
        mixer.speed = 0.5
        mixer.play(performance([tools.sound(64, 0.5, 1)]), from: 0)
        let samples = tools.render(mixer, seconds: 2.6)
        #expect(tools.level(samples, 0, 0.99) == 0)
        #expect(tools.level(samples, 1.05, 1.95) > 0.02)
        #expect(tools.level(samples, 2.4, 2.6) < 0.001)
        #expect(isClose(tools.pitch(samples, 1.1, 1.9), 64, 0.06))
    }

    @Test func theTempoCanChangeWhilePlaying() {
        let mixer = mixer()
        mixer.play(performance([tools.sound(64, 0, 1.5), tools.sound(76, 1.5, 3)]), from: 0)
        _ = tools.render(mixer, seconds: 1.024, from: 100)
        mixer.speed = 0.5
        let samples = tools.render(mixer, seconds: 2, from: 101.024)
        // 0.476 s of the song were left before the second note: twice that now.
        #expect(isClose(tools.pitch(samples, 0.1, 0.85), 64, 0.06))
        #expect(isClose(tools.pitch(samples, 1.1, 1.9), 76, 0.06))
        #expect(isClose(mixer.position(at: 103.024), 2.024, 0.0005))
        #expect(isClose(mixer.position(at: 103.004), 2.014, 0.0005))
    }

    @Test func vibratoKeepsItsOwnSpeed() {
        func wobbles(_ speed: Double) -> Int {
            var sound = tools.sound(64, 0, 3)
            sound.vibrato = .init(start: 0, isWide: true)
            let mixer = mixer()
            mixer.speed = speed
            mixer.play(performance([sound]), from: 0)
            let samples = tools.render(mixer, seconds: 1.6)
            let pitches = stride(from: 0.5, to: 1.5, by: 0.02).map {
                tools.pitch(samples, $0, $0 + 0.03)
            }
            let middle = (pitches.max()! + pitches.min()!) / 2
            return zip(pitches, pitches.dropFirst()).filter { $0 < middle && $1 >= middle }.count
        }
        #expect(abs(wobbles(0.5) - wobbles(1)) <= 1 && wobbles(1) >= 4)
    }

    // MARK: Loops

    @Test func aLoopGoesRoundWithoutAGap() throws {
        for speed in [1, 0.8] {
            let mixer = mixer()
            mixer.speed = speed
            mixer.play(
                performance([tools.sound(64, 0, 0.1), tools.sound(76, 0.6, 0.7)]), from: 0,
                loopLength: 1.2)
            let found = onsets(tools.render(mixer, seconds: 6.5))
            try #require(found.count >= 8)
            for index in 2..<found.count {
                let gap = Double(found[index] - found[index - 2])
                #expect(abs(gap - 1.2 / speed * Self.rate) <= 1.5)
            }
        }
    }

    @Test func aLoopCanStartInTheMiddle() {
        let mixer = mixer()
        mixer.play(
            performance([tools.sound(64, 0, 0.1), tools.sound(76, 0.5, 0.6)]), from: 0.5,
            loopLength: 1)
        let samples = tools.render(mixer, seconds: 1.2)
        #expect(isClose(tools.pitch(samples, 0.02, 0.09), 76, 0.2))
        #expect(isClose(tools.pitch(samples, 0.52, 0.59), 64, 0.2))
        #expect(isClose(tools.pitch(samples, 1.02, 1.09), 76, 0.2))
    }

    @Test func ringingStringsStopWhereTheLoopGoesBack() {
        let mixer = mixer()
        mixer.play(performance([tools.sound(64, 0.3, 9)]), from: 0, loopLength: 0.6)
        let samples = tools.render(mixer, seconds: 1)
        #expect(tools.level(samples, 0.4, 0.6) > 0.02)
        #expect(tools.level(samples, 0.75, 0.9) < 0.001)
    }

    @Test func thePositionGoesRoundToo() {
        let mixer = mixer()
        mixer.play(performance([tools.sound(64, 0, 0.1)]), from: 0.2, loopLength: 0.6)
        _ = tools.render(mixer, seconds: 0.5, from: 100)
        #expect(isClose(mixer.position(at: 100.5), 0.1, 0.0005))
        // What is heard a little later than it is made was still the end of the loop.
        #expect(isClose(mixer.position(at: 100.35), 0.55, 0.0005))
        // It isn't ahead of the end, either.
        _ = tools.render(mixer, seconds: 0.49, from: 100.5)
        #expect((0..<0.6).contains(mixer.position(at: 101.1)))
    }

    /// Turning a loop on or off while playing: what rings goes on, and nothing is played twice.
    @Test func anotherListCanCarryOn() {
        let long = performance([tools.sound(52, 0, 1.5), tools.sound(76, 0.8, 0.9, string: 2)])
        let once = mixer()
        once.play(long, from: 0)
        let expected = tools.render(once, seconds: 1.4)
        // The same music, but its times start 0.25 s earlier.
        let shifted = performance([
            tools.sound(52, -0.25, 1.25), tools.sound(76, 0.55, 0.65, string: 2),
        ])
        let mixer = mixer()
        mixer.play(long, from: 0)
        var samples = tools.render(mixer, seconds: 0.5)
        mixer.carryOn(with: shifted, shiftedBy: -0.25)
        samples += tools.render(mixer, seconds: 0.9, from: 100.5)
        let most = zip(samples, expected).map { abs($0 - $1) }.max() ?? 1
        #expect(most < 0.002)
        #expect(isClose(mixer.position(at: 101.4), 1.15, 0.0005))
    }

    // MARK: Clicks

    private let clicks = [
        PlaybackEvents.Click(start: 0, isFirst: true), .init(start: 0.5, isFirst: false),
        .init(start: 1, isFirst: false),
    ]

    @Test func theMetronomeClicksOnlyWhenItIsOn() {
        let mixer = mixer()
        mixer.play(performance([]), from: 0, clicks: clicks)
        #expect(tools.level(tools.render(mixer, seconds: 0.45), 0, 0.4) == 0)
        mixer.isMetronomeOn = true  // without starting again
        let samples = tools.render(mixer, seconds: 1, from: 100.45)
        let found = onsets(samples)
        #expect(found.count == 2)
        #expect(isClose(found.first.map { Double($0) / Self.rate }, 0.05, 0.006))
    }

    @Test func theFirstBeatIsHigher() {
        let mixer = mixer()
        mixer.isMetronomeOn = true
        mixer.play(performance([]), from: 0, clicks: clicks)
        let samples = tools.render(mixer, seconds: 1.4)
        let (first, second) = (
            tools.pitch(samples, 0.006, 0.016), tools.pitch(samples, 0.506, 0.516)
        )
        #expect(first > second + 3)
        #expect(abs(tools.pitch(samples, 1.006, 1.016) - second) < 0.5)
    }

    @Test func theCountInComesBeforeTheMusic() {
        for speed in [1, 0.5] {
            let mixer = mixer()
            mixer.speed = speed
            mixer.play(
                performance([tools.sound(40, 2, 3)]), from: 2, loopLength: 4,
                countIn: [.init(start: 1, isFirst: true), .init(start: 1.5, isFirst: false)])
            #expect(mixer.position(at: 0) == 1)  // a second before the music
            let samples = tools.render(mixer, seconds: 1.6 / speed)
            let found = onsets(samples).map { Double($0) / Self.rate }
            #expect(found.count == 3)
            for (time, expected) in zip(found, [0, 0.5, 1]) {
                #expect(isClose(time, expected / speed, 0.012))
            }
            #expect(isClose(tools.pitch(samples, 1.1 / speed, 1.5 / speed), 40, 0.1))
        }
    }

    /// The notes before the place where play was pressed stay out of it.
    @Test func carryingOnDuringTheCountInAddsNoNotes() {
        let mixer = mixer()
        let music = performance([tools.sound(76, 1.5, 1.6), tools.sound(40, 2, 3)])
        mixer.play(
            music, from: 2,
            countIn: [.init(start: 1, isFirst: true), .init(start: 1.5, isFirst: false)])
        _ = tools.render(mixer, seconds: 0.3)
        mixer.carryOn(with: music, shiftedBy: 0, loopLength: 4)
        let samples = tools.render(mixer, seconds: 1.2, from: 100.3)
        #expect(tools.level(samples, 0.1, 0.69) == 0)
        #expect(tools.level(samples, 0.75, 1.1) > 0.02)
    }

    // MARK: Which bars and beats

    private func song(_ path: String = "gp5-examples/no-punctuation.gp5") throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    @Test func aLoopHasExactlyItsBars() throws {
        // Played 1 2 3 2 4 5 6 2 4, but looped as it stands on the page.
        let song = try song("Fixtures/generated/structure.gp5")
        let whole = PlaybackEvents(song: song, track: 0)
        let loop = PlaybackEvents(song: song, track: 0, bars: 1...3)
        #expect(loop.order == [1, 2, 3] && loop.barStarts.first == 0)
        #expect(loop.notes.allSatisfy { (1...3).contains($0.bar) })
        // Each bar at its own tempo and as long as ever.
        for (index, bar) in loop.order.enumerated() {
            let place = try #require(whole.order.firstIndex(of: bar))
            #expect(isClose(loop.ticks(ofPlayedBar: index), whole.ticks(ofPlayedBar: place)))
        }
        // Bars the song doesn't have are left out.
        #expect(PlaybackEvents(song: song, track: 0, bars: 4...20).order == [4, 5])
        #expect(PlaybackPerformance(song: song, track: 0, bars: 1...3).events == loop)
    }

    @Test func aLoopStartsAtTheTempoThere() throws {
        let song = try song("gp5-examples/soft-spot.gp5")
        let whole = PlaybackEvents(song: song, track: 0)
        let slow = try #require(whole.tempos.last)
        let bar = try #require(whole.barStarts.lastIndex { $0 >= slow.start })
        let loop = PlaybackEvents(song: song, track: 0, bars: whole.order[bar]...whole.order[bar])
        #expect(loop.tempos.first?.bpm == slow.bpm && slow.bpm != whole.tempos.first?.bpm)
        #expect(whole.bpm(at: whole.seconds(at: slow.start) + 0.1) == slow.bpm)
        #expect(whole.bpm(at: 0) == 106)
    }

    @Test func theMetronomeFollowsTheTimeSignatures() throws {
        let events = PlaybackEvents(song: try song(), track: 0)
        let clicks = events.clicks
        // 78 bars of 4/4 and 5 of 2/4.
        #expect(clicks.count == 78 * 4 + 5 * 2)
        #expect(clicks.filter(\.isFirst).count == 83)
        for (index, start) in events.barStarts.enumerated() {
            let time = events.seconds(at: start)
            #expect(clicks.contains { $0.isFirst && abs($0.start - time) < 1e-9 }, "\(index)")
        }
        #expect(zip(clicks, clicks.dropFirst()).allSatisfy { $0.start < $1.start })
    }

    @Test func theCountInIsOneBar() throws {
        let events = PlaybackEvents(song: try song("gp5-examples/soft-spot.gp5"), track: 0)
        let start = try #require(events.seconds(ofBar: 2, tick: 960, near: 0))
        let count = events.countIn(before: start)
        #expect(count.map(\.isFirst) == [true, false, false, false])
        for (index, click) in count.enumerated() {
            #expect(isClose(click.start, start - Double(4 - index) * 60 / 106))
        }
        #expect(PlaybackEvents().countIn(before: 0).isEmpty)
    }
}
