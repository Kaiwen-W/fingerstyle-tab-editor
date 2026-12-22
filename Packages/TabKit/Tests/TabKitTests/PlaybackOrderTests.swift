import Foundation
import Testing

@testable import TabKit

/// Repeats, endings and jumps play the bars in the right order (S5.2).
@Suite struct PlaybackOrderTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var bars: Int
        /// Bar numbers from 1.
        var opens: [Int] = []
        /// Bar: how often the passage is played.
        var closes: [Int: Int8] = [:]
        /// Bar: endings as a bitmask (1st = 1, 2nd = 2, 1st and 2nd = 3).
        var endings: [Int: UInt8] = [:]
        var directions: [SongDirection: Int] = [:]
        var order: [Int]
        var testDescription: String { name }
    }

    static let cases: [Case] = [
        // Repeats
        Case(name: "nothing", bars: 3, order: [1, 2, 3]),
        Case(name: "repeat", bars: 4, opens: [2], closes: [3: 2], order: [1, 2, 3, 2, 3, 4]),
        Case(name: "repeat-3", bars: 3, opens: [2], closes: [2: 3], order: [1, 2, 2, 2, 3]),
        Case(name: "repeat-no-start", bars: 3, closes: [2: 2], order: [1, 2, 1, 2, 3]),
        Case(
            name: "repeat-second-no-start", bars: 4, closes: [2: 2, 3: 2],
            order: [1, 2, 1, 2, 3, 3, 4]),
        Case(
            name: "two-repeats", bars: 5, opens: [1, 4], closes: [2: 2, 4: 2],
            order: [1, 2, 1, 2, 3, 4, 4, 5]),
        Case(name: "start-without-end", bars: 3, opens: [2], order: [1, 2, 3]),
        // Endings
        Case(
            name: "endings", bars: 5, opens: [1], closes: [3: 2], endings: [3: 1, 4: 2],
            order: [1, 2, 3, 1, 2, 4, 5]),
        Case(
            name: "endings-long", bars: 7, opens: [2], closes: [4: 2],
            endings: [3: 1, 4: 1, 5: 2, 6: 2], order: [1, 2, 3, 4, 2, 5, 6, 7]),
        // Some files number only an ending's first bar; it runs to its repeat sign.
        Case(
            name: "endings-first-bar-only", bars: 6, opens: [1], closes: [3: 2],
            endings: [2: 1, 4: 2], order: [1, 2, 3, 1, 4, 5, 6]),
        Case(
            name: "endings-three", bars: 5, opens: [1], closes: [2: 2, 3: 2],
            endings: [2: 1, 3: 2, 4: 4], order: [1, 2, 1, 3, 1, 4, 5]),
        Case(
            name: "endings-shared", bars: 4, opens: [1], closes: [2: 3], endings: [2: 3, 3: 4],
            order: [1, 2, 1, 2, 1, 3, 4]),
        Case(
            name: "endings-then-repeat", bars: 7, opens: [1, 5], closes: [2: 2, 6: 2],
            endings: [2: 1, 3: 2], order: [1, 2, 1, 3, 4, 5, 6, 5, 6, 7]),
        // Jumps
        Case(
            name: "dc", bars: 3, directions: [.daCapo: 2], order: [1, 2, 1, 2, 3]),
        Case(
            name: "dc-al-fine", bars: 4, directions: [.fine: 2, .daCapoAlFine: 4],
            order: [1, 2, 3, 4, 1, 2]),
        Case(
            name: "ds-al-fine", bars: 5,
            directions: [.segno: 2, .fine: 3, .dalSegnoAlFine: 5], order: [1, 2, 3, 4, 5, 2, 3]),
        Case(
            name: "ds-al-coda", bars: 6,
            directions: [.segno: 2, .toCoda: 3, .dalSegnoAlCoda: 4, .coda: 5],
            order: [1, 2, 3, 4, 2, 3, 5, 6]),
        Case(
            name: "dc-al-coda", bars: 5,
            directions: [.toCoda: 1, .daCapoAlCoda: 3, .coda: 4], order: [1, 2, 3, 1, 4, 5]),
        Case(
            name: "dss-al-double-coda", bars: 6,
            directions: [
                .segnoSegno: 2, .toDoubleCoda: 3, .dalSegnoSegnoAlDoubleCoda: 4, .doubleCoda: 6,
            ], order: [1, 2, 3, 4, 2, 3, 6]),
        // Jumps and repeats together
        Case(
            name: "ds-after-repeat", bars: 5, opens: [2], closes: [3: 2],
            directions: [.segno: 2, .fine: 4, .dalSegnoAlFine: 5],
            order: [1, 2, 3, 2, 3, 4, 5, 2, 3, 4]),
        Case(
            name: "ds-takes-last-ending", bars: 6, opens: [1], closes: [2: 2],
            endings: [2: 1, 3: 2], directions: [.segno: 1, .fine: 4, .dalSegnoAlFine: 6],
            order: [1, 2, 1, 3, 4, 5, 6, 1, 3, 4]),
        Case(
            name: "repeat-ends-at-the-jump", bars: 3, opens: [2], closes: [3: 2],
            directions: [.fine: 1, .daCapoAlFine: 3], order: [1, 2, 3, 2, 3, 1]),
        Case(
            name: "repeat-in-the-coda", bars: 6, opens: [5], closes: [5: 2],
            directions: [.segno: 1, .toCoda: 2, .dalSegnoAlCoda: 4, .coda: 5],
            order: [1, 2, 3, 4, 1, 2, 5, 5, 6]),
        // Signs that lead nowhere
        Case(name: "ds-without-segno", bars: 3, directions: [.dalSegno: 2], order: [1, 2, 3]),
        Case(
            name: "al-coda-without-coda", bars: 3, directions: [.toCoda: 1, .daCapoAlCoda: 2],
            order: [1, 2, 1, 2, 3]),
        Case(
            name: "signs-only", bars: 4, directions: [.segno: 1, .toCoda: 2, .fine: 3, .coda: 4],
            order: [1, 2, 3, 4]),
    ]

    /// Every bar holds one semibreve, at a fret that tells the bars apart.
    static func song(_ wanted: Case) throws -> Song {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/new-song.gp5")))
        let plain = song.measureHeaders[0]
        song.measureHeaders = (1...wanted.bars).map { bar in
            var header = plain
            if bar > 1 {
                (header.numerator, header.denominator, header.beams) = (nil, nil, [])
                header.keyChange = nil
            }
            header.isRepeatOpen = wanted.opens.contains(bar)
            header.repeatClose = wanted.closes[bar]
            header.repeatAlternative = wanted.endings[bar]
            return header
        }
        for (direction, bar) in wanted.directions {
            song.header.directions[direction.rawValue] = Int16(bar)
        }
        song.tracks[0].measures = (1...wanted.bars).map { bar in
            Measure(
                voices: [
                    Voice(beats: [
                        Beat(
                            duration: -2,
                            notes: [
                                Note(
                                    string: 1, value: NoteValue(kind: 1, fret: Int8(bar)),
                                    dynamic: 6)
                            ])
                    ]), Voice(beats: [Beat(status: 0)]),
                ], lineBreak: 0)
        }
        return song
    }

    @Test(arguments: cases) func barsPlayInOrder(_ wanted: Case) throws {
        let song = try Self.song(wanted)
        #expect(PlaybackOrder.bars(of: song).map { $0 + 1 } == wanted.order)
        let events = PlaybackEvents(song: song, track: 0)
        #expect(events.notes.map(\.fret) == wanted.order)
        #expect(events.length == Double(wanted.order.count * 4))
        // Kept so that MuseScore's playback can be compared with ours.
        let file = RepoFiles.url("out/s52/cases/\(wanted.name).gp5")
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(GP5.write(song)).write(to: file)
    }

    @Test func theStructureFixturePlaysInOrder() throws {
        let song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/structure.gp5")))
        #expect(PlaybackOrder.text(song) == "1 2 3 2 4 5 6 2 4")
        for path in RepoFiles.realExamples {
            let real = try GP5.read(Array(RepoFiles.data(path)))
            #expect(PlaybackOrder.bars(of: real) == Array(real.measureHeaders.indices))
        }
    }

    /// Damaged files can ask for anything; the list must stay a sensible size.
    @Test func absurdRepeatsEnd() throws {
        var song = try Self.song(Case(name: "", bars: 40, order: []))
        for bar in 0..<40 { song.measureHeaders[bar].repeatClose = 127 }
        for place in song.header.directions.indices {
            song.header.directions[place] = Int16(place + 20)
        }
        #expect(PlaybackOrder.bars(of: song).count <= PlaybackOrder.limit)
        for count in [Int8(-5), 0, 1] {
            song = try Self.song(Case(name: "", bars: 2, closes: [1: count], order: []))
            #expect(PlaybackOrder.text(song) == "1 1 2")
        }
        song.header.directions = [900, -3]
        #expect(PlaybackOrder.text(song) == "1 1 2")
    }

    // MARK: Time, tempo and held notes across a jump

    private func setTempo(_ tempo: Int32, bar: Int, in song: inout Song) {
        song.tracks[0].measures[bar - 1].voices[0].beats[0].mixTableChange = MixTableChange(
            instrument: -1,
            rseInstrument: RSEInstrument(
                instrument: -1, unknown: -1, soundBank: -1, effectNumber: -1),
            levels: Array(repeating: -1, count: 6), tempoName: "", tempo: tempo, transitions: [0],
            flags: 0, wah: -1)
    }

    @Test func goingBackReturnsToTheTempoWrittenThere() throws {
        var song = try Self.song(Self.cases[1])  // 1 2 3 2 3 4
        setTempo(60, bar: 3, in: &song)
        let events = PlaybackEvents(song: song, track: 0)
        #expect(events.order == [0, 1, 2, 1, 2, 3])
        #expect(events.barStarts == [0, 4, 8, 12, 16, 20])
        #expect(
            events.tempos == [
                .init(start: 0, bpm: 120), .init(start: 8, bpm: 60), .init(start: 12, bpm: 120),
                .init(start: 16, bpm: 60),
            ])
        #expect(events.seconds(at: 24) == 2 + 2 + 4 + 2 + 4 + 4)
    }

    /// A rit. in the 1st ending doesn't slow down the 2nd.
    @Test func skippingAnEndingSkipsItsTempo() throws {
        var song = try Self.song(Self.cases[7])  // 1 2 3 1 2 4 5
        setTempo(60, bar: 3, in: &song)
        let events = PlaybackEvents(song: song, track: 0)
        #expect(events.tempos.map(\.bpm) == [120, 60, 120])
        #expect(events.tempos.map(\.start) == [0, 8, 12])
    }

    private func hold(_ bar: Int, in song: inout Song) {
        song.tracks[0].measures[bar - 1].voices[0].beats[0].notes[0].value = NoteValue(
            kind: 2, fret: 0)
    }

    /// Bar 2 holds bar 1's note. Coming back from bar 3 there is nothing to hold, so it is plucked.
    @Test func aHeldNoteIsPluckedWhenARepeatComesBackToIt() throws {
        var song = try Self.song(Self.cases[1])  // 1 2 3 2 3 4
        hold(2, in: &song)
        let notes = PlaybackEvents(song: song, track: 0).notes
        #expect(notes.map(\.fret) == [1, 3, 1, 3, 4])
        #expect(notes.map(\.length) == [8, 4, 4, 4, 4])
        #expect(notes.map(\.start) == [0, 8, 12, 16, 20])
    }

    /// The 2nd ending holds on when the note ringing into it is the one it was written to hold.
    @Test func aHeldNoteRingsIntoTheSecondEnding() throws {
        var song = try Self.song(Self.cases[7])  // 1 2 3 1 2 4 5
        song.tracks[0].measures[2].voices[0].beats[0].notes[0].value?.fret = 2
        hold(4, in: &song)
        let notes = PlaybackEvents(song: song, track: 0).notes
        #expect(notes.map(\.fret) == [1, 2, 2, 1, 2, 5])
        #expect(notes.map(\.length) == [4, 4, 4, 4, 8, 4])
    }

    @Test func theListSaysWhichTimeABarIsPlayed() throws {
        let text = PlaybackEvents.text(try Self.song(Self.cases[1]), track: 0)
        #expect(text.contains("  4 bars (6 as played), 6 notes, lasts 0:12.000, tempo 120\n"))
        #expect(
            text.split(separator: "\n").filter { $0.hasPrefix("bar") }.map(String.init) == [
                "bar 1", "bar 2", "bar 3", "bar 2 (2nd time)", "bar 3 (2nd time)", "bar 4",
            ])
    }
}
