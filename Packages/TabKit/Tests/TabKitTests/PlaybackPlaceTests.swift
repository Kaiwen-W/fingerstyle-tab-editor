import Foundation
import Testing

@testable import TabKit

/// Which bar and beat is heard when, and back (S5.4).
@Suite struct PlaybackPlaceTests {
    /// Bars of four crotchets; `repeats` are bars that end a repeat (from the start).
    private func events(bars: Int, repeatAfter: Int? = nil, slowBar: Int? = nil) throws
        -> PlaybackEvents
    {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/new-song.gp5")))
        song.header.tempo = 120
        var header = song.measureHeaders[0]
        (header.numerator, header.denominator) = (4, 4)
        song.measureHeaders = (0..<bars).map { index in
            var next = header
            if index > 0 { (next.numerator, next.denominator, next.keyChange) = (nil, nil, nil) }
            if index == repeatAfter { next.repeatClose = 1 }
            return next
        }
        song.tracks[0].measures = (0..<bars).map { bar in
            var beats = (0..<4).map { _ in
                Beat(
                    duration: 0,
                    notes: [Note(string: 1, value: NoteValue(kind: 1, fret: 3), dynamic: 6)])
            }
            if bar == slowBar {
                beats[0].mixTableChange = MixTableChange(
                    instrument: -1,
                    rseInstrument: RSEInstrument(
                        instrument: -1, unknown: -1, soundBank: -1, effectNumber: -1),
                    levels: Array(repeating: -1, count: 6), tempoName: "", tempo: 60,
                    transitions: [0], flags: 0, wah: -1)
            }
            return Measure(voices: [Voice(beats: beats), Voice(beats: [])], lineBreak: 0)
        }
        return PlaybackEvents(song: song, track: 0)
    }

    private func isClose(_ a: Double?, _ b: Double) -> Bool { abs((a ?? .infinity) - b) < 1e-6 }

    @Test func aMomentIsInABarAndTick() throws {
        let events = try events(bars: 3)
        #expect(events.place(at: 0) == .init(index: 0, bar: 0, tick: 0))
        let place = try #require(events.place(at: 2.75))
        #expect(place.bar == 1 && place.index == 1 && isClose(place.tick, 1440))
        // Before the start and after the end: the first and last moments.
        #expect(events.place(at: -1) == .init(index: 0, bar: 0, tick: 0))
        let end = try #require(events.place(at: 99))
        #expect(end.bar == 2 && isClose(end.tick, 3840))
    }

    @Test func aTempoChangeCounts() throws {
        let events = try events(bars: 3, slowBar: 1)
        let place = try #require(events.place(at: 2 + 1.5))
        #expect(place.bar == 1 && isClose(place.tick, 1440))
        #expect(isClose(events.seconds(ofBar: 2, tick: 960, near: 0), 7))
    }

    @Test func aRepeatedBarIsPlayedAtTheTimeNearest() throws {
        let events = try events(bars: 3, repeatAfter: 1)
        #expect(events.order == [0, 1, 0, 1, 2])
        #expect(isClose(events.seconds(ofBar: 0, tick: 960, near: 0), 0.5))
        #expect(isClose(events.seconds(ofBar: 0, tick: 960, near: 2), 4.5))
        #expect(isClose(events.seconds(ofBar: 0, tick: 960, near: 4), 4.5))
        #expect(isClose(events.seconds(ofBar: 1, tick: 0, near: 2), 6))  // later, when as near
        #expect(events.place(at: 4.5) == .init(index: 2, bar: 0, tick: 960))
        #expect(events.seconds(ofBar: 7, tick: 0, near: 0) == nil)
    }

    /// Every beat of the real songs comes back from its own time.
    @Test(arguments: ["soft-spot", "no-punctuation"])
    func everyBeatIsFoundAgain(name: String) throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/\(name).gp5")))
        let performance = PlaybackPerformance(song: song, track: 0)
        let events = performance.events
        #expect(!events.order.isEmpty)
        for (index, bar) in events.order.enumerated() {
            // Some bars are short: only the ticks they have.
            let length = events.ticks(ofPlayedBar: index)
            #expect(length >= 1920)
            for tick in [0, 480, 1440, 2879] where Double(tick) < length {
                let time = try #require(events.seconds(ofBar: bar, tick: tick, near: index))
                let place = try #require(events.place(at: time))
                #expect(place.bar == bar && place.index == index)
                #expect(abs(place.tick - Double(tick)) < 0.001)
            }
        }
        // Each sound knows the beat it is written in.
        for sound in performance.sounds where !sound.isGrace {
            let written = events.order.indices.contains {
                events.order[$0] == sound.bar
                    && abs(
                        events.seconds(at: events.barStarts[$0] + Double(sound.tick) / 960)
                            - sound.start) < 0.13
            }
            #expect(written)
        }
    }
}
