import Foundation
import Testing

@testable import TabKit

/// What File › New makes (S3.3): one 4/4 bar with a whole rest, ready to type into.
@Suite struct NewSongTests {
    @Test func aNewSongHasOneBarWithAWholeRest() {
        let song = Song.blank()
        #expect(song.header.version == .v510)
        #expect(song.header.title.isEmpty && song.header.artist.isEmpty)
        #expect(song.header.tempo == 120)
        #expect(song.header.key == 0)
        #expect(song.measureHeaders.count == 1)
        #expect(song.timeSignature(ofBar: 0) == TimeSignature(numerator: 4, denominator: 4))
        #expect(song.tracks.count == 1)
        let track = song.tracks[0]
        #expect(track.name == "Guitar")
        #expect(track.stringCount == 6)
        #expect(track.openStrings == [40, 45, 50, 55, 59, 64])  // E A D G B E
        #expect(track.capo == 0)
        #expect(track.fretCount == 24)
        let voices = track.measures.first?.voices ?? []
        #expect(voices.count == 2)
        #expect(voices.first?.beats.map(\.status) == [2])
        #expect(voices.first?.beats.map(\.duration) == [-2])  // a whole rest
        #expect(voices.last?.beats.isEmpty == true)
    }

    /// The same song made independently by PyGuitarPro (`scripts/pygp make-fixtures`).
    @Test func itIsTheSongPyGuitarProMakes() throws {
        let made = try GP5.read(Array(RepoFiles.data("Fixtures/generated/new-song.gp5")))
        #expect(Song.blank() == made)
    }

    @Test func itSavesAndReadsBackUnchanged() throws {
        let song = Song.blank()
        #expect(try GP5.read(GP5.write(song)) == song)
    }

    @Test func itShowsAsUntitledWithNoSections() {
        let overview = SongOverview(Song.blank(), fileName: "Untitled")
        #expect(overview.title == "Untitled")
        #expect(overview.windowTitle == "Untitled")
        #expect(overview.sections.isEmpty)
        #expect(overview.summary == "1 bar · 4/4 · Guitar Pro 5.10")
        #expect(overview.guitarTracks.map(\.tuningLine) == ["Standard tuning"])
    }

    @Test func typingOnTheRestMakesAWholeNote() {
        let song = Song.blank()
        let start = CursorMap(song: song, track: 0).start
        #expect(start == TabCursor(bar: 0, tick: 0, string: 1, voice: 0, beat: 0))
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.type(digit: 5, at: start, time: 0)
        let beat = editor.song.tracks[0].measures[0].voices[0].beats[0]
        #expect(beat.status != 2)
        #expect(beat.duration == -2)
        #expect(beat.notes.map(\.value) == [NoteValue(kind: 1, fret: 5)])
    }
}
