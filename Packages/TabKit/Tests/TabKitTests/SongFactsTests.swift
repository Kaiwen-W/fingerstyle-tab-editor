import Foundation
import Testing

@testable import TabKit

/// What the app works out about the harmony, to go with each question (S9.6). Local models get
/// keys and chord roles wrong by themselves.
@Suite struct SongFactsTests {
    private func song(_ name: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data("gp5-examples/\(name).gp5")))
    }

    private func facts(_ song: Song, _ first: Int, _ last: Int) -> String {
        SongFacts.text(for: .selection((first - 1)...(last - 1)), in: song, track: 0)
    }

    private func withoutChordNames(_ song: Song) -> Song {
        var song = song
        for bar in song.tracks[0].measures.indices {
            for voice in song.tracks[0].measures[bar].voices.indices {
                for beat in song.tracks[0].measures[bar].voices[voice].beats.indices {
                    song.tracks[0].measures[bar].voices[voice].beats[beat].chord = nil
                    song.tracks[0].measures[bar].voices[voice].beats[beat].text = nil
                }
            }
        }
        return song
    }

    // MARK: The real songs, by hand

    @Test func softSpotsIntro() throws {
        #expect(
            facts(try song("soft-spot"), 1, 8) == """
                Key of the shapes, according to the file: G major. Capo 4, so it really sounds in \
                B major.
                Chords, with their place in G major: bar 1 G (I); bar 2 Gadd9 (I), Bm/F# (iii \
                with F# in the bass); bar 3 Em9 (vi); bar 4 Em7 (vi); bar 5 D (V); bar 6 D6 (V); \
                bar 7 Cmaj9 (IV); bar 8 Cadd9 (IV), Cm6 (iv, borrowed from G minor: its E flat is \
                not in G major). Next, bar 9: G (I).
                Bass line: G F# E D C, down the scale one step at a time.
                """)
    }

    @Test func noPunctuationsBreak() throws {
        #expect(
            facts(try song("no-punctuation"), 38, 41) == """
                Key of the shapes, according to the file: G major. Capo 1, so it really sounds in \
                A flat major.
                Chords, with their place in G major: bar 38 Am9 (ii), Am11 (ii); bar 39 Cmaj7 \
                (IV), Cm6 (iv, borrowed from G minor: its E flat is not in G major); bar 40 Gadd9 \
                (I), G/B (I with B in the bass); bar 41 Gadd9 (I), D/F# (V with F# in the bass). \
                Next, bar 42: Em7 (vi).
                Bass line: A C G B G F#, going up and down.
                """)
    }

    @Test func theOtherPassagesOfTheLiveCheck() throws {
        let chorus = facts(try song("soft-spot"), 25, 32)
        #expect(chorus.contains("bar 25 Gmaj9 (I); bar 26 Gmaj7 (I), Bm/F# (iii with F# in the"))
        #expect(chorus.contains("bar 30 D/A (V with A in the bass); bar 31 Cmaj7 (IV); bar 32"))
        #expect(chorus.contains("Next, bar 33: Gadd9 (I)."))
        #expect(chorus.hasSuffix("Bass line: G F# E D A C, going up and down."))
        let verse = facts(try song("no-punctuation"), 8, 11)
        #expect(verse.contains("bar 8 Gmaj7 (I), Am11 (ii); bar 9 Em7 (vi), Dadd9 (V); bar 10"))
        #expect(verse.hasSuffix("Bass line: G A E D G A E D, going up and down."))
    }

    // MARK: Which bars

    @Test func theCursorMeansItsSection() throws {
        let song = try song("soft-spot")
        // Pre-chorus 1 is bars 17 to 24.
        #expect(
            SongFacts.text(for: .cursor(bar: 19), in: song, track: 0) == facts(song, 17, 24))
        // The last section goes on to the end, with nothing after it.
        let end = SongFacts.text(for: .cursor(bar: 88), in: song, track: 0)
        #expect(end == facts(song, 89, 89) && !end.contains("Next"))
        // Every chord of a song would be thousands of tokens with each question.
        #expect(
            SongFacts.text(for: .wholeSong, in: song, track: 0) == """
                Key of the shapes, according to the file: G major. Capo 4, so it really sounds in \
                B major.
                """)
        // A section of a great many bars: only those near the cursor.
        var long = song
        for bar in long.measureHeaders.indices { long.measureHeaders[bar].marker = nil }
        #expect(
            SongFacts.text(for: .cursor(bar: 39), in: long, track: 0) == facts(long, 33, 48))
    }

    /// A chord goes on until the next name.
    @Test func aChordFromBeforeIsSaid() throws {
        var song = try song("soft-spot")
        for voice in 0..<2 {
            for beat in song.tracks[0].measures[3].voices[voice].beats.indices {
                song.tracks[0].measures[3].voices[voice].beats[beat].chord = nil
            }
        }
        let text = facts(song, 4, 5)
        #expect(text.contains("bar 4 Em9 (vi), still from bar 3; bar 5 D (V)."))
        #expect(text.hasSuffix("Bass line: E D."))
        // Bar 8's second chord, with nothing named at its start.
        song.tracks[0].measures[7].voices[1].beats[0].chord = nil
        #expect(
            facts(song, 8, 8).contains(
                "bar 8 Cmaj9 (IV), still from bar 7, then Cm6 (iv, borrowed from G minor"))
    }

    @Test func barsThatAreNotThere() throws {
        let song = try song("soft-spot")
        #expect(facts(song, 89, 200) == facts(song, 89, 89))
        #expect(facts(song, 100, 200).isEmpty)
        #expect(SongFacts.text(for: .wholeSong, in: song, track: 9).isEmpty)
    }

    // MARK: Without chord names

    @Test func noRolesWithoutChordNames() throws {
        let song = withoutChordNames(try song("soft-spot"))
        #expect(
            facts(song, 1, 8) == """
                Key of the shapes, according to the file: G major. Capo 4, so it really sounds in \
                B major.
                No chord names are written here.
                Lowest note at the start of each bar: G G E E D D C C.
                """)
    }

    // MARK: Keys

    @Test func keysAndCapos() throws {
        var song = withoutChordNames(try song("soft-spot"))
        func key(_ sharps: Int8, minor: Bool = false, capo: Int32) -> String {
            song.header.key = sharps
            song.measureHeaders[0].keyChange = KeyChange(root: sharps, type: minor ? 1 : 0)
            song.tracks[0].capo = capo
            return facts(song, 1, 1).split(separator: "\n").first.map(String.init) ?? ""
        }
        let start = "Key of the shapes, according to the file: "
        #expect(key(1, capo: 0) == start + "G major. No capo, so it sounds in that key.")
        #expect(
            key(1, minor: true, capo: 2)
                == start + "E minor. Capo 2, so it really sounds in F sharp minor.")
        #expect(
            key(-1, capo: 1) == start + "F major. Capo 1, so it really sounds in F sharp major.")
        #expect(key(0, capo: 3) == start + "C major. Capo 3, so it really sounds in E flat major.")
        #expect(key(2, capo: 12) == start + "D major. Capo 12, so it really sounds in D major.")
    }

    @Test func aChangeOfKeyIsFollowed() throws {
        var song = try song("soft-spot")
        song.measureHeaders[4].keyChange = KeyChange(root: 2, type: 0)
        let text = facts(song, 4, 5)
        #expect(
            text.hasPrefix(
                """
                Key of the shapes, according to the file: G major, from bar 5 D major. Capo 4, so \
                it really sounds in B major, from bar 5 F sharp major.
                Chords, with their place in the key: bar 4 Em7 (vi); bar 5 D (I). Next, bar 6: D6 \
                (I).
                """))
    }

    // MARK: Roles

    @Test(arguments: [
        ("G", "I"), ("Am11", "ii"), ("Bm", "iii"), ("C6/9", "IV"), ("D7sus4", "V"),
        ("D13sus4", "V"), ("G6add9", "I"), ("Em7", "vi"), ("F#m7b5", "vii°"), ("F#dim", "vii°"),
        ("G5", "I"), ("C/D", "IV with D in the bass"),
        ("Cm(maj7)", "iv, borrowed from G minor: its E flat is not in G major"),
        ("F", "bVII, borrowed from G minor: its F is not in G major"),
        ("Eb", "bVI, borrowed from G minor: its E flat and B flat are not in G major"),
        ("A7", "II, the dominant of D: its C sharp is not in G major"),
        ("E7", "VI, the dominant of Am: its G sharp is not in G major"),
        ("A/C#", "II with C# in the bass, the dominant of D: its C sharp is not in G major"),
        ("C7", "IV: its B flat is not in G major"),
        ("Caug", "IV+: its G sharp is not in G major"),
        ("C#dim7", "#iv°: its C sharp and B flat are not in G major"),
        ("G/F", "I with F in the bass: its F is not in G major"),
    ]) func rolesInAMajorKey(_ name: String, _ role: String) {
        #expect(SongFacts.role(of: name, in: StaffKey(sharps: 1)) == role)
    }

    @Test(arguments: [
        ("Am", "i"), ("Bm7b5", "ii°"), ("C", "III"), ("Dm", "iv"), ("Em", "v"), ("F", "VI"),
        ("G", "VII"), ("E7", "V, with the raised 7th of A minor: G sharp"),
        ("G#dim", "vii°, with the raised 7th of A minor: G sharp"),
        ("D", "IV, borrowed from A major: its F sharp is not in A minor"),
    ]) func rolesInAMinorKey(_ name: String, _ role: String) {
        #expect(SongFacts.role(of: name, in: StaffKey(sharps: 0, isMinor: true)) == role)
    }

    /// Better nothing than something wrong.
    @Test(arguments: ["N.C.", "", "Gx", "shapes", "H7"]) func otherWordsHaveNoRole(_ name: String) {
        #expect(SongFacts.role(of: name, in: StaffKey(sharps: 1)) == nil)
    }

    // MARK: Any song

    @Test func badSongsDoNotStopIt() throws {
        for file in RepoFiles.allFixtures {
            let song = try GP5.read(Array(RepoFiles.data(file)))
            for track in song.tracks.indices {
                _ = SongFacts.text(for: .wholeSong, in: song, track: track)
                for bar in song.measureHeaders.indices {
                    _ = SongFacts.text(for: .cursor(bar: bar), in: song, track: track)
                }
            }
        }
    }
}
