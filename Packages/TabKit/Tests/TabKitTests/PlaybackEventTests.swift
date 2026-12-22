import Foundation
import Testing

@testable import TabKit

/// The song as a timed list of notes (S5.1).
@Suite struct PlaybackEventTests {
    private func song(
        _ bars: [([Beat], [Beat])], tempo: Int32 = 120, signature: (Int8, Int8) = (4, 4)
    ) throws -> Song {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/new-song.gp5")))
        song.header.tempo = tempo
        let header = song.measureHeaders[0]
        song.measureHeaders = bars.indices.map { index in
            var next = header
            next.numerator = index == 0 ? signature.0 : nil
            next.denominator = index == 0 ? signature.1 : nil
            return next
        }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    /// Lengths as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver, 2 semiquaver.
    private func beat(
        _ duration: Int8, _ frets: [(string: Int, fret: Int8)], kind: UInt8 = 1,
        dotted: Bool = false, tuplet: Int32? = nil, dynamic: Int8? = 6
    ) -> Beat {
        Beat(
            isDotted: dotted, duration: duration, tuplet: tuplet,
            notes: frets.map {
                Note(
                    string: $0.string, value: NoteValue(kind: kind, fret: $0.fret), dynamic: dynamic
                )
            })
    }

    private func rest(_ duration: Int8) -> Beat { Beat(status: 2, duration: duration) }

    private func events(_ bars: [([Beat], [Beat])], signature: (Int8, Int8) = (4, 4)) throws
        -> PlaybackEvents
    {
        PlaybackEvents(song: try song(bars, signature: signature), track: 0)
    }

    private func changeTempo(_ beat: Beat, to tempo: Int32) -> Beat {
        var beat = beat
        beat.mixTableChange = MixTableChange(
            instrument: -1,
            rseInstrument: RSEInstrument(
                instrument: -1, unknown: -1, soundBank: -1, effectNumber: -1),
            levels: Array(repeating: -1, count: 6), tempoName: "", tempo: tempo, transitions: [0],
            flags: 0, wah: -1)
        return beat
    }

    private func isClose(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    // MARK: Pitch and loudness

    @Test func pitchIsTuningPlusCapoPlusFret() throws {
        var input = try song([([beat(0, [(1, 0), (6, 3)]), beat(0, [(2, 12)])], [])])
        let plain = PlaybackEvents(song: input, track: 0)
        #expect(plain.notes.map(\.pitch) == [64, 43, 71])
        #expect(plain.notes.map(\.string) == [1, 6, 2])
        #expect(plain.notes.map(\.fret) == [0, 3, 12])
        input.tracks[0].capo = 4
        input.tracks[0].tuning[5] = 38  // drop D
        #expect(PlaybackEvents(song: input, track: 0).notes.map(\.pitch) == [68, 45, 75])
    }

    @Test func loudnessIsTheStoredDynamic() throws {
        let beats = (1...8).map { beat(1, [(1, 0)], dynamic: Int8($0)) }
        #expect(
            try events([(beats, [])]).notes.map(\.velocity) == [15, 31, 47, 63, 79, 95, 111, 127])
        // A note that stores none is a plain forte, as Guitar Pro reads it.
        #expect(
            try events([([beat(-2, [(1, 0)], dynamic: nil)], [])]).notes.map(\.velocity) == [95])
    }

    @Test func deadNotesAreMarked() throws {
        let list = try events([([beat(-1, [(3, 0)], kind: 3), beat(-1, [(3, 0)])], [])])
        #expect(list.notes.map(\.isDead) == [true, false])
    }

    // MARK: Time

    @Test func lengthsFollowDotsAndTuplets() throws {
        let list = try events([
            (
                [
                    beat(0, [(1, 0)], dotted: true), beat(1, [(1, 1)]),
                    beat(1, [(1, 2)], tuplet: 3), beat(1, [(1, 3)], tuplet: 3),
                    beat(1, [(1, 4)], tuplet: 3), beat(0, [(1, 5)]),
                ], []
            )
        ])
        let starts = [0, 1.5, 2, 2 + 1.0 / 3, 2 + 2.0 / 3, 3]
        let lengths = [1.5, 0.5, 1.0 / 3, 1.0 / 3, 1.0 / 3, 1]
        try #require(list.notes.count == 6)
        for (note, (start, length)) in zip(list.notes, zip(starts, lengths)) {
            #expect(isClose(note.start, start) && isClose(note.length, length))
        }
        #expect(list.length == 4)
    }

