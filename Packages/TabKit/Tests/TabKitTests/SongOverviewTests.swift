import Foundation
import Testing

@testable import TabKit

/// What the document window shows about a song: title line, header, guitar tracks, sections and
/// the summary under the section list.
@Suite struct SongOverviewTests {
    private func song(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    @Test func softSpot() throws {
        let overview = SongOverview(try song("gp5-examples/soft-spot.gp5"), fileName: "soft-spot")
        #expect(overview.title == "Soft Spot")
        #expect(overview.windowTitle == "Soft Spot — keshi")
        #expect(overview.byline == "keshi · Fingerstyle  /  capo 4")
        #expect(overview.tempo == "♩ = 106  Relaxed")
        #expect(
            overview.guitarTracks == [
                .init(
                    trackIndex: 0, name: "Steel guitar",
                    detail: "6 strings · E A D G B E · capo 4",
                    tuningLine: "Standard tuning · Capo 4")
            ])
        #expect(overview.sections.count == 12)
        #expect(overview.sections.first == .init(name: "Intro", bar: 1))
        #expect(overview.sections.last == .init(name: "Let fade", bar: 89))
        #expect(overview.summary == "89 bars · 4/4 · Guitar Pro 5.00")
    }

    @Test func noPunctuationListsEveryTimeSignatureItUses() throws {
        let overview = SongOverview(
            try song("gp5-examples/no-punctuation.gp5"), fileName: "no-punctuation")
        #expect(overview.windowTitle == "No Punctuation — beabadoobee")
        #expect(overview.sections.first == .init(name: "Mist", bar: 1))
        #expect(overview.sections.contains(.init(name: "Coda", bar: 64)))
        #expect(overview.summary == "83 bars · 4/4, 2/4 · Guitar Pro 5.10")
    }

    @Test func onlySixStringGuitarTracksAreOffered() throws {
        // structure.gp5 has a drop-D guitar and a 4-string bass.
        let overview = SongOverview(try song("Fixtures/generated/structure.gp5"), fileName: "s")
        #expect(
            overview.guitarTracks == [
                .init(
                    trackIndex: 0, name: "Guitar (drop D, capo 2)",
                    detail: "6 strings · D A D G B E · capo 2",
                    tuningLine: "Tuning D A D G B E · Capo 2")
            ])
    }

    @Test func drumTracksAreNotGuitarTracks() throws {
        var song = try song("gp5-examples/soft-spot.gp5")
        song.tracks.append(song.tracks[0])
        song.tracks[1].name = "Drums"
        song.tracks[1].flags |= 0x01
        #expect(SongOverview(song, fileName: "x").guitarTracks.map(\.name) == ["Steel guitar"])
    }

    @Test func tuningsUseFlats() throws {
        var song = try song("gp5-examples/soft-spot.gp5")
        song.tracks[0].tuning = song.tracks[0].tuning.map { $0 - 1 }
        song.tracks[0].capo = 0
        let track = try #require(SongOverview(song, fileName: "x").guitarTracks.first)
        #expect(track.detail == "6 strings · E♭ A♭ D♭ G♭ B♭ E♭")
        #expect(track.tuningLine == "Tuning E♭ A♭ D♭ G♭ B♭ E♭")
    }

    @Test func missingTitleArtistAndNamesFallBack() throws {
        var song = try song("gp5-examples/soft-spot.gp5")
        song.header.title = "  "
        song.header.subtitle = ""
        song.header.tempoName = ""
        song.tracks[0].name = ""
        song.measureHeaders[0].marker?.title = ""
        let untitled = SongOverview(song, fileName: "my-song")
        #expect(untitled.title == "my-song")
        #expect(untitled.windowTitle == "my-song — keshi")
        #expect(untitled.byline == "keshi")
        #expect(untitled.tempo == "♩ = 106")
        #expect(untitled.guitarTracks.first?.name == "Track 1")
        #expect(untitled.sections.first == .init(name: "Untitled section", bar: 1))

        song.header.title = "Soft Spot"
        song.header.artist = ""
        let noArtist = SongOverview(song, fileName: "my-song")
        #expect(noArtist.windowTitle == "Soft Spot")
        #expect(noArtist.byline == "")
    }

    @Test func oneBarIsSingular() throws {
        var song = try song("gp5-examples/soft-spot.gp5")
        song.measureHeaders = Array(song.measureHeaders.prefix(1))
        #expect(SongOverview(song, fileName: "x").summary == "1 bar · 4/4 · Guitar Pro 5.00")
    }
}
