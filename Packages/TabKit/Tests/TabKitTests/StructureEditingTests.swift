import Foundation
import Testing

@testable import TabKit

/// Inserting and deleting bars, and the settings of a bar: signatures, tempo, repeats, endings,
/// directions and the double bar (S3.5).
@Suite struct StructureEditingTests {
    private func read(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    private func softSpot() throws -> Song { try read("gp5-examples/soft-spot.gp5") }
    /// Six bars, two tracks: repeats, endings, 3/4 and D major in bar 5, directions.
    private func structure() throws -> Song { try read("Fixtures/generated/structure.gp5") }

    private func at(_ bar: Int) -> TabCursor {
        TabCursor(bar: bar, tick: 0, string: 2, voice: 0, beat: 0)
    }

    private func signatures(_ song: Song) -> [String] {
        song.measureHeaders.indices.map {
            let signature = song.timeSignature(ofBar: $0)
            return "\(signature.numerator)/\(signature.denominator)"
        }
    }

    private func reread(_ song: Song) throws -> Song { try GP5.read(try GP5.write(song)) }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret))
    }

    // MARK: Inserting

    @Test func insertingAfterAddsARestInEveryTrackAndMovesEverythingAlong() throws {
        let original = try structure()
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.insertBar(after: true, at: at(0))
        let song = editor.song
        #expect(outcome.changed)
        #expect(outcome.message == "Inserted bar 2 in every track. ⌘Z takes it out.")
        #expect(
            outcome.cursor == TabCursor(bar: 1, tick: 0, string: 2, voice: 0, beat: 0))
        try #require(song.measureHeaders.count == 7)
        for (track, before) in zip(song.tracks, original.tracks) {
            #expect(track.measures.count == 7)
            #expect(track.measures[1].voices[0].beats == [Beat(status: 2, duration: -2)])
            #expect(track.measures[1].voices[1].beats.isEmpty)
            #expect(Array(track.measures[2...]) == Array(before.measures[1...]))
        }
        // The bars' own settings move with them, and so do the directions (stored by number).
        #expect(Array(song.measureHeaders[2...]) == Array(original.measureHeaders[1...]))
        #expect(
            song.header.directions == original.header.directions.map { $0 >= 2 ? $0 + 1 : $0 })
        #expect(signatures(song) == ["4/4", "4/4", "4/4", "4/4", "4/4", "3/4", "4/4"])
        #expect(editor.undoName == "Insert Bar")
        #expect(editor.undo() == at(0))
        #expect(editor.song == original)
    }

    @Test func insertingBeforeKeepsAChangeWithItsOwnBar() throws {
        var editor = NoteEditor(song: try structure(), track: 0)
        let outcome = editor.insertBar(after: false, at: at(4))  // bar 5 changes to 3/4
        #expect(outcome.cursor.bar == 4)
        #expect(
            signatures(editor.song) == ["4/4", "4/4", "4/4", "4/4", "4/4", "3/4", "4/4"])
        #expect(editor.song.measureHeaders[4].keyChange == nil)
        #expect(editor.song.measureHeaders[5].keyChange == KeyChange(root: 2, type: 0))
    }

    @Test func insertingBeforeBar1StartsTheSongTheSameWay() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.insertBar(after: false, at: at(0))
        #expect(outcome.message == "Inserted bar 1. ⌘Z takes it out.")  // one track
        let headers = editor.song.measureHeaders
        try #require(headers.count == 90)
        #expect(headers[0].numerator == 4 && headers[0].denominator == 4)
        #expect(headers[0].beams == [2, 2, 2, 2])
        #expect(headers[0].keyChange == original.measureHeaders[0].keyChange)
        #expect(headers[0].marker == nil)
        #expect(headers[1].marker?.title == "Intro")
        #expect(try reread(editor.song) == editor.song)
    }

    /// The rest fills the bar whatever its signature, so a new bar is never flagged.
    @Test(arguments: [
        (4, 4), (2, 4), (3, 4), (5, 4), (6, 8), (7, 8), (9, 8), (12, 8), (2, 2), (5, 16), (3, 32),
    ])
    func theNewBarsRestFillsIt(beats: Int, unit: Int) throws {
        var editor = NoteEditor(song: Song.blank(), track: 0)
        _ = editor.setTimeSignature(beats: beats, unit: unit, at: at(0))
        _ = editor.insertBar(after: true, at: at(0))
        try #require(editor.song.measureHeaders.count == 2)
        #expect(BarCheck(song: editor.song, track: 0).problems[1] == nil)
        let rests = editor.song.tracks[0].measures[1].voices[0].beats
        #expect(!rests.isEmpty && rests.allSatisfy { $0.status == 2 })
        if (beats, unit) == (3, 4) {
            #expect(rests == [Beat(isDotted: true, status: 2, duration: -1)])
        }
        if (beats, unit) == (2, 4) { #expect(rests == [Beat(status: 2, duration: -1)]) }
    }

    @Test func aBarInsertedInsideAnEndingOrASwungPassageJoinsIt() throws {
        var song = try structure()
        for bar in 1...3 {
            song.measureHeaders[bar].repeatAlternative = 1
            song.measureHeaders[bar].tripletFeel = 1
        }
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.insertBar(after: true, at: at(1))
        #expect(editor.song.measureHeaders[2].repeatAlternative == 1)
        #expect(editor.song.measureHeaders[2].tripletFeel == 1)
        _ = editor.insertBar(after: true, at: at(4))
        try #require(editor.song.measureHeaders.count == 8)
        #expect(editor.song.measureHeaders[5].repeatAlternative == nil)
    }

    /// A new bar comes between a note and the note that held it on: that one is played again.
    @Test func aHeldNoteCutOffByANewBarIsPlayed() throws {
        var song = try structure()
        song.tracks[0].measures[0].voices[0].beats = [Beat(duration: -2, notes: [note(1, 7)])]
        song.tracks[0].measures[1].voices[0].beats = [
            Beat(duration: -1, notes: [note(1, 0, kind: 2)]),
            Beat(duration: -1, notes: [note(1, 0, kind: 2)]),
        ]
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.insertBar(after: true, at: at(0))
        try #require(editor.song.measureHeaders.count == 7)
        let beats = editor.song.tracks[0].measures[2].voices[0].beats
        #expect(beats[0].notes[0].value == NoteValue(kind: 1, fret: 7))
        #expect(beats[1].notes[0].value?.isTie == true)
        #expect(editor.song.tracks[0].resolvedFrets()[2][0] == [[7], [7]])
    }

    @Test func lyricsKeepStartingAtTheirBar() throws {
        var song = try structure()
        song.header.lyrics.lines[0] = LyricLine(startingMeasure: 3, text: "words")
        song.header.lyrics.lines[1] = LyricLine(startingMeasure: 1, text: "")
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.insertBar(after: false, at: at(0))
        #expect(editor.song.header.lyrics.lines[0].startingMeasure == 4)
        #expect(editor.song.header.lyrics.lines[1].startingMeasure == 1)
        _ = editor.deleteBar(at: at(1))
        #expect(editor.song.header.lyrics.lines[0].startingMeasure == 3)
        _ = editor.deleteBar(at: at(2))  // the bar they start in
        #expect(editor.song.header.lyrics.lines[0].startingMeasure == 3)
    }

    /// Some files leave out the very last bar's line-break byte.
    @Test func barsAfterAFileThatEndsEarlyCanStillBeSaved() throws {
        var song = try structure()
        song.tracks[1].measures[5].lineBreak = nil
        song.trailingBytes = []
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.insertBar(after: true, at: at(5))
        #expect(try reread(editor.song) == editor.song)
        _ = editor.deleteBar(at: at(6))
        _ = editor.deleteBar(at: at(5))
        #expect(try reread(editor.song) == editor.song)
    }

    // MARK: Deleting (choice 3b: everything goes with the bar)

    @Test func deletingTakesEverythingOnTheBarWithIt() throws {
        let original = try structure()
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.deleteBar(at: at(4))  // 3/4, D major, swing
        #expect(outcome.message == "Deleted bar 5 in every track. ⌘Z brings it back.")
        #expect(outcome.cursor.bar == 4 && outcome.cursor.tick == 0)
        #expect(signatures(editor.song) == ["4/4", "4/4", "4/4", "4/4", "4/4"])
        #expect(editor.song.tracks.allSatisfy { $0.measures.count == 5 })
        #expect(editor.undoName == "Delete Bar")
        _ = editor.undo()
        #expect(editor.song == original)
        // Directions on the bar go; later ones follow their bars.
        _ = editor.deleteBar(at: at(1))  // repeat start and Segno
        let directions = editor.song.header.directions
        #expect(directions[SongDirection.segno.rawValue] == -1)
        #expect(directions[SongDirection.fine.rawValue] == 3)
        #expect(directions[SongDirection.dalSegnoAlFine.rawValue] == 5)
        #expect(try reread(editor.song) == editor.song)
    }

    @Test func laterBarsFollowTheEarlierSignature() throws {
        var editor = NoteEditor(song: try softSpot(), track: 0)
        _ = editor.setTimeSignature(beats: 3, unit: 4, at: at(4))
        _ = editor.deleteBar(at: at(4))
        #expect(Set(signatures(editor.song)) == ["4/4"])
    }

    @Test func deletingBar1KeepsHowTheSongStarts() throws {
        var song = try softSpot()
        song.measureHeaders[0].numerator = 3
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.deleteBar(at: at(0))
        #expect(editor.song.measureHeaders[0].numerator == 3)
        #expect(editor.song.measureHeaders[0].denominator == 4)
        #expect(
            editor.song.measureHeaders[0].keyChange == song.measureHeaders[0].keyChange)
        #expect(editor.song.measureHeaders[0].marker == nil)
        #expect(try reread(editor.song) == editor.song)
    }

    @Test func deletingTheLastBarMovesTheCursorBack() throws {
        var editor = NoteEditor(song: try structure(), track: 0)
        #expect(editor.deleteBar(at: at(5)).cursor.bar == 4)
    }

    @Test func theOnlyBarStays() throws {
        var editor = NoteEditor(song: Song.blank(), track: 0)
        let outcome = editor.deleteBar(at: at(0))
        #expect(!outcome.changed && outcome.message == "A song needs at least one bar.")
    }

    /// The next bar loses nothing: a note held on from the deleted bar is played there instead.
    @Test func aNoteHeldFromADeletedBarIsPlayed() throws {
        var song = try structure()
        song.tracks[0].measures[0].voices[0].beats = [Beat(duration: -2, notes: [note(1, 3)])]
        song.tracks[0].measures[1].voices[0].beats = [Beat(duration: -2, notes: [note(1, 7)])]
        song.tracks[0].measures[2].voices[0].beats = [
            Beat(duration: -2, notes: [note(1, 0, kind: 2)])
        ]
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.deleteBar(at: at(1))
        #expect(
            editor.song.tracks[0].measures[1].voices[0].beats[0].notes[0].value
                == NoteValue(kind: 1, fret: 7))
        // When the deleted bar only held it too, it goes on being held.
        song.tracks[0].measures[1].voices[0].beats[0].notes[0].value?.kind = 2
        editor = NoteEditor(song: song, track: 0)
        _ = editor.deleteBar(at: at(1))
        #expect(
            editor.song.tracks[0].measures[1].voices[0].beats[0].notes[0].value?.isTie == true)
        #expect(editor.song.tracks[0].resolvedFrets()[1][0] == [[3]])
    }

    /// GP5 lets a held note follow later than the bar's first beat, or bars later.
    @Test func aNoteHeldOnLaterKeepsItsFretToo() throws {
        var song = try structure()
        song.tracks[0].measures[0].voices[0].beats = [Beat(duration: -2, notes: [note(1, 3)])]
        song.tracks[0].measures[1].voices[0].beats = [Beat(duration: -2, notes: [note(1, 7)])]
        song.tracks[0].measures[2].voices[0].beats = [Beat(duration: -2, notes: [note(2, 5)])]
        song.tracks[0].measures[3].voices[0].beats = [
            Beat(duration: -1, notes: [note(2, 1)]),
            Beat(duration: -1, notes: [note(1, 0, kind: 2)]),
        ]
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.deleteBar(at: at(1))
        #expect(editor.song.tracks[0].resolvedFrets()[2][0] == [[1], [7]])
    }

    // MARK: Time signature (1a: until the next change; 2a: notes stay)

    @Test func aTimeSignatureLastsUntilTheNextChange() throws {
        let original = try structure()
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.setTimeSignature(beats: 2, unit: 4, at: at(2))
        #expect(outcome.changed && outcome.cursor == at(2))
        #expect(signatures(editor.song) == ["4/4", "4/4", "2/4", "2/4", "3/4", "4/4"])
        #expect(editor.song.measureHeaders[2].beams == [2, 2, 0, 0])
        #expect(editor.song.measureHeaders[3].numerator == nil)
        #expect(editor.song.tracks == original.tracks)
        #expect(editor.undoName == "Change Time Signature")
        #expect(try reread(editor.song) == editor.song)
        // Back to what comes before it: no change is left behind.
        _ = editor.setTimeSignature(beats: 4, unit: 4, at: at(2))
        #expect(editor.song.measureHeaders[2].numerator == nil)
        #expect(editor.song.measureHeaders[2].beams.isEmpty)
        #expect(editor.song == original)
    }

    /// Notes stay as they are, but a bar with nothing except rests that filled it still does.
    @Test func aBarOfRestsStillFitsAfterATimeSignatureChange() throws {
        var song = try structure()
        song.tracks[0].measures[1].voices[0].beats = [Beat(duration: -2, notes: [note(1, 3)])]
        song.tracks[0].measures[2].voices[0].beats = [
            Beat(status: 2, duration: -1), Beat(status: 2, duration: -1),
        ]
        song.tracks[0].measures[3].voices[0].beats = [Beat(status: 2, duration: 0)]
        song.tracks[1].measures[2].voices[1].beats = [Beat(status: 2, duration: -2)]
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.setTempo(80, at: at(2))
        _ = editor.setTimeSignature(beats: 2, unit: 4, at: at(1))
        let tracks = editor.song.tracks
        #expect(tracks[0].measures[1] == song.tracks[0].measures[1])  // a note: untouched
        #expect(tracks[0].measures[2].voices[0].beats.map(\.duration) == [-1])
        #expect(tracks[0].measures[2].voices[0].beats[0].mixTableChange?.tempo == 80)
        #expect(tracks[0].measures[3] == song.tracks[0].measures[3])  // didn't fill its bar
        #expect(tracks[1].measures[2].voices[1].beats == [Beat(status: 2, duration: -1)])
        #expect(BarCheck(song: editor.song, track: 0).problems.keys.sorted() == [1, 3])
    }

    /// The cursor stays on a beat that is still there.
    @Test func theCursorStaysOnABeatWhenRestsAreRefilled() throws {
        var song = try structure()
        song.tracks[0].measures[2].voices[0].beats = [
            Beat(status: 2, duration: -1), Beat(status: 2, duration: -1),
        ]
        var editor = NoteEditor(song: song, track: 0)
        let onSecond = TabCursor(bar: 2, tick: 1920, string: 2, voice: 0, beat: 1)
        let outcome = editor.setTimeSignature(beats: 2, unit: 4, at: onSecond)
        #expect(outcome.cursor == at(2))
        #expect(editor.undo() == onSecond)
    }

    /// Files can store only the half that changes, or store the same signature again.
    @Test func halfStoredAndRepeatedSignaturesAreHandled() throws {
        var song = try structure()
        song.measureHeaders[3].numerator = 4  // the same again: not a change
        song.measureHeaders[3].beams = [2, 2, 2, 2]
        song.measureHeaders[4].denominator = nil  // only 4 → 3
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.setTimeSignature(beats: 6, unit: 8, at: at(1))
        #expect(signatures(editor.song) == ["4/4", "6/8", "6/8", "6/8", "3/4", "4/4"])
        #expect(editor.song.measureHeaders[1].beams == [3, 3, 0, 0])
        #expect(try reread(editor.song) == editor.song)
    }

    @Test func impossibleTimeSignaturesAreRefused() throws {
        var editor = NoteEditor(song: try structure(), track: 0)
        for (beats, unit) in [(0, 4), (33, 4), (4, 3), (4, 0), (4, 64), (400, 4)] {
            let outcome = editor.setTimeSignature(beats: beats, unit: unit, at: at(0))
            #expect(!outcome.changed)
            #expect(
                outcome.message
                    == "A time signature is 1 to 32 over 1, 2, 4, 8, 16 or 32, such as 3/4.")
        }
    }

    // MARK: Key and tempo

    @Test func aKeyLastsUntilTheNextChangeAndMovesNoFret() throws {
        let original = try structure()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.setKey(sharps: 0, isMinor: true, at: at(2))  // A minor
        #expect(editor.song.measureHeaders[2].keyChange == KeyChange(root: 0, type: 1))
        #expect(editor.song.measureHeaders[4].keyChange == KeyChange(root: 2, type: 0))
        #expect(editor.song.tracks == original.tracks)
        #expect(editor.barSettings(at: 3)?.keyIsMinor == true)
        #expect(editor.barSettings(at: 3)?.keyChangesHere == false)
        #expect(editor.undoName == "Change Key")
        _ = editor.setKey(sharps: 0, isMinor: false, at: at(2))
        #expect(editor.song == original)
        _ = editor.setKey(sharps: -3, isMinor: false, at: at(0))
        #expect(editor.song.header.key == -3)
        #expect(editor.song.measureHeaders[0].keyChange == KeyChange(root: -3, type: 0))
        #expect(try reread(editor.song) == editor.song)
    }

    @Test func theSongsTempoIsBar1s() throws {
        var editor = NoteEditor(song: try softSpot(), track: 0)
        _ = editor.setTempo(96, at: at(0))
        #expect(editor.song.header.tempo == 96)
        #expect(editor.song.header.tempoName == "Relaxed")
        #expect(editor.undoName == "Change Tempo")
    }

    @Test(arguments: ["gp5-examples/soft-spot.gp5", "Fixtures/generated/new-song.gp5"])
    func aTempoChangeCanBeAddedChangedAndRemoved(path: String) throws {
        var editor = NoteEditor(song: try read(path), track: 0)  // 5.00 and 5.10
        _ = editor.insertBar(after: true, at: at(0))
        try #require(editor.song.measureHeaders.count > 1)
        let original = editor.song
        let before = try #require(editor.barSettings(at: 1)?.tempo)
        _ = editor.setTempo(80, at: at(1))
        #expect(editor.song.tracks[0].measures[1].voices[0].beats[0].mixTableChange?.tempo == 80)
        #expect(editor.barSettings(at: 0)?.tempo == before)
        #expect(editor.barSettings(at: 1)?.tempo == 80)
        #expect(editor.barSettings(at: 1)?.tempoChangesHere == true)
        #expect(try reread(editor.song) == editor.song)
        _ = editor.setTempo(90, at: at(1))
        #expect(editor.barSettings(at: 1)?.tempo == 90)
        _ = editor.setTempo(nil, at: at(1))
        #expect(editor.song == original)
        _ = editor.setTempo(80, at: at(1))
        _ = editor.setTempo(before, at: at(1))  // the tempo it already had: no change is left
        #expect(editor.song == original)
    }

    /// Removing a tempo change keeps the volume and other changes stored with it.
    @Test func otherSoundChangesOnTheBeatStay() throws {
        var editor = NoteEditor(song: try structure(), track: 0)
        _ = editor.insertBar(after: true, at: at(0))
        _ = editor.setTempo(80, at: at(1))
        try #require(editor.song.measureHeaders.count == 7)
        var song = editor.song
        song.tracks[0].measures[1].voices[0].beats[0].mixTableChange?.levels[0] = 10
        song.tracks[0].measures[1].voices[0].beats[0].mixTableChange?.transitions = [1, 0]
        editor = NoteEditor(song: song, track: 0)
        _ = editor.setTempo(nil, at: at(1))
        let mix = editor.song.tracks[0].measures[1].voices[0].beats[0].mixTableChange
        #expect(mix?.tempo == -1 && mix?.levels[0] == 10 && mix?.transitions == [1])
        #expect(try reread(editor.song) == editor.song)
    }

    @Test func impossibleTemposAreRefused() throws {
        var editor = NoteEditor(song: try structure(), track: 0)
        for tempo in [0, 19, 401] {
            #expect(
                editor.setTempo(tempo, at: at(0)).message == "A tempo is from 20 to 400.")
        }
        // The fixture's bars are empty in both tracks: no beat can carry a change.
        #expect(
            editor.setTempo(90, at: at(2)).message
                == "This bar has no beat to carry a tempo. Press I to add a rest first.")
    }

    // MARK: Repeats, endings, directions, double bar

    @Test func repeatsEndingsAndDoubleBars() throws {
        let original = try softSpot()
        var editor = NoteEditor(song: original, track: 0)
        _ = editor.setRepeatStart(true, at: at(1))
        _ = editor.setRepeatEnd(times: 3, at: at(3))
        _ = editor.setEnding(1, true, at: at(3))
        _ = editor.setEnding(2, true, at: at(4))
        _ = editor.setEnding(3, true, at: at(4))
        _ = editor.setDoubleBar(true, at: at(5))
        let headers = editor.song.measureHeaders
        #expect(headers[1].isRepeatOpen)
        #expect(headers[3].repeatClose == 3)  // stored as the number of times played
        #expect(headers[3].repeatAlternative == 1 && headers[4].repeatAlternative == 6)
        #expect(headers[5].hasDoubleBar)
        let settings = try #require(editor.barSettings(at: 4))
        #expect(settings.endings == [2, 3] && settings.repeatTimes == nil)
        #expect(editor.barSettings(at: 3)?.repeatTimes == 3)
        #expect(try reread(editor.song) == editor.song)
        _ = editor.setRepeatStart(false, at: at(1))
        _ = editor.setRepeatEnd(times: nil, at: at(3))
        _ = editor.setEnding(1, false, at: at(3))
        _ = editor.setEnding(2, false, at: at(4))
        _ = editor.setEnding(3, false, at: at(4))
        _ = editor.setDoubleBar(false, at: at(5))
        #expect(editor.song == original)
        #expect(
            editor.setRepeatEnd(times: 1, at: at(3)).message
                == "A repeated passage is played 2 to 99 times.")
    }

    @Test func aDirectionIsInOnePlaceAndMovesWhenChosenElsewhere() throws {
        var editor = NoteEditor(song: try structure(), track: 0)  // Segno in bar 2
        #expect(editor.barSettings(at: 1)?.directions == [.segno])
        let outcome = editor.setDirection(.segno, true, at: at(2))
        #expect(outcome.message == "Segno moved here from bar 2.")
        #expect(editor.barSettings(at: 1)?.directions == [])
        #expect(editor.barSettings(at: 2)?.directions == [.segno])
        #expect(editor.setDirection(.toCoda, true, at: at(2)).message == nil)
        #expect(editor.barSettings(at: 2)?.directions == [.segno, .toCoda])
        _ = editor.setDirection(.segno, false, at: at(2))
        #expect(editor.barSettings(at: 2)?.directions == [.toCoda])
        #expect(editor.undoName == "Change Directions")
        #expect(SongDirection.allCases.count == 19)
        #expect(SongDirection.dalSegnoAlCoda.title == "D.S. al Coda")
    }

    @Test func theSettingsDescribeTheBar() throws {
        let editor = NoteEditor(song: try structure(), track: 0)
        let bar5 = try #require(editor.barSettings(at: 4))
        #expect(bar5.bar == 4 && bar5.barCount == 6)
        #expect(bar5.beatsPerBar == 3 && bar5.beatUnit == 4 && bar5.timeSignatureChangesHere)
        #expect(bar5.keySharps == 2 && !bar5.keyIsMinor && bar5.keyChangesHere)
        #expect(bar5.tempo == 120 && !bar5.tempoChangesHere)
        #expect(editor.barSettings(at: 1)?.repeatStarts == true)
        #expect(editor.barSettings(at: 1)?.timeSignatureChangesHere == false)
        #expect(editor.barSettings(at: 5)?.hasDoubleBar == true)
        #expect(editor.barSettings(at: 6) == nil)
    }

    @Test func nothingChangesWhenTheSettingIsAlreadySo() throws {
        var editor = NoteEditor(song: try structure(), track: 0)
        #expect(!editor.setTimeSignature(beats: 3, unit: 4, at: at(4)).changed)
        #expect(!editor.setKey(sharps: 2, isMinor: false, at: at(4)).changed)
        #expect(!editor.setTempo(120, at: at(4)).changed)
        #expect(!editor.setRepeatStart(true, at: at(1)).changed)
        #expect(!editor.setDirection(.segno, true, at: at(1)).changed)
        #expect(editor.undoName == nil)
    }

    // MARK: Whole songs

    @Test func editsToRealSongsSurviveSavingAndUndoExactly() throws {
        for path in ["gp5-examples/soft-spot.gp5", "gp5-examples/no-punctuation.gp5"] {
            let original = try read(path)
            var editor = NoteEditor(song: original, track: 0)
            let edits: [(inout NoteEditor) -> EditOutcome] = [
                { $0.insertBar(after: true, at: at(3)) },
                { $0.setTimeSignature(beats: 2, unit: 4, at: at(4)) },
                { $0.setTimeSignature(beats: 4, unit: 4, at: at(5)) },
                { $0.setKey(sharps: 4, isMinor: true, at: at(10)) },
                { $0.setTempo(90, at: at(10)) },
                { $0.setRepeatStart(true, at: at(1)) },
                { $0.setRepeatEnd(times: 2, at: at(3)) },
                { $0.setEnding(1, true, at: at(3)) },
                { $0.setEnding(2, true, at: at(4)) },
                { $0.setDirection(.coda, true, at: at(20)) },
                { $0.setDoubleBar(true, at: at(12)) },
                { $0.deleteBar(at: at(30)) },
                { $0.insertBar(after: false, at: at(0)) },
                { $0.deleteBar(at: at(0)) },
            ]
            for edit in edits {
                #expect(edit(&editor).changed)
                #expect(try reread(editor.song) == editor.song)
            }
            let folder = RepoFiles.root.appendingPathComponent("out/s35")
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true)
            try Data(GP5.write(editor.song)).write(
                to: folder.appendingPathComponent("edited-" + (path as NSString).lastPathComponent))
            for _ in edits { _ = editor.undo() }
            #expect(editor.song == original)
        }
    }
}