    /// Seven in the time of four isn't a whole number of ticks: the error must not add up.
    @Test func tupletsDoNotDrift() throws {
        let bar = Array(repeating: beat(2, [(1, 0)], tuplet: 7), count: 28)
        let list = try events(Array(repeating: (bar, []), count: 50))
        #expect(list.notes.count == 1400)
        #expect(list.length == 200)
        #expect(isClose(list.notes.last?.start ?? 0, 200 - 1.0 / 7))
    }

    @Test func restsAreSilentButTakeTime() throws {
        let list = try events([([rest(0), beat(0, [(1, 0)]), rest(-1)], [])])
        #expect(list.notes.map(\.start) == [1])
        #expect(list.length == 4)
    }

    @Test func bothVoicesPlayTogetherInOrder() throws {
        let list = try events([
            (
                [beat(-1, [(1, 0)]), beat(-1, [(1, 2)])],
                [rest(0), beat(0, [(6, 0)]), beat(-1, [(5, 0)])]
            )
        ])
        #expect(list.notes.map(\.start) == [0, 1, 2, 2])
        #expect(list.notes.map(\.voice) == [0, 1, 0, 1])
        #expect(list.notes.map(\.string) == [1, 6, 1, 5])
    }

    // MARK: Held notes

    @Test func aHeldNoteMakesTheFirstOneLongerAcrossBars() throws {
        let list = try events([
            ([rest(-1), beat(-1, [(1, 5)])], [beat(-2, [(6, 0)])]),
            ([beat(-1, [(1, 0)], kind: 2), beat(0, [(1, 0)], kind: 2), beat(0, [(1, 5)])], []),
        ])
        #expect(list.notes.map(\.fret) == [0, 5, 5])
        #expect(list.notes.map(\.start) == [0, 2, 7])
        #expect(list.notes.map(\.length) == [4, 5, 1])
    }

    @Test func aHeldNoteBelongsToItsOwnVoiceAndString() throws {
        let list = try events([
            (
                [beat(-1, [(1, 5), (2, 6)]), beat(-1, [(1, 0)], kind: 2)],
                [beat(-1, [(3, 7)]), beat(-1, [(3, 0)], kind: 2)]
            )
        ])
        #expect(list.notes.map(\.string) == [1, 2, 3])
        #expect(list.notes.map(\.length) == [4, 2, 4])
    }

    @Test func aHeldNoteWithNothingBeforeItIsSilent() throws {
        let list = try events([([beat(-1, [(1, 0)], kind: 2), beat(-1, [(2, 1)])], [])])
        #expect(list.notes.map(\.string) == [2])
        // After a rest there is nothing left ringing to hold.
        let after = try events([
            ([beat(0, [(1, 3)]), rest(0), beat(-1, [(1, 0)], kind: 2)], [])
        ])
        #expect(after.notes.map(\.length) == [1])
    }

    // MARK: Bars

    @Test func aBarTakesItsTimeSignature() throws {
        var input = try song([
            ([beat(-1, [(1, 0)])], []), ([beat(0, [(1, 0)])], []), ([], []),
        ])
        input.measureHeaders[1].numerator = 6
        input.measureHeaders[1].denominator = 8
        let list = PlaybackEvents(song: input, track: 0)
        #expect(list.barStarts == [0, 4, 7])
        #expect(list.notes.map(\.start) == [0, 4])
        #expect(list.notes.map(\.bar) == [0, 1])
        #expect(list.length == 10)
    }

    @Test func aBarThatIsTooLongPlaysInFull() throws {
        let long = [beat(-2, [(1, 0)]), beat(1, [(1, 1)])]
        let list = try events([(long, []), ([beat(-2, [(1, 2)])], [])])
        #expect(list.barStarts == [0, 4.5])
        #expect(list.notes.map(\.start) == [0, 4, 4.5])
    }

    // MARK: Tempo

    @Test func secondsFollowTheTempo() throws {
        let list = try events([([beat(-2, [(1, 0)])], [])])
        #expect(list.tempos == [.init(start: 0, bpm: 120)])
        #expect(isClose(list.seconds(at: 0), 0) && isClose(list.seconds(at: 3), 1.5))
    }

