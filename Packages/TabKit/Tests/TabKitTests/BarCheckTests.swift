import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Bars that don't add up to their time signature (S3.4).
@Suite struct BarCheckTests {
    private func song(
        _ voice1: [Beat], _ voice2: [Beat] = [], signature: (Int8, Int8) = (4, 4)
    ) throws -> Song {
        var input = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        input.measureHeaders = Array(input.measureHeaders.prefix(1))
        input.measureHeaders[0].numerator = signature.0
        input.measureHeaders[0].denominator = signature.1
        input.tracks[0].measures = [
            Measure(voices: [Voice(beats: voice1), Voice(beats: voice2)], lineBreak: 0)
        ]
        return input
    }

    private func rest(_ duration: Int8, dotted: Bool = false, tuplet: Int32? = nil) -> Beat {
        Beat(isDotted: dotted, status: 2, duration: duration, tuplet: tuplet)
    }

    private func texts(
        _ voice1: [Beat], _ voice2: [Beat] = [], signature: (Int8, Int8) = (4, 4)
    ) throws -> [String] {
        let check = BarCheck(song: try song(voice1, voice2, signature: signature), track: 0)
        return (check.problems[0] ?? []).map(\.text)
    }

    @Test(arguments: RepoFiles.allFixtures)
    func noBarOfAnyRealSongOrFixtureIsFlagged(path: String) throws {
        let song = try GP5.read(Array(RepoFiles.data(path)))
        for track in song.tracks.indices {
            #expect(BarCheck(song: song, track: track).problems.isEmpty)
        }
        // And the check does look at them: one longer note is found.
        guard path.hasPrefix("gp5-examples") else { return }
        var longer = song
        longer.tracks[0].measures[4].voices[0].beats[0].duration = -2
        #expect(BarCheck(song: longer, track: 0).problems.keys.sorted() == [4])
    }

