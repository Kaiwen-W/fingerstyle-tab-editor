import Foundation
import Testing

@testable import TabKit

/// Bars → voices → beats → notes. Techniques are read here too (the file can't be walked without
/// them) but are checked against PyGuitarPro in S1.5.
@Suite struct GP5BeatTests {
    @Test(arguments: RepoFiles.allFixtures)
    func notesMatchPyGuitarPro(fixture: String) throws {
        let song = try GP5.read(Array(RepoFiles.data(fixture)))
        let ours = ReferenceJSON.document(song)["measures"]
        let reference = try RepoFiles.reference(for: fixture)["measures"]
        let differences = ours.differences(from: reference, path: "measures")
        #expect(differences.isEmpty, "\(differences.prefix(20).joined(separator: "\n"))")
    }

    @Test(arguments: RepoFiles.allFixtures)
    func wholeFileIsReproducedExactly(fixture: String) throws {
        let original = Array(try RepoFiles.data(fixture))
        #expect(try GP5.write(GP5.read(original)) == original)
    }

    @Test func barsBelongToTracksAndHaveTwoVoices() throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        #expect(song.tracks[0].measures.count == 89)
        #expect(song.tracks[0].measures.allSatisfy { $0.voices.count == 2 })
    }

    @Test func readsFretsDurationsAndStrings() throws {
        let song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        let beats = song.tracks[0].measures[0].voices[0].beats
        #expect(beats.map(\.duration) == [0, 0, 0, 0])  // stored value 0 = quarter note
        #expect(beats.map { $0.notes.map(\.string) } == [[2], [2], [2], [2]])
        #expect(beats.map { $0.notes.compactMap(\.value?.fret) } == [[0], [2], [3], [5]])
    }

    @Test func tiedNoteContinuesThePreviousNoteNotAnIdenticalEarlierTie() throws {
        // no-punctuation.gp5 bar 47, voice 1: beat 9 ties string 2 from fret 3 (beat 8). MuseScore
        // reads D#4 tied from D#4 (fret 3 + capo 1). PyGuitarPro 0.11 says 0: its lookup matches an
        // identical earlier tie (beat 3); our reference tooling patches that (tools/pygp/pygp.py).
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/no-punctuation.gp5")))
        let frets = song.tracks[0].resolvedFrets()[46][0]
        #expect(frets[7] == [3])
        #expect(frets[8] == [3])
        #expect(frets[2] == [0])  // the earlier tie, after fret 0
    }

    @Test func dataAfterTheLastBarIsKept() throws {
        let original = Array(try RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")) + [1, 2, 3]
        let song = try GP5.read(original)
        #expect(song.trailingBytes == [1, 2, 3])
        #expect(try GP5.write(song) == original)
    }

    @Test func missingFinalLineBreakByteIsTolerated() throws {
        // PyGuitarPro accepts files whose very last byte (the last bar's line break) is missing.
        let original = Array(try RepoFiles.data("Fixtures/generated/lyrics-thump.gp5").dropLast())
        let song = try GP5.read(original)
        #expect(song.tracks[0].measures.last?.lineBreak == nil)
        #expect(try GP5.write(song) == original)
    }

    @Test func refusesNotesThatDoNotFitTheTrack() throws {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        song.tracks[0].measures[0].voices[0].beats[0].notes[0].string = 7  // 6-string track
        #expect(throws: GP5Error.self) {
            try GP5.write(song)
        }
    }

    @Test func negativeBeatCountThrows() throws {
        var song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        song.tracks[0].measures[0].voices[0].beats = []
        var bytes = try GP5.write(song)
        // The first bar's first voice now stores "0 beats"; make that -1.
        var structure = ByteWriter()
        try GP5HeaderCodec.write(song.header, measureCount: 2, trackCount: 1, to: &structure)
        try GP5StructureCodec.writeMeasureHeaders(song.measureHeaders, to: &structure)
        try GP5StructureCodec.writeTracks(
            song.tracks, trailer: song.trackListTrailer, version: song.header.version,
            to: &structure)
        let structureLength = structure.bytes.count
        bytes.replaceSubrange(
            structureLength..<structureLength + 4, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: GP5Error.invalidLength(offset: structureLength, length: -1)) {
            try GP5.read(bytes)
        }
    }
}

@Suite struct TabDumpTests {
    @Test func dumpPrintsAsciiTab() throws {
        let text = TextDump.song(
            try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5"))))
        #expect(
            text.contains(
                """
                  e|---------|---------|
                  B|-0-2-3-5-|-3-2-0-0-|
                  G|---------|---------|
                  D|---------|---------|
                  A|---------|---------|
                  E|---------|---------|
                """))
    }

    @Test func techniqueMarksShowInTheTab() throws {
        let text = TextDump.song(
            try GP5.read(Array(RepoFiles.data("Fixtures/generated/techniques.gp5"))))
        for mark in [
            "5h", "5r", "5m", "5~", "{5}", "x", "(5)", "5b", "5/", "5\\/", "/\\5", "<5>", "[5]",
        ] {
            #expect(text.contains(mark), "missing \(mark)")
        }
        #expect(text.contains("h hammer/pull"))  // the legend explains the marks
    }

    @Test func tiesDeadNotesAndBothVoicesShowInTheTab() throws {
        let text = TextDump.song(
            try GP5.read(Array(RepoFiles.data("gp5-examples/no-punctuation.gp5"))))
        #expect(text.contains("x"))  // dead notes
        #expect(text.contains("("))  // tied notes shown in brackets
        #expect(text.contains("bars 1–4"))
    }
}
