import Foundation
import Testing

@testable import TabKit

/// Some of a song's bars on their own, one after the other: what an edit changed (S9.8).
@Suite struct PlaybackPassageTests {
    private func load(_ name: String) throws -> Song {
        try GP5.read(Array(Data(contentsOf: RepoFiles.url("gp5-examples/\(name).gp5"))))
    }

    @Test func neighboursPlayAsALoopOfThemDoes() throws {
        let song = try load("soft-spot")
        let passage = PlaybackPerformance(song: song, track: 0, playing: [1, 2, 3, 4, 5])
        #expect(!passage.sounds.isEmpty)
        #expect(passage == PlaybackPerformance(song: song, track: 0, bars: 1...5))
    }

    @Test func barsApartFollowEachOtherAtOnce() throws {
        let song = try load("no-punctuation")
        let passage = PlaybackPerformance(song: song, track: 0, playing: [2, 40])
        #expect(passage.events.order == [2, 40])
        let one = PlaybackEvents(song: song, track: 0, bars: 2...2)
        let other = PlaybackEvents(song: song, track: 0, bars: 40...40)
        #expect(passage.events.barStarts == [0, one.length])
        #expect(abs(passage.events.length - one.length - other.length) < 1e-9)
        #expect(Set(passage.sounds.map(\.bar)) == [2, 40])
    }

    /// Bars that aren't in this version, and none at all.
    @Test func whatIsNotThereIsLeftOut() throws {
        let song = try load("soft-spot")
        #expect(PlaybackEvents(song: song, track: 0, playing: [3, 5000, -1]).order == [3])
        let nothing = PlaybackPerformance(song: song, track: 0, playing: [])
        #expect(nothing.sounds.isEmpty && nothing.events.length == 0)
    }
}
