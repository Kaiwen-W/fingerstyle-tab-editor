import Foundation
import Testing

@testable import TabKit

/// Note lengths, dots, tuplets, rests, and adding or removing beats (S3.4).
@Suite struct DurationEditingTests {
    private func softSpot() throws -> Song {
        try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
    }

    /// Soft Spot's first bars replaced by `bars`, each given as (voice 1 beats, voice 2 beats).
    private func song(_ bars: [([Beat], [Beat])]) throws -> Song {
        var input = try softSpot()
        input.measureHeaders = Array(input.measureHeaders.prefix(bars.count))
        input.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: $1)], lineBreak: 0)
        }
        return input
    }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret))
    }

    private func beat(_ duration: Int8, _ notes: Note...) -> Beat {
        Beat(duration: duration, notes: notes)
    }

    private func at(_ tick: Int, beat: Int?, bar: Int = 0, voice: Int = 0) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: 1, voice: voice, beat: beat)
    }

    private func beats(_ song: Song, bar: Int = 0, voice: Int = 0) -> [Beat] {
        song.tracks[0].measures[bar].voices[voice].beats
    }

    /// Four crotchets on the top string: 3 5 2 0; voice 2 holds one semibreve.
    private func crotchets() throws -> Song {
        try song([
            (
                [
                    beat(0, note(1, 3)), beat(0, note(1, 5)), beat(0, note(1, 2)),
                    beat(0, note(1, 0)),
                ],
                [beat(-2, note(6, 3))]
            )
        ])
    }

    // MARK: Lengths

    @Test func britishNamesInOrder() {
        #expect(
            NoteLength.all.map(\.name) == [
                "Semibreve", "Minim", "Crotchet", "Quaver", "Semiquaver", "Demisemiquaver",
                "Hemidemisemiquaver",
            ])
        #expect(NoteLength.all.map(\.duration) == [-2, -1, 0, 1, 2, 3, 4])
    }

    @Test(arguments: [Int8(-2), -1, 1, 2, 3, 4])
    func settingALengthKeepsTheNotesAndOnlyChangesThatBeat(length: Int8) throws {
        let original = try crotchets()
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.setLength(length, at: at(960, beat: 1))
        #expect(outcome.changed && outcome.message == nil)
        #expect(outcome.cursor == at(960, beat: 1))
        var expected = original
        expected.tracks[0].measures[0].voices[0].beats[1].duration = length
        #expect(editor.song == expected)
        #expect(editor.undoName == "Change Length")
        #expect(editor.undo() == at(960, beat: 1))
        #expect(editor.song == original)
        _ = editor.redo()
        #expect(editor.song == expected)
    }

    @Test func theSameLengthAgainIsNoEdit() throws {
        var editor = NoteEditor(song: try crotchets(), track: 0)
        let outcome = editor.setLength(0, at: at(960, beat: 1))
        #expect(!outcome.changed && outcome.message == nil)
        #expect(editor.undoName == nil)
    }

    @Test func shorterAndLongerStepAndStopAtTheEnds() throws {
        var editor = NoteEditor(song: try crotchets(), track: 0)
        let here = at(960, beat: 1)
        _ = editor.makeShorter(at: here)
        try #require(beats(editor.song).count == 4)
        #expect(beats(editor.song)[1].duration == 1)
        for _ in 0..<3 { _ = editor.makeShorter(at: here) }
        #expect(beats(editor.song)[1].duration == 4)
        let shortest = editor.makeShorter(at: here)
        #expect(!shortest.changed)
        #expect(shortest.message == "A hemidemisemiquaver is the shortest length.")
        for _ in 0..<6 { _ = editor.makeLonger(at: here) }
        #expect(beats(editor.song)[1].duration == -2)
        let longest = editor.makeLonger(at: here)
        #expect(!longest.changed)
        #expect(longest.message == "A semibreve is the longest length.")
    }

    @Test func dotAndTripletSwitchOnAndOff() throws {
        let original = try crotchets()
        var editor = NoteEditor(song: original, track: 0)
        let here = at(960, beat: 1)
        _ = editor.toggleDot(at: here)
        try #require(beats(editor.song).count == 4)
        #expect(beats(editor.song)[1].isDotted)
        #expect(editor.undoName == "Dot")
        _ = editor.toggleTriplet(at: here)
        #expect(beats(editor.song)[1].tuplet == 3)
        #expect(beats(editor.song)[1].isDotted)
        #expect(editor.undoName == "Tuplet")
        _ = editor.toggleTriplet(at: here)
        _ = editor.toggleDot(at: here)
        #expect(editor.song == original)
        _ = editor.setTuplet(7, at: here)
        #expect(beats(editor.song)[1].tuplet == 7)
        _ = editor.toggleTriplet(at: here)
        #expect(beats(editor.song)[1].tuplet == 3)
        _ = editor.setTuplet(nil, at: here)
        #expect(editor.song == original)
    }

    @Test func anEmptyVoiceHasNoLengthToChange() throws {
        let original = try song([([beat(-2, note(1, 0))], [Beat(status: 0)])])
        var editor = NoteEditor(song: original, track: 0)
        let empty = at(0, beat: nil, voice: 1)
        for outcome in [
            editor.setLength(1, at: empty), editor.makeShorter(at: empty),
            editor.toggleDot(at: empty), editor.setTuplet(3, at: empty),
            editor.makeRest(at: empty), editor.deleteBeat(at: empty),
        ] {
            #expect(!outcome.changed)
            #expect(outcome.message == "This voice has no beat here. Press I to add one.")
        }
        #expect(editor.song == original)
    }

    // MARK: Rests

    @Test func restRemovesTheNotesAndWhatHoldsThem() throws {
        let held = note(1, 0, kind: 2)
        let original = try song([
            ([beat(-1, note(1, 5), note(2, 3)), beat(-1, held)], []),
            ([beat(-1, held), beat(-1, note(1, 7))], []),
        ])
        var editor = NoteEditor(song: original, track: 0)
        #expect(editor.makeRest(at: at(0, beat: 0)).changed)
        #expect(beats(editor.song).map(\.status) == [2, 2])
        #expect(beats(editor.song).allSatisfy { $0.notes.isEmpty && $0.duration == -1 })
        #expect(beats(editor.song, bar: 1).map(\.status) == [2, nil])
        #expect(editor.undoName == "Make Rest")
        let again = editor.makeRest(at: at(0, beat: 0))
        #expect(!again.changed && again.message == "This beat is already a rest.")
        _ = editor.undo()
        #expect(editor.song == original)
    }

    // MARK: Inserting

    @Test func insertPutsARestAsLongAsTheBeatBeforeIt() throws {
        var original = try crotchets()
        original.tracks[0].measures[0].voices[0].beats[1].duration = 1
        original.tracks[0].measures[0].voices[0].beats[1].isDotted = true
        original.tracks[0].measures[0].voices[0].beats[1].tuplet = 3
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.insertBeat(at: at(960, beat: 1))
        #expect(outcome.changed)
        // The cursor is on the new rest, which starts where the old beat did.
        #expect(outcome.cursor == at(960, beat: 1))
        var expected = original
        expected.tracks[0].measures[0].voices[0].beats.insert(
            Beat(isDotted: true, status: 2, duration: 1, tuplet: 3), at: 1)
        #expect(editor.song == expected)
        #expect(editor.undoName == "Insert Beat")
        _ = editor.undo()
        #expect(editor.song == original)
    }

    @Test(arguments: [[], [Beat(status: 0)]])
    func insertInAnEmptyVoiceAddsACrotchetRest(empty: [Beat]) throws {
        var editor = NoteEditor(
            song: try song([([beat(0, note(1, 0)), beat(0, note(1, 1)), beat(-1)], empty)]),
            track: 0)
        let outcome = editor.insertBeat(at: at(960, beat: nil, voice: 1))
        #expect(outcome.cursor == at(0, beat: 0, voice: 1))
        #expect(beats(editor.song, voice: 1) == [Beat(status: 2, duration: 0)])
    }

    /// A rest between a note and the held note that continues it would cut it off, so the held
    /// note is played again, at the same fret.
    @Test func aHeldNoteCutOffByAnInsertedRestIsPlayedAgain() throws {
        let original = try song([
            (
                [beat(-1, note(1, 5)), beat(0, note(1, 0, kind: 2)), beat(0, note(1, 0, kind: 2))],
                []
            )
        ])
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.insertBeat(at: at(1920, beat: 1))
        let after = beats(editor.song)
        try #require(after.count == 4)
        #expect(after[2].notes[0].value == NoteValue(kind: 1, fret: 5))
        #expect(after[3].notes[0].value?.isTie == true)
        #expect(editor.song.tracks[0].resolvedFrets()[0][0] == [[5], [], [5], [5]])
    }

    // MARK: Deleting beats

    @Test func deleteTakesTheBeatOutOfThisVoiceOnly() throws {
        let original = try crotchets()
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.deleteBeat(at: at(960, beat: 1))
        #expect(outcome.cursor == at(960, beat: 1))  // the 2, which moved up
        #expect(beats(editor.song).map { $0.notes[0].value?.fret } == [3, 2, 0])
        #expect(beats(editor.song, voice: 1) == beats(original, voice: 1))
        #expect(editor.undoName == "Delete Beat")
        _ = editor.undo()
        #expect(editor.song == original)
    }

    @Test func deletingTheLastBeatsMovesTheCursorBackThenEmptiesTheVoice() throws {
        var editor = NoteEditor(
            song: try song([([beat(-1, note(1, 3)), beat(-1, note(1, 5))], [])]), track: 0)
        let first = editor.deleteBeat(at: at(1920, beat: 1))
        #expect(first.cursor == at(0, beat: 0))
        let second = editor.deleteBeat(at: first.cursor)
        #expect(second.changed)
        #expect(second.cursor == at(0, beat: nil))
        #expect(beats(editor.song).isEmpty)
    }

    @Test func deletingABeatRemovesTheHeldNotesThatContinueIt() throws {
        let held = note(1, 0, kind: 2)
        let original = try song([
            ([beat(0, note(1, 5)), beat(0, note(1, 7)), beat(0, held), beat(0, note(1, 3))], [])
        ])
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.deleteBeat(at: at(960, beat: 1))
        #expect(beats(editor.song).map(\.status) == [nil, 2, nil])
        // Deleting a beat that only holds leaves the rest of the held note alone.
        editor = NoteEditor(
            song: try song([
                ([beat(0, note(1, 5)), beat(0, held), beat(0, held), beat(0, note(1, 3))], [])
            ]), track: 0)
        _ = editor.deleteBeat(at: at(960, beat: 1))
        #expect(beats(editor.song).map { $0.notes.first?.value?.kind } == [1, 2, 1])
    }

    @Test func deletingAStoredTempoChangeSaysSo() throws {
        let original = try softSpot()
        let bar = 87  // bar 88: "rit." (S2.5)
        var found: (voice: Int, beat: Int, tick: Int)?
        for (voice, content) in original.tracks[0].measures[bar].voices.enumerated() {
            var tick = 0
            for (index, beat) in content.beats.enumerated() {
                if beat.mixTableChange != nil { found = (voice, index, tick) }
                tick += beat.ticks
            }
        }
        let place = try #require(found)
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.deleteBeat(
            at: at(place.tick, beat: place.beat, bar: bar, voice: place.voice))
        #expect(outcome.changed)
        #expect(
            outcome.message
                == "Deleted with this beat: the text “Poco rit.”, a tempo or sound change. ⌘Z brings it back."
        )
    }

    /// Bar 3's "Em9" is stored on the thumb's first beat.
    @Test func deletingAChordNameOrTextSaysSo() throws {
        let original = try softSpot()
        let first = try #require(original.tracks[0].measures[2].voices[1].beats.first)
        #expect(first.chord?.name == "Em9")
        var editor = NoteEditor(song: original, track: 0)
        let chord = editor.deleteBeat(at: at(0, beat: 0, bar: 2, voice: 1))
        #expect(chord.message == "Deleted with this beat: the chord name Em9. ⌘Z brings it back.")
        var written = try crotchets()
        written.tracks[0].measures[0].voices[0].beats[1].text = "Close, like speech"
        editor = NoteEditor(song: written, track: 0)
        let text = editor.deleteBeat(at: at(960, beat: 1))
        #expect(
            text.message
                == "Deleted with this beat: the text “Close, like speech”. ⌘Z brings it back.")
        #expect(editor.deleteBeat(at: at(960, beat: 1)).message == nil)
    }

    // MARK: Files

    /// Three edited copies for PyGuitarPro and MuseScore to read (`scripts/compare.sh`,
    /// `scripts/musescore-check.sh`): one whose bars still add up, one with a bar
    /// too long and one with a bar too short.
    @Test func editedCopiesForOtherReaders() throws {
        let folder = RepoFiles.root.appendingPathComponent("out/s34")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let here = at(0, beat: 0, bar: 1)
        var editor = NoteEditor(song: try softSpot(), track: 0)
        _ = editor.makeShorter(at: here)
        _ = editor.insertBeat(at: here)
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
        try Data(GP5.write(editor.song)).write(to: folder.appendingPathComponent("edited.gp5"))
        _ = editor.setLength(0, at: here)
        #expect(BarCheck(song: editor.song, track: 0).problems.keys.sorted() == [1])
        try Data(GP5.write(editor.song)).write(to: folder.appendingPathComponent("too-long.gp5"))
        _ = editor.deleteBeat(at: here)
        #expect(BarCheck(song: editor.song, track: 0).problems[1]?.first?.isTooLong == false)
        try Data(GP5.write(editor.song)).write(to: folder.appendingPathComponent("too-short.gp5"))
    }

    @Test func everyEditSurvivesSavingAndUndoesExactly() throws {
        for path in ["gp5-examples/soft-spot.gp5", "gp5-examples/no-punctuation.gp5"] {
            let original = try GP5.read(Array(RepoFiles.data(path)))
            var editor = NoteEditor(song: original, track: 0)
            let map = CursorMap(song: original, track: 0)
            let start = map.start
            let edits: [(inout NoteEditor) -> EditOutcome] = [
                { $0.setLength(2, at: start) }, { $0.toggleDot(at: start) },
                { $0.setTuplet(5, at: start) }, { $0.insertBeat(at: start) },
                { $0.setLength(-1, at: start) }, { $0.deleteBeat(at: start) },
                { $0.makeRest(at: start) },
            ]
            for edit in edits {
                #expect(edit(&editor).changed)
                #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
            }
            for _ in edits { _ = editor.undo() }
            #expect(editor.song == original)
        }
    }
}
