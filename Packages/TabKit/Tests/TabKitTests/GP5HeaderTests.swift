import Foundation
import Testing

@testable import TabKit

@Suite struct GP5HeaderTests {
    @Test(arguments: RepoFiles.allFixtures)
    func headerMatchesPyGuitarPro(fixture: String) throws {
        let read = try GP5.readHeader(Array(RepoFiles.data(fixture)))
        let ours = ReferenceJSON.header(
            read.header, measureCount: read.measureCount, trackCount: read.trackCount)
        let reference = try RepoFiles.reference(for: fixture)["header"]
        let differences = ours.differences(from: reference)
        #expect(differences.isEmpty, "\(differences.prefix(20).joined(separator: "\n"))")
    }

    @Test(arguments: RepoFiles.allFixtures)
    func headerSurvivesWriteThenRead(fixture: String) throws {
        let first = try GP5.readHeader(Array(RepoFiles.data(fixture)))
        let written = try GP5.writeHeader(
            first.header, measureCount: first.measureCount, trackCount: first.trackCount)
        let second = try GP5.readHeader(written)
        #expect(second.header == first.header)
        #expect(second.measureCount == first.measureCount)
        #expect(second.trackCount == first.trackCount)
    }

    @Test(arguments: RepoFiles.allFixtures)
    func headerBytesAreReproducedExactly(fixture: String) throws {
        let original = Array(try RepoFiles.data(fixture))
        let read = try GP5.readHeader(original)
        let written = try GP5.writeHeader(
            read.header, measureCount: read.measureCount, trackCount: read.trackCount)
        #expect(written == Array(original.prefix(written.count)))
    }

    @Test func keepsFieldsPyGuitarProDrops() throws {
        // Octave, the 2 spare bytes per MIDI channel and the RSE reserved number are not
        // interpreted, but must be written back exactly as read.
        var header = try GP5.readHeader(Array(RepoFiles.data("gp5-examples/no-punctuation.gp5")))
            .header
        header.octave = 3
        header.midiChannels[5].spare = [7, 9]
        header.rseMaster.reserved = 42
        let again = try GP5.readHeader(GP5.writeHeader(header, measureCount: 1, trackCount: 1))
            .header
        #expect(again.octave == 3)
        #expect(again.midiChannels[5].spare == [7, 9])
        #expect(again.rseMaster.reserved == 42)
    }

    @Test func version500FilesHaveNoRSEMasterOrHideTempoBytes() throws {
        let header = try GP5.readHeader(Array(RepoFiles.data("gp5-examples/soft-spot.gp5"))).header
        #expect(header.version == .v500)
        let as500 = try GP5.writeHeader(header, measureCount: 1, trackCount: 1)
        var as510 = header
        as510.version = .v510
        let as510Bytes = try GP5.writeHeader(as510, measureCount: 1, trackCount: 1)
        // 5.10 adds the RSE master (4 + 4 + 11 bytes) and the hide-tempo flag (1 byte).
        #expect(as510Bytes.count - as500.count == 20)
    }

    @Test func otherVersionsAreRefused() throws {
        var writer = ByteWriter()
        try writer.writeByteSizeString("FICHIER GUITAR PRO v4.06", count: 30)
        #expect(throws: GP5Error.unsupportedVersion("FICHIER GUITAR PRO v4.06")) {
            try GP5.readHeader(writer.bytes)
        }
    }

    @Test func truncatedHeaderThrowsInsteadOfCrashing() throws {
        let start = Array(try RepoFiles.data("gp5-examples/soft-spot.gp5").prefix(200))
        #expect(throws: GP5Error.self) {
            try GP5.readHeader(start)
        }
    }
}

@Suite struct JSONValueTests {
    @Test func differencesNameThePath() {
        let ours: JSONValue = .object(["a": .array([.number(1), .string("x")]), "b": .bool(true)])
        let reference: JSONValue = .object(["a": .array([.number(2), .string("x")]), "c": .null])
        #expect(
            ours.differences(from: reference) == [
                "a[0]: ours 1, reference 2",
                "b: only in ours",
                "c: only in reference",
            ])
    }

    @Test func decodesBoolsAndNumbersDistinctly() throws {
        let value = try JSONDecoder().decode(
            JSONValue.self, from: Data(#"[true, 1, null, "s"]"#.utf8))
        #expect(value == .array([.bool(true), .number(1), .null, .string("s")]))
    }
}
