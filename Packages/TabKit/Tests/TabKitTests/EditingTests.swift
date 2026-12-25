import Foundation
import Testing

@testable import TabKit

/// Typing frets, deleting notes, undo and redo (S3.2). Edits change notes only: no beat is added,
/// removed or made longer, so nothing after an edit moves in time.
@Suite struct EditingTests {
    private func softSpot() throws -> Song {
        try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
    }

    /// Soft Spot's first bars replaced by `bars`, each given as (voice 1 beats, voice 2 beats).
    private func song(_ bars: [([Beat], [Beat])], highestFret: Int32 = 20) throws -> Song {
        var input = try softSpot()
        input.measureHeaders = Array(input.measureHeaders.prefix(bars.count))
        input.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: $1)], lineBreak: 0)
        }
        input.tracks[0].fretCount = highestFret
        return input
    }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1, dynamic: Int8? = nil) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: dynamic)
    }

    private func beat(_ duration: Int8, _ notes: Note...) -> Beat {
        Beat(duration: duration, notes: notes)
    }

    private func rest(_ duration: Int8) -> Beat {
        Beat(status: 2, duration: duration)
    }

    private let emptyVoice = [Beat(status: 0)]

    private func at(_ bar: Int, _ tick: Int, string: Int, voice: Int, beat: Int?) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat)
    }

    private func beatAt(_ song: Song, _ bar: Int, voice: Int, _ index: Int) -> Beat {
        song.tracks[0].measures[bar].voices[voice].beats[index]
    }

    private func noteAt(_ song: Song, _ bar: Int, voice: Int, _ index: Int, string: Int) -> Note? {
        beatAt(song, bar, voice: voice, index).notes.first { $0.string == string }
    }

    /// Voice 1's 5 on the high e string in Soft Spot's bar 1.
    private let onFive = TabCursor(bar: 0, tick: 2400, string: 1, voice: 0, beat: 2)

    // MARK: Typing digits

    @Test func oneThenTwoQuicklyGivesTwelveAsOneEdit() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.type(digit: 1, at: onFive, time: 10)
        #expect(
            noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value == NoteValue(kind: 1, fret: 1))
        _ = editor.type(digit: 2, at: onFive, time: 10.3)
        #expect(
            noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value == NoteValue(kind: 1, fret: 12))
        #expect(editor.undoName == "Typing")
        #expect(editor.undo() == onFive)
        #expect(editor.song == original)
        #expect(editor.undoName == nil)
    }

    @Test func aSlowSecondDigitIsANewFret() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.type(digit: 1, at: onFive, time: 10)
        _ = editor.type(digit: 2, at: onFive, time: 11)
        #expect(noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value?.fret == 2)
        _ = editor.undo()
        #expect(noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value?.fret == 1)
        _ = editor.undo()
        #expect(editor.song == original)
    }

    @Test func onlyFretsTheGuitarHasAreJoined() throws {
        func typed(_ first: Int, _ second: Int, highest: Int32) throws -> Int8? {
            var input = try softSpot()
            input.tracks[0].fretCount = highest
            var editor = NoteEditor(song: input, track: 0)
            _ = editor.type(digit: first, at: onFive, time: 0)
            _ = editor.type(digit: second, at: onFive, time: 0.2)
            return noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value?.fret
        }
        #expect(try typed(3, 5, highest: 20) == 5)  // 3 can't grow: 30 is above 20
        #expect(try typed(2, 0, highest: 20) == 20)
        #expect(try typed(2, 5, highest: 20) == 5)
        #expect(try typed(2, 4, highest: 24) == 24)
        #expect(try typed(0, 7, highest: 24) == 7)  // 0 never grows
    }

    @Test func theStatusBarHintShowsWhatASecondDigitCanMake() throws {
        var input = try softSpot()
        var editor = NoteEditor(song: input, track: 0)
        _ = editor.type(digit: 1, at: onFive, time: 0)
        #expect(editor.waitingHint(at: onFive, time: 0.5) == "10–19")
        #expect(editor.waitingHint(at: onFive, time: 0.9) == nil)  // the moment has passed
        #expect(
            editor.waitingHint(
                at: TabCursor(bar: 0, tick: 2880, string: 1, voice: 0, beat: 3), time: 0.5) == nil)
        _ = editor.type(digit: 2, at: onFive, time: 5)
        #expect(editor.waitingHint(at: onFive, time: 5.1) == "20")
        _ = editor.type(digit: 3, at: onFive, time: 9)
        #expect(editor.waitingHint(at: onFive, time: 9.1) == nil)
        input.tracks[0].fretCount = 24
        editor = NoteEditor(song: input, track: 0)
        _ = editor.type(digit: 2, at: onFive, time: 0)
        #expect(editor.waitingHint(at: onFive, time: 0.1) == "20–24")
    }

    @Test func escapeWhileWaitingPutsBackWhatWasThere() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.type(digit: 1, at: onFive, time: 0)
        let outcome = editor.cancelTyping(time: 0.4)
        let cancelled = try #require(outcome)
        #expect(cancelled.song == original)
        #expect(cancelled.cursor == onFive)
        #expect(editor.song == original)
        #expect(editor.undoName == nil)
        // Nothing waiting: Esc does nothing here.
        _ = editor.type(digit: 1, at: onFive, time: 5)
        #expect(editor.cancelTyping(time: 6) == nil)
        #expect(noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value?.fret == 1)
    }

    @Test func movingTheCursorEndsTheWait() throws {
        var editor = NoteEditor(song: try softSpot(), track: 0)
        _ = editor.type(digit: 1, at: onFive, time: 0)
        editor.stopTyping()
        _ = editor.type(digit: 2, at: onFive, time: 0.2)
        #expect(noteAt(editor.song, 0, voice: 0, 2, string: 1)?.value?.fret == 2)
    }

    // MARK: What typing does

    @Test func typingOnANumberKeepsItsTechniques() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        // Bar 2, voice 1: the 2 on the B string with a hammer-on.
        let before = try #require(noteAt(original, 1, voice: 0, 4, string: 2))
        #expect(before.effects?.isHammer == true)
        let outcome = editor.type(
            digit: 7, at: at(1, 1920, string: 2, voice: 0, beat: 4), time: 0)
        #expect(outcome.changed)
        var expected = before
        expected.value = NoteValue(kind: 1, fret: 7)
        #expect(noteAt(editor.song, 1, voice: 0, 4, string: 2) == expected)
        // Everything else is as it was.
        var others = editor.song
        others.tracks[0].measures[1].voices[0].beats[4] = beatAt(original, 1, voice: 0, 4)
        #expect(others == original)
    }

    @Test func heldAndDeadNotesBecomePlayedNotes() throws {
        var editor = NoteEditor(song: try softSpot(), track: 0)
        // Bar 1, voice 2: the A string's 10 held into the second beat.
        #expect(noteAt(editor.song, 0, voice: 1, 1, string: 5)?.value?.isTie == true)
        _ = editor.type(digit: 7, at: at(0, 480, string: 5, voice: 1, beat: 1), time: 0)
        #expect(
            noteAt(editor.song, 0, voice: 1, 1, string: 5)?.value == NoteValue(kind: 1, fret: 7))
        var dead = NoteEditor(
            song: try song([([beat(-2, note(3, 0, kind: 3))], emptyVoice)]), track: 0)
        _ = dead.type(digit: 5, at: at(0, 0, string: 3, voice: 0, beat: 0), time: 0)
        #expect(noteAt(dead.song, 0, voice: 0, 0, string: 3)?.value == NoteValue(kind: 1, fret: 5))
    }

    @Test func heldNotesAfterAChangedNoteTakeItsFret() throws {
        var editor = NoteEditor(song: try softSpot(), track: 0)
        // Bar 1, voice 2: the A string's 10, held through the next two beats.
        _ = editor.type(digit: 7, at: at(0, 0, string: 5, voice: 1, beat: 0), time: 0)
        let held = [1, 2].map { noteAt(editor.song, 0, voice: 1, $0, string: 5)?.value }
        #expect(held == [NoteValue(kind: 2, fret: 7), NoteValue(kind: 2, fret: 7)])
        #expect(editor.song.tracks[0].resolvedFrets()[0][1][1].contains(7))
    }

    @Test func typingOnARestMakesANoteOfTheSameLength() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        // Bar 1, voice 1: the eighth rest.
        #expect(beatAt(original, 0, voice: 0, 1).status == 2)
        _ = editor.type(digit: 4, at: at(0, 1920, string: 3, voice: 0, beat: 1), time: 0)
        let typed = beatAt(editor.song, 0, voice: 0, 1)
        #expect(typed.status != 2)
        #expect(typed.duration == 1)
        #expect(typed.notes.map(\.string) == [3])
        #expect(typed.notes.first?.value == NoteValue(kind: 1, fret: 4))
        // Nothing moved.
        #expect(
            CursorMap(song: editor.song, track: 0).moments(inBar: 0)
                == CursorMap(song: original, track: 0).moments(inBar: 0))
    }

    @Test func typingOnAnEmptyStringAddsANoteInStringOrder() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        // Bar 2, voice 2, first beat: the low E's 3; the G string is empty.
        _ = editor.type(digit: 2, at: at(1, 0, string: 3, voice: 1, beat: 0), time: 0)
        let notes = beatAt(editor.song, 1, voice: 1, 0).notes
        try #require(notes.map(\.string) == [3, 6])
        #expect(notes[0].value == NoteValue(kind: 1, fret: 2))
        // It plays as loud as the note beside it.
        #expect(notes[0].dynamic == notes[1].dynamic)
    }

    @Test func aNewNoteTakesTheLoudnessOfTheVoicesPreviousNote() throws {
        var editor = NoteEditor(
            song: try song([([beat(0, note(1, 3, dynamic: 3)), rest(0), rest(-1)], emptyVoice)]),
            track: 0)
        _ = editor.type(digit: 5, at: at(0, 960, string: 2, voice: 0, beat: 1), time: 0)
        #expect(noteAt(editor.song, 0, voice: 0, 1, string: 2)?.dynamic == 3)
    }

    @Test func typingInAnEmptyBarPutsANoteAtItsStart() throws {
        var editor = NoteEditor(
            song: try song([([beat(-2, note(1, 0))], emptyVoice), (emptyVoice, emptyVoice)]),
            track: 0)
        let outcome = editor.type(digit: 5, at: at(1, 0, string: 3, voice: 0, beat: nil), time: 0)
        #expect(outcome.cursor == at(1, 0, string: 3, voice: 0, beat: 0))
        // As long as the voice's note before it (S3.6), a semibreve.
        #expect(editor.song.tracks[0].measures[1].voices[0].beats == [beat(-2, note(3, 5))])
        // An empty voice in a bar that has beats, with no note before: a crotchet.
        let inVoice = editor.type(digit: 7, at: at(0, 0, string: 6, voice: 1, beat: nil), time: 5)
        #expect(inVoice.cursor == at(0, 0, string: 6, voice: 1, beat: 0))
        #expect(editor.song.tracks[0].measures[0].voices[1].beats == [beat(0, note(6, 7))])
    }

    @Test func typingWhereTheOtherVoiceHasANumberIsRefused() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        // Bar 1's first moment: voice 1 has 12 on the B string; the cursor is in voice 2.
        let outcome = editor.type(digit: 3, at: at(0, 0, string: 2, voice: 1, beat: 0), time: 0)
        #expect(!outcome.changed)
        #expect(
            outcome.message
                == "Voice 1 already has fret 12 on this string here. Press Tab to type in that voice."
        )
        #expect(editor.song == original)
        #expect(editor.undoName == nil)
    }

    // MARK: Deleting

    @Test func deletingTheOnlyNoteOfABeatLeavesARest() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        // Bar 1, voice 1: the last beat's 7, a quarter note.
        let outcome = editor.deleteNote(at: at(0, 2880, string: 1, voice: 0, beat: 3))
        #expect(outcome.changed)
        let deleted = beatAt(editor.song, 0, voice: 0, 3)
        #expect(deleted.status == 2)
        #expect(deleted.notes.isEmpty)
        #expect(deleted.duration == 0)
        #expect(editor.undoName == "Delete Note")
        #expect(
            CursorMap(song: editor.song, track: 0).moments(inBar: 0)
                == CursorMap(song: original, track: 0).moments(inBar: 0))
    }

    @Test func deletingOneNoteOfSeveralKeepsTheOthers() throws {
        var editor = NoteEditor(song: try softSpot(), track: 0)
        // Bar 1, voice 2, second beat: the D string's 9 and the A string's held 10.
        _ = editor.deleteNote(at: at(0, 480, string: 4, voice: 1, beat: 1))
        let left = beatAt(editor.song, 0, voice: 1, 1)
        #expect(left.notes.map(\.string) == [5])
        #expect(left.status != 2)
    }

    @Test func deletingANoteRemovesTheHeldNotesThatContinueIt() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        // Bar 1, voice 2: the A string's 10 (the beat's only note), held through two beats.
        _ = editor.deleteNote(at: at(0, 0, string: 5, voice: 1, beat: 0))
        #expect(beatAt(editor.song, 0, voice: 1, 0).status == 2)
        #expect(beatAt(editor.song, 0, voice: 1, 1).notes.map(\.string) == [4])
        #expect(beatAt(editor.song, 0, voice: 1, 2).notes.map(\.string) == [4])
        // Across a bar line: a held note alone on its beat becomes a rest.
        var across = NoteEditor(
            song: try song([
                ([beat(-1, note(1, 0)), beat(-1, note(2, 5))], emptyVoice),
                ([beat(-1, note(2, 5, kind: 2)), beat(-1, note(1, 3))], emptyVoice),
            ]), track: 0)
        _ = across.deleteNote(at: at(0, 1920, string: 2, voice: 0, beat: 1))
        #expect(beatAt(across.song, 1, voice: 0, 0).status == 2)
        #expect(beatAt(across.song, 1, voice: 0, 1).notes.map(\.string) == [1])
    }

    @Test func deletingWhereThereIsNoNoteChangesNothing() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        let onRest = editor.deleteNote(at: at(0, 1920, string: 1, voice: 0, beat: 1))
        #expect(!onRest.changed)
        #expect(onRest.message == "This beat is a rest. There is no note to delete.")
        let onEmpty = editor.deleteNote(at: at(0, 0, string: 1, voice: 0, beat: 0))
        #expect(onEmpty.message == "There is no note on this string here.")
        #expect(editor.song == original)
        #expect(editor.undoName == nil)
    }

    // MARK: Undo and redo

    @Test func undoRestoresExactlyAndRedoReapplies() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        let first = at(0, 1920, string: 3, voice: 0, beat: 1)
        let second = at(0, 2880, string: 1, voice: 0, beat: 3)
        _ = editor.type(digit: 4, at: first, time: 0)
        let afterFirst = editor.song
        _ = editor.deleteNote(at: second)
        let afterSecond = editor.song
        #expect(editor.undoName == "Delete Note")
        #expect(editor.undo() == second)
        #expect(editor.song == afterFirst)
        #expect(editor.redoName == "Delete Note")
        #expect(editor.undoName == "Typing")
        #expect(editor.undo() == first)
        #expect(editor.song == original)
        #expect(editor.undo() == nil)
        #expect(editor.redo() == first)
        #expect(editor.song == afterFirst)
        #expect(editor.redo() == second)
        #expect(editor.song == afterSecond)
        #expect(editor.redo() == nil)
        // A new edit clears what could be redone.
        _ = editor.undo()
        _ = editor.type(digit: 9, at: onFive, time: 10)
        #expect(editor.redoName == nil)
    }

    @Test func editedSongsSurviveSaving() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.type(digit: 1, at: onFive, time: 0)
        _ = editor.type(digit: 2, at: onFive, time: 0.1)
        _ = editor.type(digit: 4, at: at(0, 1920, string: 3, voice: 0, beat: 1), time: 5)
        _ = editor.type(digit: 2, at: at(1, 0, string: 3, voice: 1, beat: 0), time: 10)
        _ = editor.deleteNote(at: at(0, 0, string: 5, voice: 1, beat: 0))
        _ = editor.deleteNote(at: at(0, 2880, string: 1, voice: 0, beat: 3))
        let empty = try song([([beat(-2, note(1, 0))], emptyVoice), (emptyVoice, emptyVoice)])
        var inEmpty = NoteEditor(song: empty, track: 0)
        _ = inEmpty.type(digit: 5, at: at(1, 0, string: 3, voice: 0, beat: nil), time: 0)
        #expect(editor.song != original)
        #expect(inEmpty.song != empty)
        for edited in [editor.song, inEmpty.song] {
            #expect(try GP5.read(GP5.write(edited)) == edited)
        }
    }

    // MARK: A whole edit at once (S9.7)

    @Test func anotherVersionOfTheSongGoesInAsOneStep() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.type(digit: 9, at: onFive, time: 0)
        let start = editor.song
        var other = NoteEditor(song: start, track: 0)
        for bar in 1...5 { _ = other.deleteNote(at: at(bar, 0, string: 6, voice: 1, beat: 0)) }
        _ = other.type(digit: 7, at: at(2, 0, string: 1, voice: 0, beat: 0), time: 0)
        try #require(other.song != start)

        let outcome = editor.replaceSong(with: other.song, named: "AI Edit", at: onFive)
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == onFive)
        #expect(editor.song == other.song && editor.undoName == "AI Edit")
        #expect(editor.undo() == onFive)
        #expect(editor.song == start && editor.undoName == "Typing")
        #expect(editor.redo() == onFive)
        #expect(editor.song == other.song)
        _ = editor.undo()
        _ = editor.undo()
        #expect(editor.song == original)
        // The same song again is no edit.
        #expect(!editor.replaceSong(with: original, named: "AI Edit", at: onFive).changed)
        #expect(editor.undoName == nil)
    }

    @Test func theCursorStandsOnABeatAfterAWholeEdit() throws {
        let crotchets = (0..<4).map { _ in beat(0, note(1, 3)) }
        let before = try song([(crotchets, emptyVoice), (crotchets, emptyVoice)])
        let after = try song([([beat(-1, note(1, 3)), beat(-1, note(1, 5))], emptyVoice)])
        var editor = NoteEditor(song: before, track: 0)
        var there = editor.replaceSong(
            with: after, named: "AI Edit", at: at(0, 2880, string: 1, voice: 0, beat: 3)
        ).cursor
        #expect(there == at(0, 1920, string: 1, voice: 0, beat: 1))
        _ = editor.undo()
        there =
            editor.replaceSong(
                with: after, named: "AI Edit", at: at(1, 0, string: 1, voice: 0, beat: 0)
            ).cursor
        #expect(there == at(0, 0, string: 1, voice: 0, beat: 0))
    }
}