    @Test func aTempoChangeStartsAtItsBeat() throws {
        let bar = [beat(-1, [(1, 0)]), changeTempo(beat(-1, [(1, 0)]), to: 60)]
        let list = PlaybackEvents(
            song: try song([(bar, []), ([beat(-2, [(1, 0)])], [])]), track: 0)
        #expect(list.tempos == [.init(start: 0, bpm: 120), .init(start: 2, bpm: 60)])
        #expect(isClose(list.seconds(at: 2), 1))
        #expect(isClose(list.seconds(at: 3), 2))
        #expect(isClose(list.seconds(at: 8), 7))
    }

    @Test func aTempoChangeOnARestOrTheFirstBeatCounts() throws {
        let bar = [changeTempo(rest(-1), to: 90), changeTempo(rest(-1), to: 100)]
        #expect(
            try events([(bar, [])]).tempos == [.init(start: 0, bpm: 90), .init(start: 2, bpm: 100)])
    }

    /// A damaged file can hold any number; playback must still have a tempo.
    @Test func impossibleTemposAreIgnored() throws {
        let bar = [beat(-1, [(1, 0)]), changeTempo(beat(-1, [(1, 0)]), to: 0)]
        let list = PlaybackEvents(song: try song([(bar, [])], tempo: 0), track: 0)
        #expect(list.tempos == [.init(start: 0, bpm: 120)])
        #expect(list.seconds(at: 4) == 2)
    }

    // MARK: Real songs

    @Test func softSpotSlowsDownAtTheEnd() throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let list = PlaybackEvents(song: song, track: 0)
        #expect(list.tempos.map(\.bpm) == [106, 99, 83])
        try #require(list.barStarts.count == 89 && list.tempos.count == 3)
        #expect(list.tempos.map(\.start) == [0, list.barStarts[87], list.barStarts[88]])
        // Bar 1: B on the A string (fret 10) and D♯ on the B string (fret 12), capo 4.
        #expect(list.notes.prefix(2).map(\.pitch).sorted() == [59, 75])
    }

    @Test(arguments: RepoFiles.allFixtures)
    func everyStruckNoteIsPlayedOnceInsideTheSong(path: String) throws {
        let song = try GP5.read(Array(RepoFiles.data(path)))
        for index in song.tracks.indices {
            let list = PlaybackEvents(song: song, track: index)
            let struck = song.tracks[index].measures.flatMap(\.voices).flatMap(\.beats)
                .filter { $0.status != 0 && $0.status != 2 }.flatMap(\.notes)
                .filter { $0.value.map { $0.kind != 2 } ?? false }
            #expect(list.notes.count == struck.count)
            #expect(list.notes.allSatisfy { $0.length > 0 && $0.start + $0.length <= list.length })
            #expect(list.notes.map(\.start) == list.notes.map(\.start).sorted())
        }
    }

    @Test func aTrackThatIsNotThereIsEmpty() throws {
        let list = PlaybackEvents(song: try song([([beat(0, [(1, 0)])], [])]), track: 9)
        #expect(list.notes.isEmpty)
    }

    // MARK: The readable list

    @Test func theListReadsInPlainWords() throws {
        var input = try song([
            ([beat(0, [(1, 3)]), beat(0, [(2, 1)], kind: 3), beat(-1, [(6, 0)], dynamic: 3)], [])
        ])
        input.tracks[0].capo = 2
        let lines = PlaybackEvents.text(input, track: 0).split(separator: "\n").map(String.init)
        #expect(
            lines == [
                "Untitled",
                "  1 bar, 3 notes, lasts 0:02.000, capo 2, tempo 120",
                "  time      beat   voice   string  fret  pitch  length            loudness",
                "bar 1",
                "  0:00.000  1      melody  e       3     A4     0.500 s (1)       f",
                "  0:00.500  2      melody  B       1     dead   0.500 s (1)       f",
                "  0:01.000  3      melody  E       0     F#2    1.000 s (2)       p",
            ])
    }

    @Test func theListShowsTempoChanges() throws {
        let bar = [beat(-1, [(1, 0)]), changeTempo(beat(-1, [(1, 0)]), to: 60)]
        let text = PlaybackEvents.text(try song([(bar, [])]), track: 0)
        #expect(text.contains("\n  0:01.000  tempo 60\n  0:01.000  3  "))
    }
}
