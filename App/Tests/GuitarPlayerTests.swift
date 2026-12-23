import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The real player, silently: it keeps time and stops for others (S5.4). It needs the recordings,
/// which aren't in git, and something to play through.
@MainActor
@Suite(
    .serialized,
    .enabled(if: FileManager.default.fileExists(atPath: TestFiles.url("SoundBanks").path)))
struct GuitarPlayerTests {
    private func open(_ player: GuitarPlayer) throws -> (TabDocument, ScoreViewController) {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        controller.window?.layoutIfNeeded()
        controller.score.playback.player = player
        return (document, controller.score)
    }

    @Test func theMusicKeepsTime() async throws {
        let player = GuitarPlayer(folder: TestFiles.url("SoundBanks"), volume: 0)
        let performance = PlaybackPerformance(
            song: try GP5.read(Array(Data(contentsOf: TestFiles.softSpot))), track: 0)
        try player.play(performance, from: 10, for: player) {}
        #expect(player.position == 10)  // until the first sound is heard
        while player.position == 10 { try await Task.sleep(for: .milliseconds(5)) }
        let (time, position) = (ProcessInfo.processInfo.systemUptime, player.position)
        try await Task.sleep(for: .milliseconds(700))
        let passed = ProcessInfo.processInfo.systemUptime - time
        #expect(abs(player.position - position - passed) < 0.03)
        player.stop(ringingOut: false)
    }

    @Test func aClickedBeatPlaysOnInTheSameWindow() async throws {
        let player = GuitarPlayer(folder: TestFiles.url("SoundBanks"), volume: 0)
        let (document, score) = try open(player)
        defer { document.close() }
        score.playback.toggle()
        #expect(score.playback.isPlaying)
        _ = score.handle(KeyStroke(.right, .option))
        #expect(score.playback.isPlaying && score.cursor.bar == 1)
        #expect(player.position == score.playback.events.seconds(ofBar: 1, tick: 0, near: 0))
        score.playback.toggle(goingBack: true)
        #expect(!score.playback.isPlaying && score.cursor.bar == 1)
    }

    /// The loop goes round, slower, and turning it off carries on, all without starting again.
    @Test func aLoopGoesRoundLive() async throws {
        let player = GuitarPlayer(folder: TestFiles.url("SoundBanks"), volume: 0)
        let (document, score) = try open(player)
        defer { document.close() }
        let playback = score.playback
        playback.set(loop: 1...1)
        playback.set(speed: 1.5)
        playback.toggle()
        let end = try #require(playback.events.seconds(ofBar: 2, tick: 0, near: 0))
        let start = try #require(playback.events.seconds(ofBar: 1, tick: 0, near: 0))
        var (last, rounds, most) = (0.0, 0, 0.0)
        let began = ProcessInfo.processInfo.systemUptime
        while rounds < 2, ProcessInfo.processInfo.systemUptime - began < 6 {
            try await Task.sleep(for: .milliseconds(5))
            let now = player.position
            if now < last - 0.5 { rounds += 1 }
            (last, most) = (now, max(most, now))
        }
        #expect(rounds == 2 && playback.isPlaying)
        #expect(most <= end - start && most > end - start - 0.1)
        try await Task.sleep(for: .milliseconds(300))
        let before = player.position
        playback.set(loop: nil)
        try await Task.sleep(for: .milliseconds(200))
        // In the song's time now, 0.2 s later at one and a half times the speed.
        #expect(abs(player.position - (start + before + 0.3)) < 0.1)
        playback.toggle()
    }

    @Test func onlyOneWindowPlays() async throws {
        let player = GuitarPlayer(folder: TestFiles.url("SoundBanks"), volume: 0)
        let (first, one) = try open(player)
        let (second, other) = try open(player)
        defer {
            first.close()
            second.close()
        }
        one.playback.toggle()
        other.playback.toggle()
        #expect(!one.playback.isPlaying && other.playback.isPlaying)
        one.playback.toggle()
        #expect(one.playback.isPlaying && !other.playback.isPlaying)
    }

    @Test func aMissingFolderIsReported() {
        let player = GuitarPlayer(folder: URL(fileURLWithPath: "/nowhere"), volume: 0)
        #expect(throws: GuitarPlayer.Failure.recordings("Martin-HD28/MartinGM2_040__E2_1.wav")) {
            try player.play(PlaybackPerformance(), from: 0, for: player) {}
        }
    }
}
