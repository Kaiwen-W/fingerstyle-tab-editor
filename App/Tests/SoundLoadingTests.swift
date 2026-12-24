import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The guitar's recordings are part of the app, and a missing or damaged one is explained (S5.6).
/// They aren't in git, so on a fresh clone there is nothing to test.
@MainActor
@Suite(
    .serialized,
    .enabled(if: FileManager.default.fileExists(atPath: TestFiles.url("SoundBanks").path)))
struct SoundLoadingTests {
    private static let folders = ["Martin-HD28", "My-guitar-hits"]

    /// Every recording under a folder, as "Martin-HD28/x.wav".
    private func recordings(in folder: URL) throws -> [String] {
        try Self.folders.flatMap { name in
            try FileManager.default.contentsOfDirectory(
                atPath: folder.appendingPathComponent(name).path
            ).filter { $0.hasSuffix(".wav") }.map { "\(name)/\($0)" }
        }.sorted()
    }

    /// A copy that can be damaged.
    private func copy() throws -> URL {
        let folder = try TestFiles.temporaryFolder()
        for name in Self.folders {
            try FileManager.default.copyItem(
                at: TestFiles.url("SoundBanks/\(name)"), to: folder.appendingPathComponent(name))
        }
        return folder
    }

    @Test func theAppCarriesItsRecordings() throws {
        let folder = GuitarPlayer.recordingsFolder
        #expect(folder.path.hasPrefix(Bundle.main.bundlePath + "/"))
        let names = try recordings(in: TestFiles.url("SoundBanks"))
        #expect(names.count == 35)
        try #require(FileManager.default.fileExists(atPath: folder.path))
        #expect(try recordings(in: folder) == names)
        for name in names {
            #expect(
                try Data(contentsOf: folder.appendingPathComponent(name))
                    == Data(contentsOf: TestFiles.url("SoundBanks/\(name)")), "\(name)")
        }
        #expect(throws: Never.self) { try GuitarRecordings(folder: folder) }
    }

    /// The app would stop working when the project is moved.
    @Test func theAppDoesNotKnowTheProjectsFolder() throws {
        let info = try #require(Bundle.main.infoDictionary)
        #expect(!"\(info)".contains(TestFiles.root.path + "/SoundBanks"))
    }

    @Test func anyMissingOrDamagedRecordingIsNamed() throws {
        let folder = try copy()
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = try recordings(in: folder)
        try #require(names.count == 35)
        for name in names {
            let file = folder.appendingPathComponent(name)
            let whole = try Data(contentsOf: file)
            try FileManager.default.removeItem(at: file)
            #expect(throws: GuitarRecordings.Failure.self, "\(name)") {
                try GuitarRecordings(folder: folder)
            }
            try whole.write(to: file)
        }
        let name = "My-guitar-hits/slap2.wav"
        let file = folder.appendingPathComponent(name)
        let whole = try Data(contentsOf: file)
        for damaged in [
            Data(), Data("not a recording".utf8), whole.prefix(30), whole.prefix(whole.count / 2),
            Data(repeating: 0xFF, count: whole.count),
        ] {
            try Data(damaged).write(to: file)
            do {
                _ = try GuitarRecordings(folder: folder)
                Issue.record("\(damaged.count) bytes were taken for a recording")
            } catch {
                #expect(error.file == name)
            }
        }
    }

    @Test func theWindowSaysWhichOneAndPlaysOnceItIsBack() throws {
        let folder = try copy()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Martin-HD28/MartinGM2_064__E4_1.wav")
        let whole = try Data(contentsOf: file)
        try whole.prefix(1000).write(to: file)
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        defer { document.close() }
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        controller.window?.layoutIfNeeded()
        let playback = controller.score.playback
        playback.player = GuitarPlayer(folder: folder, volume: 0)
        playback.toggle()
        #expect(!playback.isPlaying)
        #expect(
            controller.score.statusBar.stringValue
                == "Can't play: the guitar recording “MartinGM2_064__E4_1.wav” is missing or damaged"
        )
        try whole.write(to: file)
        playback.toggle()
        #expect(playback.isPlaying)
        playback.toggle()
    }
}
