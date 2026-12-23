import Foundation
import Testing

@testable import TabKit

/// Damaged or hostile files must give an error or a song, never a crash or a hang. Anything that
/// does read is also dumped, converted to JSON and saved, as the app would.
@Suite(.timeLimit(.minutes(2))) struct GP5RobustnessTests {
    @Test(arguments: RepoFiles.allFixtures)
    func filesCutShortAnywhereNeverCrash(fixture: String) throws {
        let bytes = Array(try RepoFiles.data(fixture))
        for step in 0..<200 {
            try survives(
                Array(bytes.prefix(bytes.count * step / 200)),
                case: "\(fixture) cut at step \(step)")
        }
    }

    @Test func randomByteChangesNeverCrash() throws {
        let files = try RepoFiles.allFixtures.map { Array(try RepoFiles.data($0)) }
        var random = SplitMix64(seed: 2026)
        for index in 0..<1_000 {
            var bytes = files[index % files.count]
            for _ in 0..<Int.random(in: 1...8, using: &random) {
                bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(
                    in: 0...255, using: &random)
            }
            try survives(bytes, case: "random change \(index)")
        }
    }

    @Test func absurdBeatCountIsRefusedBeforeReading() throws {
        let original = try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        var bytes = try GP5.write(original)
        let offset = try structureLength(original)  // first voice's beat count
        bytes.replaceSubrange(offset..<offset + 4, with: [0xFF, 0xFF, 0xFF, 0x7F])
        #expect(throws: GP5Error.invalidLength(offset: offset, length: Int(Int32.max))) {
            try GP5.read(bytes)
        }
    }

    @Test func absurdBarAndTrackCountsAreRefusedBeforeReading() throws {
        let bytes = Array(try RepoFiles.data("gp5-examples/soft-spot.gp5"))
        let read = try GP5.readHeader(bytes)
        let countsOffset =
            try GP5.writeHeader(read.header, measureCount: 0, trackCount: 0).count - 8
        for (offset, what) in [(countsOffset, "bars"), (countsOffset + 4, "tracks")] {
            var damaged = bytes
            // About 1 billion.
            damaged.replaceSubrange(offset..<offset + 4, with: [0x00, 0x00, 0x00, 0x40])
            #expect(throws: GP5Error.invalidLength(offset: offset, length: 0x4000_0000), "\(what)")
            {
                try GP5.read(damaged)
            }
        }
    }

    @Test(arguments: ["truncated", "header-only", "garbage", "gp4"])
    func brokenFilesGiveReadableErrors(name: String) throws {
        let bytes = Array(try RepoFiles.data("Fixtures/broken/\(name).gp5"))
        do {
            _ = try GP5.read(bytes)
            Issue.record("\(name).gp5 should not read")
        } catch {
            let message = error.description
            #expect(
                message.contains("byte") || message.contains("not a Guitar Pro 5"), "\(message)")
        }
    }

    @Test func textThatIsNotAGuitarProFileSaysSo() {
        #expect(throws: GP5Error.unsupportedVersion("")) {
            try GP5.read(Array("not a guitar pro file".utf8))
        }
        #expect(GP5Error.unsupportedVersion("").description == "not a Guitar Pro 5.00/5.10 file")
    }

    // MARK: Helpers

    /// Reading may fail with GP5Error; if it succeeds, everything downstream must cope too.
    private func survives(_ bytes: [UInt8], case label: String) throws {
        let start = ContinuousClock.now
        if let song = try? GP5.read(bytes) {
            _ = TextDump.song(song)
            _ = ReferenceJSON.document(song)
            for track in song.tracks.indices {
                _ = PlaybackEvents.text(song, track: track)
                _ = PlaybackPerformance(song: song, track: track)
            }
            _ = try? GP5.write(song)
        }
        #expect(ContinuousClock.now - start < .seconds(1), "\(label) took too long")
    }

    private func structureLength(_ song: Song) throws -> Int {
        var output = ByteWriter()
        try GP5HeaderCodec.write(
            song.header, measureCount: Int32(song.measureHeaders.count),
            trackCount: Int32(song.tracks.count),
            to: &output)
        try GP5StructureCodec.writeMeasureHeaders(song.measureHeaders, to: &output)
        try GP5StructureCodec.writeTracks(
            song.tracks, trailer: song.trackListTrailer, version: song.header.version, to: &output)
        return output.bytes.count
    }
}

/// A small seeded random number generator, so the random cases are the same on every run.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