    @Test func amountsAreInBeats() throws {
        #expect(try texts([rest(0), rest(-1), rest(0), rest(1)]) == ["½ beat too long"])
        #expect(try texts([rest(-1), rest(0)]) == ["1 beat missing"])
        #expect(try texts([rest(-2), rest(0, dotted: true)]) == ["1½ beats too long"])
        #expect(try texts([rest(0), rest(0)]) == ["2 beats missing"])
        #expect(try texts([rest(-2), rest(4)]) == ["1/16 beat too long"])
        #expect(try texts([rest(-1, dotted: true), rest(1, tuplet: 3)]) == ["⅔ beat missing"])
        // A quaver is the beat in 6/8.
        #expect(
            try texts([rest(0, dotted: true), rest(0)], signature: (6, 8)) == ["1 beat missing"])
    }

    /// 7 quavers in the time of 4 don't divide into whole ticks; they still fill their bar.
    @Test(arguments: [Int32(3), 5, 6, 7, 9, 10, 11, 12, 13])
    func fullTupletsAddUpExactly(count: Int32) throws {
        let times = Beat(tuplet: count).tupletRatio.times
        let group = Array(repeating: rest(times == 2 ? 1 : 2, tuplet: count), count: Int(count))
        let filler: [Beat] = times == 8 ? [rest(-1)] : [rest(-1), rest(0)]
        #expect(try texts(group + filler) == [])
        #expect(try !texts(Array(group.dropLast()) + filler).isEmpty)
    }

    @Test func eachVoiceIsCheckedAndAnEmptyOneIsFine() throws {
        #expect(try texts([rest(-2)], [Beat(status: 0)]) == [])
        #expect(try texts([], []) == [])
        let check = BarCheck(song: try song([rest(-2), rest(1)], [rest(-1)]), track: 0)
        let found = check.problems[0] ?? []
        #expect(found.map(\.voice) == [0, 1])
        #expect(found.map(\.isTooLong) == [true, false])
        #expect(found.map(\.badge) == ["+½", "−2"])
    }

    @Test func theRulerKnowsEachBeatsShare() throws {
        let fill = try #require(
            BarCheck.fill(
                song: try song([rest(-1), rest(0, dotted: true), Beat(duration: 0)]), track: 0,
                bar: 0, voice: 0))
        #expect(fill.beatsInBar == 4)
        #expect(fill.pieces.map(\.start) == [0, 2, 3.5])
        #expect(fill.pieces.map(\.length) == [2, 1.5, 1])
        #expect(fill.pieces.map(\.isRest) == [true, true, false])
        #expect(fill.total == 4.5)
        #expect(fill.problem?.text == "½ beat too long")
        #expect(BarCheck.fill(song: try song([rest(-2)]), track: 0, bar: 0, voice: 1) == nil)
    }

    @Test func theStatusBarSaysSoForTheCursorsVoice() throws {
        let map = CursorMap(song: try song([rest(-2), rest(1)], [rest(-2)]), track: 0)
        #expect(map.status(map.start).hasSuffix("· Semibreve rest · This bar: ½ beat too long"))
        #expect(map.status(map.moved(map.start, .otherVoice)).hasSuffix("· Semibreve rest"))
    }

    // MARK: Room for the words or the ruler

    @Test(arguments: RhythmStyle.allCases)
    func aWarningRowAddsRoomOnlyToItsOwnLine(rhythm: RhythmStyle) throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let plain = TabLayout(song: song, track: 0, width: 760, rhythm: rhythm)
        let layout = TabLayout(
            song: song, track: 0, width: 760, rhythm: rhythm, warningRows: [1: 14, 2: 26])
        try #require(layout.lines.count == plain.lines.count && layout.lines.count > 2)
        #expect(plain.lines.allSatisfy { $0.warningRow == nil })
        let row = try #require(layout.lines[0].warningRow)
        #expect(row.upperBound - row.lowerBound == 26)
        #expect(layout.lines[0].height == plain.lines[0].height + 26)
        #expect(layout.lines[1].height == plain.lines[1].height)
        #expect(layout.lines[1].warningRow == nil)
        // Nothing is drawn in the row: words above it stay above, everything else is below.
        let line = layout.lines[0]
        #expect(
            line.rhythm.stems.allSatisfy { $0.top >= row.upperBound || $0.bottom <= row.lowerBound }
        )
        #expect(
            line.labels.allSatisfy {
                !($0.frame.maxY > row.lowerBound && $0.frame.minY < row.upperBound)
            })
        #expect(
            line.techniques.texts.allSatisfy {
                !($0.frame.maxY > row.lowerBound && $0.frame.minY < row.upperBound)
            })
    }

    /// Quavers past the end of the bar are still beamed in pairs, as before it.
    @Test func beamsGoOnBeatByBeatPastTheEnd() throws {
        let quaver = Beat(duration: 1, notes: [Note(string: 1, value: NoteValue(kind: 1, fret: 3))])
        let layout = TabLayout(
            song: try song(Array(repeating: quaver, count: 14)), track: 0, width: 760,
            rhythm: .aboveAndBelow)
        #expect(layout.lines.first?.rhythm.beams.count == 7)
    }

    /// A bar far too long still draws every beat, in order, without numbers on top of each other.
    @Test func anOverfullBarIsStillReadable() throws {
        let beats = (0..<12).map { index in
            Beat(
                duration: 0,
                notes: [Note(string: 1, value: NoteValue(kind: 1, fret: Int8(index)))])
        }
        let layout = TabLayout(
            song: try song(beats), track: 0, width: 760, rhythm: .aboveAndBelow)
        let bar = try #require(layout.lines.first?.bars.first)
        #expect(bar.notes.count == 12)
        #expect(zip(bar.notes, bar.notes.dropFirst()).allSatisfy { $0.frame.maxX < $1.frame.minX })
        #expect(bar.notes.allSatisfy { $0.frame.maxX < bar.right })
    }

    // MARK: The warning after saving

    /// Soft Spot with the first note of these bars (0-based) made a semibreve.
    private func tooLong(_ bars: [Int], voice: Int = 0) throws -> Song {
        var song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        for bar in bars { song.tracks[0].measures[bar].voices[voice].beats[0].duration = -2 }
        return song
    }

    @Test func savingWarnsAboutBarsThatAreTooLong() throws {
        #expect(BarCheck.tooLongWarning(for: try tooLong([])) == nil)
        #expect(
            BarCheck.tooLongWarning(for: try tooLong([1]))
                == "Bar 2 is too long, so MuseScore won't open this file.")
        #expect(
            BarCheck.tooLongWarning(for: try tooLong([1], voice: 1))
                == "Bar 2 is too long, so MuseScore won't open this file.")
        #expect(
            BarCheck.tooLongWarning(for: try tooLong([4, 1]))
                == "Bars 2 and 5 are too long, so MuseScore won't open this file.")
        #expect(
            BarCheck.tooLongWarning(for: try tooLong([1, 4, 5]))
                == "Bars 2, 5 and 6 are too long, so MuseScore won't open this file.")
        #expect(
            BarCheck.tooLongWarning(for: try tooLong([1, 4, 5, 6]))
                == "4 bars are too long, starting with bar 2, so MuseScore won't open this file.")
    }

    @Test func savingSaysNothingAboutBarsThatAreTooShort() throws {
        #expect(BarCheck.tooLongWarning(for: try song([rest(0)])) == nil)
    }

    /// The bar may be in a track that isn't on screen.
    @Test func theSavingWarningNamesTheTrackWhenThereAreSeveral() throws {
        var song = try tooLong([1])
        var other = try tooLong([]).tracks[0]
        other.name = "Second guitar"
        song.tracks.append(other)
        #expect(
            BarCheck.tooLongWarning(for: song)
                == "Bar 2 of Steel guitar is too long, so MuseScore won't open this file.")
        song.tracks[1].measures[1].voices[0].beats[0].duration = -2
        #expect(
            BarCheck.tooLongWarning(for: song)
                == "Bar 2 is too long in 2 tracks, so MuseScore won't open this file.")
        song.tracks[1].measures[4].voices[0].beats[0].duration = -2
        #expect(
            BarCheck.tooLongWarning(for: song)
                == "Bars 2 and 5 are too long, so MuseScore won't open this file.")
    }
}
