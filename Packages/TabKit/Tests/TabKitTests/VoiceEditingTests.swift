import Foundation
import TabRender
import Testing

@testable import TabKit

/// Writing a second voice (S3.6): the cursor stays in the voice you picked, notes go exactly
/// where it is, and → reaches the free place after a voice's last beat.
@Suite struct VoiceEditingTests {
    private func softSpot() throws -> Song {
        try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
    }

    /// Soft Spot's first bars replaced by `bars`, each given as (melody beats, thumb beats).
    private func song(_ bars: [([Beat], [Beat])], time: (Int8, Int8) = (4, 4)) throws -> Song {
        var input = try softSpot()
        input.measureHeaders = Array(input.measureHeaders.prefix(bars.count))
        input.measureHeaders[0].numerator = time.0
        input.measureHeaders[0].denominator = time.1
        input.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: $1)], lineBreak: 0)
        }
        return input
    }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret))
    }

    /// Duration as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver, 2 semiquaver.
    private func beat(
        _ duration: Int8, _ notes: Note..., dotted: Bool = false, tuplet: Int32? = nil
    ) -> Beat {
        Beat(isDotted: dotted, duration: duration, tuplet: tuplet, notes: notes)
    }

    private func rest(_ duration: Int8, dotted: Bool = false, tuplet: Int32? = nil) -> Beat {
        Beat(isDotted: dotted, status: 2, duration: duration, tuplet: tuplet)
    }

    private let emptyVoice = [Beat(status: 0)]

    private func melody(_ frets: Int8...) -> [Beat] { frets.map { beat(0, note(1, $0)) } }

    private func at(
        _ tick: Int, string: Int = 6, voice: Int = 1, beat: Int?, bar: Int = 0
    ) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat)
    }

    private func beats(_ song: Song, voice: Int = 1, bar: Int = 0) -> [Beat] {
        song.tracks[0].measures[bar].voices[voice].beats
    }

    /// Types one digit in a fresh editor.
    private func typed(
        _ digit: Int = 3, in song: Song, at cursor: TabCursor
    ) -> (NoteEditor, EditOutcome) {
        var editor = NoteEditor(song: song, track: 0)
        let outcome = editor.type(digit: digit, at: cursor, time: 0)
        return (editor, outcome)
    }

    // MARK: 1a: the cursor stays in its voice

    @Test func arrowsStayInTheThumbWhereItIsEmpty() throws {
        let map = CursorMap(song: try song([(melody(0, 2, 3, 5), emptyVoice)]), track: 0)
        var cursor = map.moved(map.start, .voice(1))
        #expect(cursor == at(0, string: 1, beat: nil))
        for _ in 0..<5 { cursor = map.moved(cursor, .stringDown) }
        #expect(cursor == at(0, beat: nil))
        cursor = map.moved(map.moved(cursor, .nextMoment), .nextMoment)
        #expect(cursor == at(1920, beat: nil))
        #expect(map.moved(cursor, .previousMoment) == at(960, beat: nil))
    }

    @Test func movingOntoTheOtherVoicesNumberKeepsTheVoice() throws {
        let map = CursorMap(song: try softSpot(), track: 0)
        // Bar 1 at 2880: the thumb starts a beat too; the melody's 7 is on the high e string.
        let onB = at(2880, string: 2, beat: 5)
        #expect(map.moved(onB, .stringUp) == at(2880, string: 1, beat: 5))
        // Jumps keep it too.
        for move in [CursorMove.nextBar, .songEnd, .nextSection, .firstMoment(ofBar: 5)] {
            #expect(map.moved(onB, move).voice == 1)
            #expect(map.moved(at(0, string: 1, voice: 0, beat: 0), move).voice == 0)
        }
    }

    @Test func choosingAVoiceKeepsTheMomentWhereItHasNothingYet() throws {
        let map = CursorMap(
            song: try song([(melody(0, 2, 3, 5), [beat(0, note(6, 3))])]), track: 0)
        let melodyBeat3 = at(1920, voice: 0, beat: 2)
        #expect(map.moved(melodyBeat3, .voice(1)) == at(1920, beat: nil))
        #expect(map.moved(at(1920, beat: nil), .otherVoice) == melodyBeat3)
    }

    /// Where the thumb is still holding a note, its key goes back to that note, to change it.
    @Test func theVoiceKeyGoesToTheNoteBeingHeld() throws {
        let map = CursorMap(
            song: try song([(melody(0, 2, 3, 5), [beat(-1, note(6, 3)), rest(-1)])]), track: 0)
        #expect(map.moved(at(960, beat: nil), .voice(1)) == at(0, beat: 0))
    }

    @Test func aClickTakesTheVoiceOfANumberAndOtherwiseKeepsIt() throws {
        let map = CursorMap(song: try song([(melody(0, 2, 3, 5), emptyVoice)]), track: 0)
        #expect(
            map.cursor(bar: 0, tick: 960, string: 1, voice: 1)
                == at(960, string: 1, voice: 0, beat: 1))
        #expect(map.cursor(bar: 0, tick: 960, string: 6, voice: 1) == at(960, beat: nil))
    }

    @Test func aNewBarKeepsTheVoice() throws {
        var editor = NoteEditor(song: Song.blank(), track: 0)
        let outcome = editor.insertBar(after: true, at: at(0, beat: nil))
        #expect(outcome.cursor == at(0, beat: nil, bar: 1))
    }

    // MARK: 2a: a note goes exactly where it is typed

    @Test func jumpingAheadFillsTheBarWithRests() throws {
        let original = try song([(melody(0, 2, 3, 5), emptyVoice)])
        var (editor, outcome) = typed(in: original, at: at(1920, beat: nil))
        #expect(outcome.changed)
        #expect(outcome.cursor == at(1920, beat: 1))
        #expect(beats(editor.song) == [rest(-1), beat(0, note(6, 3)), rest(0)])
        #expect(beats(editor.song, voice: 0) == beats(original, voice: 0))
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
        // One undo step.
        #expect(editor.undoName == "Typing")
        #expect(editor.undo() == at(1920, beat: nil))
        #expect(editor.song == original)
        #expect(editor.undoName == nil)
        #expect(editor.redo() == at(1920, beat: 1))
    }

    @Test func jumpingAheadAfterNotesFillsTheGap() throws {
        let original = try song([(melody(0, 2, 3, 5), [beat(0, note(6, 3))])])
        let (editor, _) = typed(5, in: original, at: at(2880, beat: nil))
        #expect(
            beats(editor.song) == [beat(0, note(6, 3)), rest(0), rest(0), beat(0, note(6, 5))])
    }

    @Test func restsFollowTheBeatsOfACompoundBar() throws {
        // 6/8: two beats of three quavers.
        let quavers = (0..<6).map { beat(1, note(1, Int8($0))) }
        let original = try song([(quavers, emptyVoice)], time: (6, 8))
        let (editor, _) = typed(in: original, at: at(1440, beat: nil))
        #expect(beats(editor.song) == [rest(0, dotted: true), beat(0, note(6, 3)), rest(1)])
        let (offBeat, _) = typed(in: original, at: at(480, beat: nil))
        #expect(
            beats(offBeat.song) == [rest(1), beat(0, note(6, 3)), rest(0, dotted: true)])
    }

    @Test func aGapThatStartsInATripletIsFilledExactly() throws {
        let triplet = (0..<3).map { beat(1, note(1, Int8($0)), tuplet: 3) }
        let original = try song([(triplet + melody(2, 3, 5), emptyVoice)])
        let (editor, outcome) = typed(in: original, at: at(320, beat: nil))
        #expect(outcome.cursor == at(320, beat: 1))
        #expect(beats(editor.song).first == rest(1, tuplet: 3))
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
    }

    @Test func atTheStartOrStraightAfterTheLastBeatItJustAddsTheNote() throws {
        let original = try song([(melody(0, 2, 3, 5), emptyVoice)])
        var (editor, first) = typed(in: original, at: at(0, beat: nil))
        #expect(first.cursor == at(0, beat: 0))
        #expect(beats(editor.song) == [beat(0, note(6, 3))])
        let second = editor.type(digit: 0, at: at(960, beat: nil), time: 9)
        #expect(second.cursor == at(960, beat: 1))
        #expect(beats(editor.song) == [beat(0, note(6, 3)), beat(0, note(6, 0))])
    }

    /// The rests that fill a bar don't get in the way: a note can start in the middle of one.
    @Test func typingInsideALongRestSplitsIt() throws {
        var first = rest(-1)
        first.text = "slowly"
        let original = try song([
            (melody(0, 2, 3, 5), [first, beat(0, note(6, 3)), rest(0)])
        ])
        let (editor, outcome) = typed(5, in: original, at: at(960, beat: nil))
        #expect(outcome.cursor == at(960, beat: 1))
        var kept = rest(0)
        kept.text = "slowly"
        #expect(
            beats(editor.song) == [kept, beat(0, note(6, 5)), beat(0, note(6, 3)), rest(0)])
    }

    @Test func aDoubleDigitFretInAFreePlaceIsOneEdit() throws {
        let original = try song([(melody(0, 2, 3, 5), emptyVoice)])
        var editor = NoteEditor(song: original, track: 0)
        let one = editor.type(digit: 1, at: at(1920, beat: nil), time: 0)
        _ = editor.type(digit: 2, at: one.cursor, time: 0.3)
        #expect(beats(editor.song) == [rest(-1), beat(0, note(6, 12)), rest(0)])
        #expect(editor.undo() == at(1920, beat: nil))
        #expect(editor.song == original)
    }

    // MARK: Refusals

    @Test func aNoteStillBeingHeldIsLeftAlone() throws {
        let original = try song([
            (melody(0, 2, 3, 5), [beat(-1, note(6, 3), dotted: true), beat(0, note(6, 1))])
        ])
        let (editor, outcome) = typed(in: original, at: at(960, beat: nil))
        #expect(!outcome.changed)
        #expect(
            outcome.message
                == "The thumb is still holding a dotted minim here. Shorten it first.")
        #expect(editor.song == original)
        let reversed = try song([([beat(-2, note(1, 3))], melody(0, 2, 3, 5))])
        let (_, inMelody) = typed(in: reversed, at: at(960, voice: 0, beat: nil))
        #expect(
            inMelody.message == "The melody is still holding a semibreve here. Shorten it first.")
    }

    @Test func theOtherVoicesNumberIsNeverTypedOver() throws {
        let original = try song([(melody(0, 2, 3, 5), emptyVoice)])
        let (editor, outcome) = typed(in: original, at: at(1920, string: 1, beat: nil))
        #expect(!outcome.changed)
        #expect(
            outcome.message
                == "Voice 1 already has fret 3 on this string here. Press Tab to type in that voice."
        )
        #expect(editor.song == original)
    }

    @Test func aPlacePastTheEndOfTheBarIsRefused() throws {
        // The melody is a beat too long; the thumb has no room there.
        let original = try song([(melody(0, 2, 3, 5, 7), emptyVoice)])
        let (editor, outcome) = typed(in: original, at: at(3840, beat: nil))
        #expect(!outcome.changed)
        #expect(outcome.message == "This bar has no room left here.")
        #expect(editor.song == original)
    }

    // MARK: 3a: → reaches the free place after the last beat

    @Test(arguments: [0, 1]) func rightGoesToTheFreePlaceInEitherVoice(voice: Int) throws {
        let one = [beat(0, note(3, 3))]
        let input = try song([
            (voice == 0 ? one : emptyVoice, voice == 0 ? emptyVoice : one),
            (melody(0, 2, 3, 5), emptyVoice),
        ])
        let map = CursorMap(song: input, track: 0)
        let onNote = at(0, voice: voice, beat: 0)
        let free = at(960, voice: voice, beat: nil)
        #expect(map.moved(onNote, .nextMoment) == free)
        #expect(map.moved(free, .previousMoment) == onNote)
        #expect(map.moved(free, .nextMoment).bar == 1)
        #expect(map.moved(at(0, voice: voice, beat: nil, bar: 1), .previousMoment) == free)
    }

    @Test func aFullBarHasNoFreePlace() throws {
        // Seven semiquavers in the time of four don't come to whole ticks, but fill their beat.
        let sevens = (0..<7).map { _ in beat(2, note(6, 1), tuplet: 7) }
        let map = CursorMap(
            song: try song([
                (melody(0, 2, 3), sevens + [rest(0), rest(-1)]), (emptyVoice, emptyVoice),
            ]), track: 0)
        let last = map.moved(at(0, beat: 0), .lastMoment(ofBar: 0))
        #expect(map.moved(last, .nextMoment) == at(0, beat: nil, bar: 1))
    }

    @Test func aThumbPartIsWrittenByTypingAndPressingRight() throws {
        var editor = NoteEditor(song: try song([(melody(0, 2, 3, 5), emptyVoice)]), track: 0)
        var cursor = at(0, beat: nil)
        for (index, fret) in [3, 0, 3, 0].enumerated() {
            cursor = editor.type(digit: fret, at: cursor, time: Double(index) * 5).cursor
            cursor = CursorMap(song: editor.song, track: 0).moved(cursor, .nextMoment)
        }
        #expect(
            beats(editor.song)
                == [3, 0, 3, 0].map { (fret: Int8) in beat(0, note(6, fret)) })
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
    }

    @Test func iAddsARestAfterTheLastBeat() throws {
        var editor = NoteEditor(
            song: try song([(melody(0, 2, 3, 5), [beat(1, note(6, 3))])]), track: 0)
        let outcome = editor.insertBeat(at: at(480, beat: nil))
        #expect(outcome.cursor == at(480, beat: 1))
        #expect(beats(editor.song) == [beat(1, note(6, 3)), rest(1)])
    }

    // MARK: 4a: as long as the note before

    @Test func aNewNoteIsAsLongAsTheOneBeforeItAndFits() throws {
        func next(after thumb: [Beat], at tick: Int) throws -> Beat? {
            let (editor, _) = typed(
                0, in: try song([(melody(0, 2, 3, 5), thumb)]), at: at(tick, beat: nil))
            return beats(editor.song).last
        }
        let zero = note(6, 0)
        #expect(try next(after: [beat(-1, note(6, 3))], at: 1920) == beat(-1, zero))
        #expect(try next(after: [beat(1, note(6, 3))], at: 480) == beat(1, zero))
        #expect(
            try next(after: [beat(1, note(6, 3), tuplet: 3)], at: 320) == beat(1, zero, tuplet: 3))
        // A rest between doesn't count.
        #expect(try next(after: [beat(1, note(6, 3)), rest(0)], at: 1440) == beat(1, zero))
        // Only a crotchet is left, so a minim is shortened.
        #expect(
            try next(after: [beat(-1, note(6, 3), dotted: true)], at: 2880) == beat(0, zero))
    }

    @Test func theLengthCarriesOverTheBarLine() throws {
        let quavers = (0..<8).map { _ in beat(1, note(6, 3)) }
        let original = try song([(emptyVoice, quavers), (melody(0, 2, 3, 5), emptyVoice)])
        let (editor, _) = typed(in: original, at: at(0, beat: nil, bar: 1))
        #expect(beats(editor.song, bar: 1) == [beat(1, note(6, 3))])
    }

    // MARK: Held notes, saving, what the status bar says

    /// A held note in the next bar continues the latest note on its string: it takes a new
    /// note's fret, as when a fret is changed, but rests cut it off, so it's played instead.
    @Test func heldNotesInTheNextBarStayRight() throws {
        let next = [beat(-2, note(6, 0, kind: 2))]
        let open = try song([
            (melody(0, 2, 3, 5), [beat(-1, note(6, 3), dotted: true)]), (emptyVoice, next),
        ])
        let (joined, _) = typed(5, in: open, at: at(2880, beat: nil))
        #expect(joined.song.tracks[0].resolvedFrets()[1][1] == [[5]])
        #expect(beats(joined.song, bar: 1)[0].notes[0].value?.isTie == true)
        let gap = try song([(melody(0, 2, 3, 5), [beat(0, note(6, 3))]), (emptyVoice, next)])
        let (cut, _) = typed(5, in: gap, at: at(1920, beat: nil))
        #expect(beats(cut.song, bar: 1)[0].notes[0].value == NoteValue(kind: 1, fret: 3))
    }

    @Test func aThumbPartIsSavedInVoiceTwo() throws {
        let (editor, _) = typed(
            in: try song([(melody(0, 2, 3, 5), emptyVoice)]), at: at(1920, beat: nil))
        let reopened = try GP5.read(try GP5.write(editor.song))
        #expect(reopened == editor.song)
        try #require(beats(reopened).count == 3)
        #expect(beats(reopened)[1].notes.first?.value == NoteValue(kind: 1, fret: 3))
        #expect(beats(reopened, voice: 0).count == 4)
    }

    @Test func theStatusBarSaysWhatIsAtTheCursor() throws {
        let map = CursorMap(
            song: try song([
                (melody(0, 2, 3, 5), [beat(-1, note(6, 3))]),
                (melody(0, 2, 3, 5), [rest(-1), beat(-1, note(6, 3))]),
            ]), track: 0)
        #expect(
            map.status(at(1920, beat: nil))
                == "Bar 1 of 2 · Intro · Beat 3 · Voice 2 (thumb) · Low E string · No beat yet · This bar: 2 beats missing"
        )
        #expect(map.status(at(960, beat: nil)).contains("· Beat 2 · Voice 2 (thumb) ·"))
        #expect(map.status(at(960, beat: nil)).contains("· Holding a minim ·"))
        #expect(map.status(at(960, beat: nil, bar: 1)).hasSuffix("· In a minim rest"))
    }

    // MARK: Drawing

    /// A free place has no column of its own: it goes between the note before and what follows.
    @Test func aFreePlaceIsDrawnBetweenTheLastNoteAndTheBarLine() throws {
        let layout = TabLayout(
            song: try song([([beat(0, note(1, 0))], emptyVoice)]), track: 0, width: 760,
            rhythm: .aboveAndBelow)
        let bar = try #require(layout.lines.first?.bars.first)
        let first = try #require(bar.moments.first)
        #expect(bar.x(atTick: 0) == first.x)
        #expect(bar.x(atTick: 960) >= first.x + 16)
        #expect(bar.x(atTick: 960) <= bar.right - 8)
    }
}
