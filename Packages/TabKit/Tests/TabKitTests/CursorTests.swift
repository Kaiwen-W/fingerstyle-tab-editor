import CoreGraphics
import Foundation
import TabRender
import Testing

@testable import TabKit

/// The editing cursor (S3.1): it steps through every moment either voice starts a beat, takes the
/// voice of the number it lands on, and never adds anything to the song.
@Suite struct CursorTests {
    private func softSpot() throws -> Song {
        try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
    }

    /// Soft Spot's first bars replaced by `bars`, each given as (voice 1 beats, voice 2 beats).
    private func song(_ bars: [([Beat], [Beat])]) throws -> Song {
        var input = try softSpot()
        input.measureHeaders = Array(input.measureHeaders.prefix(bars.count))
        input.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: $1)])
        }
        return input
    }

    private func note(_ string: Int, _ fret: Int8, held: Bool = false) -> Note {
        Note(string: string, value: NoteValue(kind: held ? 2 : 1, fret: fret))
    }

    /// Duration as stored: -1 half, 0 quarter, 1 eighth.
    private func beat(_ duration: Int8, _ notes: Note..., dotted: Bool = false) -> Beat {
        Beat(isDotted: dotted, duration: duration, notes: notes)
    }

    private func rest(_ duration: Int8) -> Beat {
        Beat(status: 2, duration: duration)
    }

    /// How GP5 stores a voice with nothing in it.
    private let emptyVoice = [Beat(status: 0)]

    private func at(_ bar: Int, _ tick: Int, string: Int = 1, voice: Int, beat: Int?) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat)
    }

    // MARK: Moving through moments

    @Test func startsAtTheFirstMomentOnTheTopStringInVoice1() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        #expect(map.barCount == 89)
        #expect(map.start == at(0, 0, voice: 0, beat: 0))
    }

    @Test func everyMomentInEitherVoiceIsAStop() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        // Bar 1: voice 1 starts beats at 0, 1920 (a rest), 2400 and 2880; voice 2 at 0, 480,
        // 960, 1920, 2400, 2880 and 3360. Nothing starts at 1440.
        #expect(map.moments(inBar: 0) == [0, 480, 960, 1920, 2400, 2880, 3360])
        #expect(map.moments(inBar: 1) == [0, 480, 960, 1440, 1920, 2400, 2880, 3360])
    }

    @Test func rightStepsThroughEveryMomentAndFollowsTheNumbersVoice() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        var cursor = map.start
        var visited: [TabCursor] = []
        for _ in 0..<8 {
            cursor = map.moved(cursor, .nextMoment)
            visited.append(cursor)
        }
        #expect(
            visited == [
                at(0, 480, voice: 1, beat: 1),  // nothing on e: only voice 2 starts a beat here
                at(0, 960, voice: 1, beat: 2),
                at(0, 1920, voice: 1, beat: 3),  // both voices start here: keeps voice 2
                at(0, 2400, voice: 0, beat: 2),  // voice 1's 5 on the e string
                at(0, 2880, voice: 0, beat: 3),  // voice 1's 7
                at(0, 3360, voice: 1, beat: 6),
                at(1, 0, voice: 0, beat: 0),  // next bar, voice 1's 3
                at(1, 480, voice: 0, beat: 1),
            ])
        // And back again, across the bar line.
        #expect(map.moved(visited[6], .previousMoment) == visited[5])
        #expect(map.moved(visited[1], .previousMoment) == visited[0])
    }

    @Test func movesStopAtTheEndsOfTheSongAndAddNothing() throws {
        let song = try softSpot()
        let map = CursorMap(song: song, track: 0)
        #expect(map.moved(map.start, .previousMoment) == map.start)
        let end = map.moved(map.start, .songEnd)
        #expect(end.bar == 88)
        #expect(end.tick == map.moments(inBar: 88).last)
        #expect(map.moved(end, .nextMoment) == end)
        #expect(map.moved(end, .songStart) == map.start)
        #expect(map.moved(map.start, .previousBar) == map.start)
        #expect(map.moved(end, .nextBar) == end)
        #expect(map.barCount == song.tracks[0].measures.count)
    }

    // MARK: Strings and the follow-the-number rule

    @Test func upAndDownChangeStringFollowTheNumberAndStopAtEAndE() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        let onSeven = at(0, 2880, voice: 0, beat: 3)  // voice 1's 7 on e
        // Below it, voice 2's open B string.
        #expect(map.moved(onSeven, .stringDown) == at(0, 2880, string: 2, voice: 1, beat: 5))
        #expect(map.moved(onSeven, .stringUp) == onSeven)
        var cursor = onSeven
        for _ in 0..<5 { cursor = map.moved(cursor, .stringDown) }
        #expect(cursor.string == 6)
        #expect(map.moved(cursor, .stringDown) == cursor)
        // At the bar's start the B string's 12 is voice 1's.
        #expect(map.moved(map.start, .stringDown) == at(0, 0, string: 2, voice: 0, beat: 0))
    }

    @Test func voice1WinsWhenBothVoicesPlayTheSameString() throws {
        let map = CursorMap(
            song: try song([([beat(-2, note(3, 5))], [beat(-2, note(3, 7))])]), track: 0)
        #expect(
            map.cursor(bar: 0, tick: 0, string: 3, voice: 1)
                == at(0, 0, string: 3, voice: 0, beat: 0))
    }

    @Test func anEmptySlotKeepsTheVoiceIfItStartsABeatThereElseTakesTheOther() throws {
        let map = CursorMap(
            song: try song([
                (
                    [beat(-1, note(1, 0)), beat(-1, note(1, 2))],
                    [
                        beat(0, note(6, 0)), beat(0, note(6, 1)), beat(0, note(6, 2)),
                        beat(0, note(6, 3)),
                    ]
                )
            ]), track: 0)
        // The G string is empty everywhere.
        #expect(
            map.cursor(bar: 0, tick: 0, string: 3, voice: 1)
                == at(0, 0, string: 3, voice: 1, beat: 0))
        #expect(
            map.cursor(bar: 0, tick: 0, string: 3, voice: 0)
                == at(0, 0, string: 3, voice: 0, beat: 0))
        #expect(
            map.cursor(bar: 0, tick: 960, string: 3, voice: 0)
                == at(0, 960, string: 3, voice: 1, beat: 1))
        #expect(
            map.cursor(bar: 0, tick: 1920, string: 3, voice: 0)
                == at(0, 1920, string: 3, voice: 0, beat: 1))
    }

    @Test func heldNotesAreHiddenSoTheyDoNotDecideTheVoice() throws {
        // Voice 1 holds its 5 into the second beat, where voice 2 plays a 3 on the same string.
        let map = CursorMap(
            song: try song([
                (
                    [beat(0, note(1, 5)), beat(0, note(1, 5, held: true)), beat(-1, note(1, 0))],
                    [rest(0), beat(0, note(1, 3)), rest(-1)]
                )
            ]), track: 0)
        #expect(map.cursor(bar: 0, tick: 960, string: 1, voice: 0) == at(0, 960, voice: 1, beat: 1))
    }

    // MARK: Choosing a voice

    @Test func voiceKeysLandOnTheSoundingBeatAndMoveBackToWhereItStarts() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        let inBass = at(0, 960, voice: 1, beat: 2)
        // Voice 1's half note sounding here started at the bar's start.
        #expect(map.moved(inBass, .otherVoice) == at(0, 0, voice: 0, beat: 0))
        #expect(map.moved(inBass, .voice(0)) == at(0, 0, voice: 0, beat: 0))
        #expect(map.moved(inBass, .voice(1)) == inBass)
        // Voice 2 starts a beat at the same moment as voice 1's 5.
        #expect(
            map.moved(at(0, 2400, voice: 0, beat: 2), .otherVoice) == at(0, 2400, voice: 1, beat: 4)
        )
        // Voice 1's rest is a beat like any other.
        #expect(
            map.moved(at(0, 1920, voice: 1, beat: 3), .voice(0)) == at(0, 1920, voice: 0, beat: 1))
    }

    // MARK: Bars, lines and sections

    @Test func barMovesGoToTheFirstMomentOfTheNeighbouringBar() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        #expect(map.moved(map.start, .nextBar) == at(1, 0, voice: 0, beat: 0))
        #expect(map.moved(at(1, 480, voice: 0, beat: 1), .previousBar) == map.start)
        // Line start and end: the app names the line's first and last bar.
        #expect(map.moved(map.start, .firstMoment(ofBar: 4)) == at(4, 0, voice: 0, beat: 0))
        let end = map.moved(map.start, .lastMoment(ofBar: 3))
        #expect(end.bar == 3)
        #expect(end.tick == map.moments(inBar: 3).last)
    }

    @Test func sectionMovesGoToTheFirstMomentOfASection() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        #expect(map.moved(map.start, .nextSection) == map.moved(map.start, .firstMoment(ofBar: 8)))
        let inVerse = map.moved(map.moved(map.start, .firstMoment(ofBar: 10)), .nextMoment)
        // Inside a section, back goes to its start; from its start, to the previous one.
        #expect(map.moved(inVerse, .previousSection).bar == 8)
        let verseStart = map.moved(inVerse, .previousSection)
        let intro = map.moved(verseStart, .previousSection)
        #expect(intro.bar == 0 && intro.tick == 0)
        // Nothing is drawn on the e string there, and both voices start a beat: it keeps its voice.
        #expect(intro.voice == verseStart.voice)
        let lastSection = map.moved(map.start, .firstMoment(ofBar: 88))
        #expect(map.moved(lastSection, .nextSection) == lastSection)
        #expect(map.moved(map.start, .previousSection) == map.start)
    }

    // MARK: Rests and empty bars

    @Test func restsAreMomentsTheCursorCanStopOn() throws {
        let map = CursorMap(
            song: try song([([rest(0), beat(0, note(1, 3)), rest(-1)], emptyVoice)]), track: 0)
        #expect(map.moments(inBar: 0) == [0, 960, 1920])
        #expect(map.start == at(0, 0, voice: 0, beat: 0))
        #expect(map.moved(map.start, .nextMoment) == at(0, 960, voice: 0, beat: 1))
    }

    @Test func anEmptyBarIsOneStopWithNoBeat() throws {
        let map = CursorMap(
            song: try song([
                ([beat(-2, note(1, 0))], emptyVoice),
                (emptyVoice, emptyVoice),
                ([beat(-2, note(1, 2))], emptyVoice),
            ]), track: 0)
        #expect(map.moments(inBar: 1) == [0])
        let inEmpty = map.moved(map.start, .nextMoment)
        #expect(inEmpty == at(1, 0, voice: 0, beat: nil))
        #expect(map.moved(inEmpty, .nextMoment) == at(2, 0, voice: 0, beat: 0))
        #expect(map.moved(inEmpty, .previousMoment) == map.start)
        #expect(map.moved(inEmpty, .stringDown) == at(1, 0, string: 2, voice: 0, beat: nil))
    }

    @Test func choosingAnEmptyVoiceKeepsTheMomentWithNoBeat() throws {
        let map = CursorMap(
            song: try song([([beat(0, note(1, 0)), beat(0, note(1, 2)), rest(-1)], emptyVoice)]),
            track: 0)
        let second = at(0, 960, voice: 0, beat: 1)
        #expect(map.moved(second, .otherVoice) == at(0, 960, voice: 1, beat: nil))
        #expect(map.moved(at(0, 960, voice: 1, beat: nil), .otherVoice) == second)
    }

    // MARK: Status bar

    @Test func statusDescribesWhereTheCursorIs() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        #expect(
            map.status(map.start)
                == "Bar 1 of 89 · Intro · Beat 1 of 4 · Voice 1 (melody) · High e string · Half note · No note"
        )
        #expect(
            map.status(map.moved(map.start, .stringDown))
                == "Bar 1 of 89 · Intro · Beat 1 of 4 · Voice 1 (melody) · B string · Half note · Fret 12"
        )
        #expect(
            map.status(at(0, 1920, voice: 0, beat: 1))
                == "Bar 1 of 89 · Intro · Beat 2 of 4 · Voice 1 (melody) · High e string · Eighth rest"
        )
        #expect(
            map.status(at(0, 480, string: 5, voice: 1, beat: 1))
                == "Bar 1 of 89 · Intro · Beat 2 of 7 · Voice 2 (thumb) · A string · Eighth note · Held 10"
        )
        #expect(
            map.status(map.moved(map.start, .firstMoment(ofBar: 8))).hasPrefix(
                "Bar 9 of 89 · Verse 1 · "))
        #expect(
            map.status(at(0, 0, string: 6, voice: 1, beat: 0)).contains("· Low E string ·"))
    }

    @Test func statusNamesDottedAndTupletLengthsAndEmptyBars() throws {
        var triplet = beat(1, note(1, 0))
        triplet.tuplet = 3
        let map = CursorMap(
            song: try song([
                (
                    [
                        beat(0, note(1, 0), dotted: true), triplet, triplet, triplet, rest(1),
                        rest(0),
                    ], emptyVoice
                ),
                (emptyVoice, emptyVoice),
            ]), track: 0)
        #expect(map.status(map.start).contains("· Dotted quarter note · Fret 0"))
        #expect(map.status(map.moved(map.start, .nextMoment)).contains("· Eighth note (triplet) ·"))
        #expect(
            map.status(map.moved(map.start, .nextBar))
                == "Bar 2 of 2 · Intro · Empty bar · Voice 1 (melody) · High e string")
    }

    // MARK: Clicks

    /// 760 is the usual window; 300 and 500 are what 250% and 150% zoom lay out in.
    @Test(arguments: [300.0, 500.0, 760.0, 1200.0])
    func clickingANumberPicksItsBarMomentAndString(width: CGFloat) throws {
        let song = try softSpot()
        let map = CursorMap(song: song, track: 0)
        let layout = TabLayout(song: song, track: 0, width: width, rhythm: .aboveAndBelow)
        let bars = layout.lines.flatMap(\.bars)
        #expect(bars.count == 89)
        // Every bar's moments are the cursor's moments, left to right.
        #expect(bars.allSatisfy { $0.moments.map(\.tick) == map.moments(inBar: $0.index) })
        #expect(
            bars.allSatisfy { bar in
                zip(bar.moments, bar.moments.dropFirst()).allSatisfy { $0.x < $1.x }
            })
        for bar in bars {
            for note in bar.notes where note.kind == .fret {
                let point = CGPoint(x: note.frame.midX, y: note.frame.midY)
                let target = try #require(layout.target(at: point))
                let moment = try #require(bar.moments.first { abs($0.x - note.frame.midX) < 0.01 })
                #expect(
                    target
                        == TabLayout.Target(
                            bar: bar.index, tick: moment.tick, string: note.string, voice: nil))
            }
        }
    }

    @Test func aClickPicksTheNearestMomentAndString() throws {
        let layout = TabLayout(song: try softSpot(), track: 0, width: 760, rhythm: .aboveAndBelow)
        let line = layout.lines[0]
        let bar = line.bars[1]
        let (first, second) = (bar.moments[0], bar.moments[1])
        let spacing = line.stringYs[1] - line.stringYs[0]
        // A little right of the first moment, a little below the G string.
        let nearFirst = CGPoint(
            x: first.x + (second.x - first.x) * 0.4, y: line.stringYs[2] + spacing * 0.4)
        #expect(
            layout.target(at: nearFirst)
                == TabLayout.Target(bar: 1, tick: first.tick, string: 3, voice: nil))
        let nearSecond = CGPoint(
            x: first.x + (second.x - first.x) * 0.6, y: line.stringYs[2] + spacing * 0.6)
        #expect(
            layout.target(at: nearSecond)
                == TabLayout.Target(bar: 1, tick: second.tick, string: 4, voice: nil))
    }

    @Test func aClickAmongTheStemsChoosesAVoice() throws {
        let layout = TabLayout(song: try softSpot(), track: 0, width: 760, rhythm: .aboveAndBelow)
        let line = layout.lines[0]
        let moment = line.bars[0].moments[2]
        let spacing = line.stringYs[1] - line.stringYs[0]
        let above = CGPoint(x: moment.x, y: line.staffTop - spacing * 1.5)
        let below = CGPoint(x: moment.x, y: line.staffBottom + spacing * 1.5)
        #expect(
            layout.target(at: above)
                == TabLayout.Target(bar: 0, tick: moment.tick, string: 1, voice: 0))
        #expect(
            layout.target(at: below)
                == TabLayout.Target(bar: 0, tick: moment.tick, string: 6, voice: 1))
    }

    @Test func aClickBesideTheBarsPicksTheLinesFirstOrLastBar() throws {
        let layout = TabLayout(song: try softSpot(), track: 0, width: 760, rhythm: .aboveAndBelow)
        let line = layout.lines[1]
        let left = CGPoint(x: 2, y: line.stringYs[0])
        let right = CGPoint(x: 900, y: line.stringYs[0])
        #expect(layout.target(at: left)?.bar == line.bars.first?.index)
        #expect(layout.target(at: left)?.tick == line.bars.first?.moments.first?.tick)
        #expect(layout.target(at: right)?.bar == line.bars.last?.index)
        #expect(layout.target(at: right)?.tick == line.bars.last?.moments.last?.tick)
    }

    @Test func anEmptyBarHasOneMomentInsideIt() throws {
        let input = try song([
            ([beat(-2, note(1, 0))], emptyVoice), (emptyVoice, emptyVoice),
            ([beat(-2, note(1, 2))], emptyVoice),
        ])
        let layout = TabLayout(song: input, track: 0, width: 760)
        let bar = try #require(layout.lines.first?.bars[1])
        #expect(bar.moments.map(\.tick) == [0])
        let x = try #require(bar.moments.first?.x)
        #expect(x > bar.left && x < bar.right)
    }
}
