import Testing

@testable import TabKit

/// Saving: unchanged songs come back byte for byte; edited songs come back exactly as edited.
/// (PyGuitarPro and MuseScore check the edited files in scripts/writer-check.sh.)
@Suite struct GP5RoundTripTests {
    @Test(arguments: RepoFiles.allFixtures)
    func unchangedSongRoundTripsIdentically(fixture: String) throws {
        let original = Array(try RepoFiles.data(fixture))
        let song = try GP5.read(original)
        #expect(try GP5.read(GP5.write(song)) == song)
        #expect(RoundTrip.report(original).hasPrefix("IDENTICAL"))
    }

    @Test(arguments: RepoFiles.allFixtures)
    func editedSongRoundTripsExactlyAsEdited(fixture: String) throws {
        let original = try GP5.read(Array(RepoFiles.data(fixture)))
        var edited = original
        try WriterExercise.apply(to: &edited)
        #expect(edited != original)
        #expect(try GP5.read(GP5.write(edited)) == edited)
    }

    @Test func editsAreVisibleAfterSaving() throws {
        var song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let notesBefore = song.tracks[0].measures.flatMap(\.voices).flatMap(\.beats).map(
            \.notes.count
        ).reduce(0, +)
        try WriterExercise.apply(to: &song)
        let saved = try GP5.read(GP5.write(song))
        #expect(saved.header.title == "Soft Spot (edited é)")
        #expect(saved.header.tempo == 77)
        #expect(saved.measureHeaders[0].marker?.title == "Edited marker")
        #expect(saved.measureHeaders[0].keyChange == KeyChange(root: 2, type: 0))
        let first = saved.tracks[0].measures[0].voices[0].beats[0]
        #expect(first.text == "(T) edited")
        #expect(first.chord?.name == "Am")
        #expect(first.notes[0].effects?.bend?.points.count == 3)
        // Voice 2 of bar 1 is full here, so its first beat gets text (a rest would overfill the bar).
        #expect(saved.tracks[0].measures[0].voices[1].beats[0].text == "voice 2 edited")
        let notesAfter = saved.tracks[0].measures.flatMap(\.voices).flatMap(\.beats).map(
            \.notes.count
        ).reduce(0, +)
        #expect(notesAfter == notesBefore - 1)  // one note removed
    }

    @Test func emptyVoiceTwoGetsARest() throws {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        try WriterExercise.apply(to: &song)
        let saved = try GP5.read(GP5.write(song))
        #expect(saved.tracks[0].measures[0].voices[1].beats.map(\.status) == [2])
    }

    @Test func reportNamesTheFirstDifference() {
        let bytes: [UInt8] = Array("not a gp5 file at all".utf8)
        #expect(RoundTrip.report(bytes).hasPrefix("CAN'T READ"))
    }
}
