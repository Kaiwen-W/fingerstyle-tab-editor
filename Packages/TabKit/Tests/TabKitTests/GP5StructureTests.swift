import Foundation
import Testing

@testable import TabKit

/// Bar headers and tracks: everything between the song header and the notes.
@Suite struct GP5StructureTests {
    @Test(arguments: RepoFiles.allFixtures)
    func barsAndTracksMatchPyGuitarPro(fixture: String) throws {
        let song = try GP5.read(Array(RepoFiles.data(fixture)))
        let ours = ReferenceJSON.document(song)
        let reference = try RepoFiles.reference(for: fixture)
        for section in ["header", "measureHeaders", "tracks"] {
            let differences = ours[section].differences(from: reference[section], path: section)
            #expect(differences.isEmpty, "\(differences.prefix(20).joined(separator: "\n"))")
        }
    }

    @Test(arguments: RepoFiles.allFixtures)
    func bytesUpToTheNotesAreReproducedExactly(fixture: String) throws {
        let original = Array(try RepoFiles.data(fixture))
        let written = try GP5.write(GP5.read(original))
        #expect(written.count > 1_000)
        #expect(written == Array(original.prefix(written.count)))
    }

    @Test func timeSignaturesCarryOverFromEarlierBars() throws {
        let song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/structure.gp5")))
        #expect(song.measureHeaders[1].numerator == nil)  // not stored: same as bar 1
        #expect(song.timeSignature(ofBar: 1) == TimeSignature(numerator: 4, denominator: 4))
        #expect(song.timeSignature(ofBar: 4) == TimeSignature(numerator: 3, denominator: 4))
        #expect(song.timeSignature(ofBar: 5) == TimeSignature(numerator: 4, denominator: 4))
    }

    @Test func tracksDescribeTheirStringsLowestFirst() throws {
        let song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/structure.gp5")))
        #expect(song.tracks[0].openStrings == [38, 45, 50, 55, 59, 64])  // drop D
        #expect(song.tracks[0].capo == 2)
        #expect(song.tracks[1].openStrings == [28, 33, 38, 43])
    }

    @Test func keepsBytesPyGuitarProDrops() throws {
        var song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        song.tracks[0].tuning[6] = 99  // 7th slot, unused on a 6-string
        song.tracks[0].reserved = Array(repeating: 5, count: 12)
        song.tracks[0].color.spare = 7
        song.tracks[0].blankBefore = 1
        song.measureHeaders[3].blankBefore = 2
        song.trackListTrailer = [3, 4]
        let again = try GP5.read(GP5.write(song))
        #expect(again == song)
    }

    @Test func refusesASongThatDoesNotFitTheFormat() throws {
        var song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        song.tracks[0].tuning = [64, 59, 55]
        #expect(throws: GP5Error.wrongCount("tuning slots", expected: 7, actual: 3)) {
            try GP5.write(song)
        }
        song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        song.tracks[0].name = String(repeating: "x", count: 41)
        #expect(throws: GP5Error.textTooLong(String(repeating: "x", count: 41), limit: 40)) {
            try GP5.write(song)
        }
    }

    @Test func absurdBarCountThrowsInsteadOfHanging() throws {
        var bytes = Array(try RepoFiles.data("gp5-examples/soft-spot.gp5"))
        let read = try GP5.readHeader(bytes)
        let countOffset = try GP5.writeHeader(read.header, measureCount: 0, trackCount: 0).count - 8
        bytes.replaceSubrange(countOffset..<countOffset + 4, with: [0xFF, 0xFF, 0xFF, 0x7F])
        #expect(throws: GP5Error.self) {
            try GP5.read(bytes)
        }
    }
}

@Suite struct StructureDumpTests {
    @Test func dumpShowsTracksAndBarEvents() throws {
        let text = TextDump.song(
            try GP5.read(Array(RepoFiles.data("Fixtures/generated/structure.gp5"))))
        #expect(
            text.contains(
                #"track 1     "Guitar (drop D, capo 2)": 6 strings D2 A2 D3 G3 B3 E4, capo 2"#))
        #expect(text.contains(#"track 2     "Bass": 4 strings E1 A1 D2 G2"#))
        #expect(text.contains(#"bar 1       4/4, marker "Intro""#))
        #expect(text.contains("bar 2       repeat start, Segno"))
        #expect(text.contains("bar 3       repeat end (×3), ending 1"))
        #expect(text.contains("bar 5       3/4, key 2 sharps, triplet feel"))
        #expect(
            text.contains("bar 6       4/4, key no sharps or flats, double bar, Da Segno al Fine"))
    }
}
