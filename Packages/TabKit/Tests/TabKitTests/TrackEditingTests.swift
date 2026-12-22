import Testing

@testable import TabKit

/// Changing a track's tuning and capo (S3.8, choices 1a 2a: the fret numbers stay).
@Suite struct TrackEditingTests {
    private let cursor = TabCursor(bar: 0, tick: 0, string: 2, voice: 0, beat: 0)

    @Test func presetsAreTheUsualTunings() {
        let names = TuningPreset.all.map { preset in
            preset.name + ": " + preset.pitches.map(SongOverview.noteName).joined(separator: " ")
        }
        #expect(
            names == [
                "Standard: E A D G B E", "Drop D: D A D G B E", "Double drop D: D A D G B D",
                "DADGAD: D A D G A D", "Open G: D G D G B D", "Open D: D A D G♭ A D",
                "Half-step down: E♭ A♭ D♭ G♭ B♭ E♭",
            ])
        // No string goes more than a tone and a half from standard, and none goes up.
        for preset in TuningPreset.all {
            for (pitch, standard) in zip(preset.pitches, [40, 45, 50, 55, 59, 64]) {
                #expect((0...3).contains(standard - pitch))
            }
        }
    }

    @Test(arguments: RepoFiles.realExamples)
    func aNewTuningKeepsEveryFretAndIsOneUndoStep(_ path: String) throws {
        let original = try GP5.read(Array(RepoFiles.data(path)))
        var editor = NoteEditor(song: original, track: 0)
        #expect(editor.trackSettings.pitches == [40, 45, 50, 55, 59, 64])
        let outcome = editor.setTuning([38, 45, 50, 55, 57, 62], at: cursor)
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == cursor)
        #expect(editor.trackSettings.pitches == [38, 45, 50, 55, 57, 62])
        #expect(editor.song.tracks[0].resolvedFrets() == original.tracks[0].resolvedFrets())
        #expect(editor.undoName == "Tuning")
        #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
        #expect(editor.undo() == cursor)
        #expect(editor.song == original)
        #expect(editor.redo() == cursor)
        #expect(editor.setTuning([40, 45, 50, 55, 59, 64], at: cursor).changed)
        #expect(editor.song == original)
    }

    @Test func theCapoIsNoneToTwelveAndChangesNothingElse() throws {
        let original = Song.blank()
        var editor = NoteEditor(song: original, track: 0)
        #expect(editor.trackSettings.capo == 0)
        #expect(editor.setCapo(4, at: cursor).changed)
        #expect(editor.trackSettings.capo == 4 && editor.undoName == "Capo")
        var expected = original
        expected.tracks[0].capo = 4
        #expect(editor.song == expected)
        #expect(!editor.setCapo(4, at: cursor).changed)
        for fret in [-1, 13] {
            #expect(editor.setCapo(fret, at: cursor).message == "The capo can be at frets 1 to 12.")
        }
        #expect(editor.song == expected)
        _ = editor.undo()
        #expect(editor.song == original)
    }

    @Test func impossibleTuningsAreRefused() throws {
        var editor = NoteEditor(song: Song.blank(), track: 0)
        let before = editor.song
        #expect(!editor.setTuning([40, 45, 50, 55, 59, 64], at: cursor).changed)
        #expect(editor.setTuning([40, 45], at: cursor).message != nil)
        #expect(
            editor.setTuning([20, 45, 50, 55, 59, 64], at: cursor).message
                == "This string can’t be tuned any lower.")
        #expect(
            editor.setTuning([40, 45, 50, 55, 59, 89], at: cursor).message
                == "This string can’t be tuned any higher.")
        #expect(editor.song == before && editor.undoName == nil)
    }

    @Test func otherTracksAndTheUnusedSlotStay() throws {
        var song = Song.blank()
        song.tracks.append(song.tracks[0])
        song.tracks[1].tuning[6] = 35
        var editor = NoteEditor(song: song, track: 1)
        _ = editor.setTuning([38, 45, 50, 55, 59, 64], at: cursor)
        _ = editor.setCapo(3, at: cursor)
        #expect(editor.song.tracks[0] == song.tracks[0])
        #expect(editor.song.tracks[1].tuning == [64, 59, 55, 50, 45, 38, 35])
    }

    /// .gp5 stores an artificial harmonic by its sound, so it has to follow its string.
    @Test func artificialHarmonicsAreTouchedAtTheSameFret() throws {
        for above in NoteEditor.harmonicPlaces {
            var song = Song.blank()
            song.tracks[0].measures[0].voices[0].beats = [
                Beat(notes: [Note(string: 6, value: NoteValue(kind: 1, fret: 3))]),
                Beat(notes: [Note(string: 2, value: NoteValue(kind: 1, fret: 5))]),
            ]
            var editor = NoteEditor(song: song, track: 0)
            let low = TabCursor(bar: 0, tick: 0, string: 6, voice: 0, beat: 0)
            let high = TabCursor(bar: 0, tick: 960, string: 2, voice: 0, beat: 1)
            for place in [low, high] {
                _ = editor.setHarmonic(.artificialHarmonic, fretsAbove: above, at: place)
            }
            let before = editor.song
            #expect(editor.setTuning([38, 45, 50, 55, 59, 64], at: low).changed)
            #expect(editor.techniques(at: low)?.harmonicFretsAbove == above)
            #expect(editor.techniques(at: high)?.harmonicFretsAbove == above)
            _ = editor.setTuning([40, 45, 50, 55, 59, 64], at: low)
            #expect(editor.song == before)
        }
    }
}
