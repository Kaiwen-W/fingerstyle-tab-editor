import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Chord names above beats (S4.3, choices A 1a 2a 3b).
@Suite struct ChordNameTests {
    private func note(_ fret: Int8, string: Int = 2) -> Note {
        Note(string: string, value: NoteValue(kind: 1, fret: fret))
    }

    /// A one-track song of 4/4 bars, each given as (melody, thumb).
    private func song(_ bars: ([Beat], [Beat])...) -> Song {
        var song = Song.blank()
        let header = song.measureHeaders[0]
        song.measureHeaders = bars.indices.map { bar in
            var next = header
            if bar > 0 { (next.numerator, next.denominator, next.beams) = (nil, nil, []) }
            return next
        }
        song.tracks = [song.tracks[0]]
        let measure = song.tracks[0].measures[0]
        song.tracks[0].measures = bars.map { melody, thumb in
            var next = measure
            next.voices[0].beats = melody
            next.voices[1].beats = thumb
            return next
        }
        return song
    }

    private var melody: [Beat] { [0, 1, 3, 5].map { Beat(notes: [note($0)]) } }
    private var minims: [Beat] { [0, 2].map { Beat(duration: -1, notes: [note($0, string: 6)]) } }

    private func editor(_ song: Song) -> NoteEditor { NoteEditor(song: song, track: 0) }

    private func at(_ tick: Int, voice: Int = 0, beat: Int?, bar: Int = 0) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: 2, voice: voice, beat: beat)
    }

    private func beats(_ editor: NoteEditor, voice: Int = 0) -> [Beat] {
        editor.song.tracks[0].measures[0].voices[voice].beats
    }

    private func isKept(_ song: Song) throws -> Bool { try GP5.read(GP5.write(song)) == song }

    // MARK: What a chord name looks like

    @Test func chordNamesAreToldFromOtherText() {
        for name in [
            "C", "Am7", "D/F#", "Bb", "Cmaj7", "D7sus4", "Bm/F#", "Am11", "D9", "Dadd9", "Em7/G",
            "Cm6", "G/B", "D13sus4", "Cm(maj7)", "G6add9", "C6/9", "F#m7b5", "Ebmaj7#11", "Gdim",
            "Caug", "C+", "Bdim7", "Asus2", "E5", "CM7", "A7(b9)", "G7#5", "Bbm", "C6/9/E", "Dm-5",
            "C°7", "Bø",
        ] { #expect(ChordName.isChordName(name), "\(name)") }
        for text in [
            "", " ", "Close, like speech", "(T)", "Build", "Dim.", "Dim", "Fade", "Bass", "D.S.",
            "Coda", "Add", "Em7 ", "am7", "H7", "C/", "C/H", "Am7 x2", "Gently", "A tempo", "Cb b",
            "D(", "D)", "Csus4)", "Gadd", "C15", "Bridge", "F.", "Dolce", "B section", "N.H.",
            "C7777777777777777777777777",
        ] { #expect(!ChordName.isChordName(text), "\(text)") }
    }

    /// The user's own songs: all the names in one, none of the words in the other.
    @Test func everyTextOfTheRealSongsIsToldRight() throws {
        let named = try GP5.read(Array(RepoFiles.data("gp5-examples/no-punctuation.gp5")))
        #expect(editor(named).textChordCount == 157)
        let real = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        #expect(editor(real).textChordCount == 0)
        let names = real.tracks[0].measures.flatMap(\.voices).flatMap(\.beats).compactMap(\.chord)
        #expect(names.count == 110 && names.allSatisfy { ChordName.isChordName($0.name) })
    }

    // MARK: Writing

    @Test func aNameIsAddedChangedAndRemoved() throws {
        let original = song((melody, []))
        var editor = editor(original)
        let place = at(960, beat: 1)
        #expect(editor.chordName(at: place) == nil && editor.chordNameRefusal(at: place) == nil)
        let added = editor.setChordName(" Am7 ", at: place)
        #expect(added.changed && added.message == nil && added.cursor == place)
        #expect(editor.chordName(at: place) == "Am7" && beats(editor)[1].chord?.name == "Am7")
        #expect(beats(editor)[1].notes == melody[1].notes && editor.undoName == "Add Chord Name")
        #expect(try isKept(editor.song))
        #expect(editor.setChordName("D/F#", at: place).changed)
        #expect(editor.chordName(at: place) == "D/F#" && editor.undoName == "Change Chord Name")
        #expect(editor.setChordName("", at: place).changed)
        #expect(editor.song == original && editor.undoName == "Remove Chord Name")
        #expect(editor.undo() == place)
        #expect(editor.chordName(at: place) == "D/F#")
        _ = editor.undo()
        _ = editor.undo()
        #expect(editor.song == original && editor.undoName == nil)
        #expect(!editor.setChordName("", at: place).changed && editor.undoName == nil)
    }

    /// Stored as the names in the user's own file are.
    @Test func aNewNameIsStoredLikeTheOnesInRealSongs() throws {
        let real = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let stored = real.tracks[0].measures.flatMap(\.voices).flatMap(\.beats).compactMap(\.chord)
        for chord in stored {
            var editor = editor(song((melody, [])))
            _ = editor.setChordName(chord.name, at: at(0, beat: 0))
            #expect(beats(editor)[0].chord == chord, "\(chord.name)")
        }
    }

    /// The root counts up from C; flats are marked as flats.
    @Test func sharpAndFlatRootsAreStored() throws {
        for (name, root, sharp, type) in [
            ("F#m7b5/E", 6, true, 1), ("Bbmaj7", 10, false, 0), ("C#", 1, true, 0),
            ("Cb", 11, false, 0), ("N.C.", 0, true, 0), ("Build", 0, true, 0),
        ] as [(String, UInt8, Bool, UInt8)] {
            guard case .new(let chord) = Chord(named: name).format else {
                Issue.record("\(name) isn't in the new format")
                continue
            }
            #expect(chord.root == root && chord.sharp == sharp && chord.type == type, "\(name)")
        }
    }

    @Test func theSameNameIsNoEdit() {
        var editor = editor(song((melody, [])))
        _ = editor.setChordName("G", at: at(0, beat: 0))
        #expect(!editor.setChordName("G", at: at(0, beat: 0)).changed)
        #expect(!editor.setChordName(" G", at: at(0, beat: 0)).changed)
        _ = editor.undo()
        #expect(editor.undoName == nil)
    }

    @Test func whatTheFileCannotHoldIsRefused() throws {
        let original = song((melody, []))
        var editor = editor(original)
        let sharp = "Type # for sharp and b for flat. A GP5 file can't store ♯ or ♭."
        for (text, message) in [
            ("F♯m", sharp), ("B♭", sharp),
            ("和弦", "“和” can't be saved in a GP5 file. The name was not changed."),
            ("A\nB", "A chord name is a single line."),
            (String(repeating: "a", count: 23), "A chord name can have at most 22 characters."),
        ] {
            let outcome = editor.setChordName(text, at: at(0, beat: 0))
            #expect(!outcome.changed && outcome.message == message)
        }
        #expect(!editor.setChordName("G", at: at(0, beat: 0, bar: 9)).changed)
        #expect(editor.song == original && editor.undoName == nil)
        // Any short text will do.
        #expect(editor.setChordName("N.C.", at: at(0, beat: 0)).changed)
        #expect(editor.setChordName(String(repeating: "é", count: 22), at: at(0, beat: 0)).changed)
        #expect(try isKept(editor.song))
    }

    /// 2a, as for a wrist thump.
    @Test func itGoesOnTheOtherVoicesBeatWhereYoursHasNone() throws {
        var editor = editor(song((minims, melody)))
        let place = at(960, beat: nil)
        #expect(editor.chordNameRefusal(at: place) == nil)
        #expect(editor.setChordName("Em", at: place).changed)
        #expect(beats(editor, voice: 1)[1].chord?.name == "Em")
        #expect(beats(editor) == minims && editor.chordName(at: place) == "Em")
        #expect(editor.setChordName("", at: place).changed)
        #expect(editor.song == song((minims, melody)))
    }

    @Test func whereNeitherHasABeatARestIsWritten() throws {
        let start = song((Array(melody.prefix(2)), []))
        var editor = editor(start)
        let place = at(1920, beat: nil)
        #expect(!editor.setChordName("", at: place).changed)  // no rest for no name
        let outcome = editor.setChordName("C", at: place)
        #expect(outcome.changed && outcome.cursor.beat == 2)
        #expect(beats(editor).count == 3 && beats(editor)[2].status == 2)
        #expect(beats(editor)[2].chord?.name == "C")
        #expect(try isKept(editor.song))
        #expect(editor.undo() == place)
        #expect(editor.song == start)
        // While the voice still holds a note, and the other has nothing.
        let holding = self.editor(song((minims, [])))
        #expect(
            holding.chordNameRefusal(at: at(960, beat: nil))
                == "The melody is still holding a minim here. Shorten it first.")
    }

    @Test func aMomentHasOneNameWhicheverVoiceHoldsIt() {
        var both = song((melody, melody))
        both.tracks[0].measures[0].voices[1].beats[0].text = "Em7"
        var editor = editor(both)
        #expect(editor.chordName(at: at(0, beat: 0)) == "Em7")
        #expect(editor.setChordName("Em9", at: at(0, beat: 0)).changed)
        #expect(beats(editor)[0].chord == nil && beats(editor, voice: 1)[0].chord?.name == "Em9")
        both.tracks[0].measures[0].voices[0].beats[0].text = "Em"
        editor = self.editor(both)
        #expect(editor.setChordName("", at: at(0, beat: 0)).changed)
        #expect(editor.chordName(at: at(0, beat: 0)) == nil)  // both are gone
    }

    @Test func aDiagramStaysWithItsChord() throws {
        var song = song((melody, []))
        var editor = editor(song)
        _ = editor.setChordName("C", at: at(0, beat: 0))
        song = editor.song
        song.tracks[0].measures[0].voices[0].beats[0].chord = diagram("C")
        editor = self.editor(song)
        _ = editor.setChordName("Cadd9", at: at(0, beat: 0))
        #expect(beats(editor)[0].chord == diagram("Cadd9"))
        let removed = editor.setChordName("", at: at(0, beat: 0))
        #expect(
            removed.message == "The chord’s fret diagram went with its name. ⌘Z brings them back.")
        #expect(beats(editor)[0].chord == nil)
    }

    private func diagram(_ name: String) -> Chord {
        Chord(name: name, format: .old(firstFret: 1, frets: [0, 1, 0, 2, 3, -1]))
    }

    // MARK: Names stored as text

    @Test func changingATextNameMakesItAChord() throws {
        var song = song((melody, []))
        song.tracks[0].measures[0].voices[0].beats[0].text = "(T) Em7"
        song.tracks[0].measures[0].voices[0].beats[1].text = "Em7"
        var editor = editor(song)
        #expect(!editor.setChordName("Em7", at: at(0, beat: 0)).changed)
        _ = editor.setChordName("Em9", at: at(0, beat: 0))
        #expect(beats(editor)[0].chord?.name == "Em9" && beats(editor)[0].text == "(T)")
        _ = editor.setChordName("", at: at(960, beat: 1))
        #expect(beats(editor)[1] == melody[1])
        #expect(try isKept(editor.song))
    }

    @Test func convertingLeavesOtherTextAlone() throws {
        var song = song((melody, melody))
        let texts = ["(T) Em7", "Close, like speech", "D/F#", "(T)"]
        for (index, text) in texts.enumerated() {
            song.tracks[0].measures[0].voices[0].beats[index].text = text
        }
        song.tracks[0].measures[0].voices[1].beats[1].text = "G"
        var editor = editor(song)
        #expect(editor.textChordCount == 3)
        let outcome = editor.convertTextChords(at: at(960, beat: 1))
        #expect(outcome.changed && outcome.cursor == at(960, beat: 1))
        #expect(outcome.message == "3 text chords are now chord names. ⌘Z turns them back.")
        #expect(beats(editor).map(\.text) == ["(T)", "Close, like speech", nil, "(T)"])
        #expect(beats(editor).map { $0.chord?.name } == ["Em7", nil, "D/F#", nil])
        #expect(beats(editor, voice: 1)[1].chord?.name == "G")
        #expect(editor.textChordCount == 0 && editor.undoName == "Convert Text Chords")
        #expect(try isKept(editor.song))
        #expect(
            editor.convertTextChords(at: at(0, beat: 0)).message
                == "There are no chord names stored as text.")
        _ = editor.undo()
        #expect(editor.song == song)
    }

    @Test func aRealSongConverts() throws {
        let path = "gp5-examples/no-punctuation.gp5"
        let original = try GP5.read(Array(RepoFiles.data(path)))
        var editor = editor(original)
        let before = TabLayout(song: original, track: 0, width: 760)
        #expect(editor.convertTextChords(at: at(0, beat: 0)).changed)
        #expect(editor.textChordCount == 0)
        #expect(try isKept(editor.song))
        // They look the same: the text was already drawn as names.
        #expect(TabLayout(song: editor.song, track: 0, width: 760) == before)
        _ = editor.undo()
        #expect(try GP5.write(editor.song) == Array(RepoFiles.data(path)))
    }

    // MARK: Names to choose from (3b)

    @Test func namesOfTheSongAreOffered() {
        var song = song((melody, melody))
        for (index, name) in ["Em11", "Em7", "G", "Em9"].enumerated() {
            song.tracks[0].measures[0].voices[0].beats[index].text = name
        }
        var editor = editor(song)
        _ = editor.setChordName("Em7", at: at(0, beat: 0))
        #expect(editor.song.chordNames(startingWith: "Em") == ["Em7", "Em9"])
        _ = editor.undo()
        #expect(editor.song.chordNames(startingWith: "Em") == ["Em7", "Em9", "Em11"])
        #expect(editor.song.chordNames(startingWith: " Em7") == [])  // nothing to add
        #expect(editor.song.chordNames(startingWith: "em") == [])
        #expect(editor.song.chordNames(startingWith: "") == [])
        song = editor.song
        for (index, name) in ["Em", "Em6", "Emaj7", "Em7b5"].enumerated() {
            song.tracks[0].measures[0].voices[1].beats[index].text = name
        }
        #expect(song.chordNames(startingWith: "E").count == 5)
    }

    // MARK: On the page

    private func layout(_ song: Song) -> TabLayout { TabLayout(song: song, track: 0, width: 760) }

    @Test func textNamesAreDrawnAsNamesAndOtherTextIsNot() throws {
        var song = song((melody, []))
        let plain = layout(song)
        song.tracks[0].measures[0].voices[0].beats[2].text = "Sing out"
        #expect(layout(song) == plain)
        song.tracks[0].measures[0].voices[0].beats[1].text = "(T) Bm/F#"
        let line = layout(song).lines[0]
        #expect(line.techniques.chords.map(\.name) == ["Bm/F#"])
        #expect(line.techniques.thumps.count == 1)
        let x = line.bars[0].x(atTick: 960)
        #expect(abs(line.techniques.chords[0].frame.midX - x) < 0.01)
        song.tracks[0].measures[0].voices[0].beats[1].chord = Chord(
            name: "D", format: .old(firstFret: 0, frets: []))
        #expect(layout(song).lines[0].techniques.chords.map(\.name) == ["D"])
    }

    /// Where a name is typed is where it will be, also on a line that has none yet.
    @Test func everyLineKnowsWhereItsNamesGo() throws {
        let empty = layout(song((melody, []))).lines[0]
        var editor = editor(song((melody, [])))
        _ = editor.setChordName("G", at: at(0, beat: 0))
        let named = layout(editor.song).lines[0]
        #expect(abs(named.chordBaseline - named.techniques.chords[0].frame.maxY) < 0.01)
        #expect(abs(empty.chordBaseline - named.chordBaseline) < 0.01)
        for path in RepoFiles.realExamples {
            for line in layout(try GP5.read(Array(RepoFiles.data(path)))).lines {
                for chord in line.techniques.chords {
                    #expect(abs(line.chordBaseline - chord.frame.maxY) < 0.01)
                }
            }
        }
    }

    @Test func aPointOnANameFindsItsBeat() throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        let layout = layout(song)
        let editor = editor(song)
        for line in layout.lines {
            for chord in line.techniques.chords {
                let found = try #require(
                    layout.namedChord(at: CGPoint(x: chord.frame.midX, y: chord.frame.midY)))
                #expect(
                    editor.chordName(at: at(found.tick, beat: nil, bar: found.bar)) == chord.name)
            }
        }
        #expect(layout.namedChord(at: CGPoint(x: 300, y: layout.lines[0].stringYs[2])) == nil)
    }

    @Test(arguments: ["chord-names", "chord-names-dark"])
    func snapshot(name: String) throws {
        let dark = name.hasSuffix("dark")
        var first = melody
        first[0].text = "Em7"
        first[1].text = "Close, like speech"
        first[2].text = "(T) Cmaj7"
        var second = melody
        second[0].chord = diagram("C")
        var editor = editor(song((first, []), (second, minims), (melody, minims)))
        _ = editor.setChordName("D/F#", at: at(1920, beat: 2, bar: 1))
        _ = editor.setChordName("Bbmaj7#11", at: at(0, beat: 0, bar: 2))
        _ = editor.setChordName("N.C.", at: at(960, beat: 1, bar: 2))
        let layout = layout(editor.song)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<layout.lines.count, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    // MARK: Files

    @Test func copiesForOtherReaders() throws {
        let folder = RepoFiles.url("out/s43")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for path in RepoFiles.realExamples {
            var editor = editor(try GP5.read(Array(RepoFiles.data(path))))
            _ = editor.convertTextChords(at: at(0, beat: 0))
            let map = CursorMap(song: editor.song, track: 0)
            for (bar, name) in ["S43add", "F#m7b5/E"].enumerated() {
                let place = map.moved(map.start, .firstMoment(ofBar: bar + 1))
                #expect(editor.setChordName(name, at: place).changed)
            }
            #expect(try isKept(editor.song))
            try Data(GP5.write(editor.song)).write(
                to: folder.appendingPathComponent(
                    "written-" + (path as NSString).lastPathComponent))
        }
    }
}
