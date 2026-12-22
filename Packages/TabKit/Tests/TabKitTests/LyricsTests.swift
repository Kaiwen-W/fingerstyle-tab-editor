import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Words under the notes (S4.4, choices B 1a 2a 3a).
@Suite struct LyricsTests {
    private func note(_ fret: Int8, string: Int = 2, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret))
    }

    private func beat(_ fret: Int8) -> Beat { Beat(notes: [note(fret)]) }
    private let rest = Beat(status: 2)
    private var held: Beat { Beat(notes: [note(0, kind: 2)]) }
    private var four: [Beat] { [0, 1, 3, 5].map(beat) }

    /// A one-track song of 4/4 bars, each given as (melody, thumb).
    private func song(_ bars: [([Beat], [Beat])], words: String = "", from bar: Int32 = 1) -> Song {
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
        song.header.lyrics.trackChoice = 1
        song.header.lyrics.lines[0] = LyricLine(startingMeasure: bar, text: words)
        return song
    }

    private func editor(_ song: Song) -> NoteEditor { NoteEditor(song: song, track: 0) }

    private func at(_ tick: Int, bar: Int = 0, beat: Int?, voice: Int = 0) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: 2, voice: voice, beat: beat)
    }

    /// The word under each note that can have one, with "-" where it goes on: "Morn- ing _ on".
    private func shown(_ song: Song, track: Int = 0) -> String {
        let words = song.lyricWords(track: track)
        return song.lyricNotes(track: track).map { note in
            words.first { $0.note == note }.map { $0.text + ($0.isJoined ? "-" : "") } ?? "_"
        }.joined(separator: " ")
    }

    private func text(_ song: Song) -> String { song.header.lyrics.lines[0].text }

    private func isKept(_ song: Song) throws -> Bool { try GP5.read(GP5.write(song)) == song }

    // MARK: Which note each word belongs to (as MuseScore has it, out/s44/rule/)

    @Test func wordsGoToNewlyPlayedMelodyNotes() {
        let partlyHeld = Beat(notes: [note(0, kind: 2), note(4, string: 3)])
        let bars = [([beat(0), rest, held, beat(3)], four), ([], four), ([partlyHeld] + four, [])]
        let song = song(bars, words: "a b c d e f")
        #expect(shown(song) == "a b c d e f")
        #expect(song.lyricNotes(track: 0).map(\.bar) == [0, 0, 2, 2, 2, 2])
        #expect(song.lyricNotes(track: 0).map(\.tick) == [0, 2880, 960, 1920, 2880, 3840])
    }

    @Test func spacesAndHyphensAreReadAsMuseScoreDoes() {
        let bars = [(four, [] as [Beat]), (four, [])]
        for (words, expected) in [
            ("re-mem-ber me", "re- mem- ber me _ _ _ _"), ("a  b   c", "a _ b _ _ c _ _"),
            ("me--lo x", "me- _ lo x _ _ _ _"), ("a b\nc\r\nd", "a b c _ d _ _ _"),
            ("  a", "_ _ a _ _ _ _ _"), ("a+b [c] d,", "a+b [c] d, _ _ _ _ _"),
            ("", "_ _ _ _ _ _ _ _"),
        ] {
            #expect(shown(song(bars, words: words)) == expected, "\(words)")
        }
        // The stored bar is where they start.
        #expect(shown(song(bars, words: "a b", from: 2)) == "_ _ _ _ a b _ _")
    }

    /// As in the MusicXML MuseScore 4.7.8 makes of this file.
    @Test func theGeneratedFileReadsAsInMuseScore() throws {
        let song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/lyrics-thump.gp5")))
        let words = song.lyricWords(track: 0).map {
            "\($0.text) \($0.note.bar + 1):\($0.note.tick)"
        }
        #expect(
            words == [
                "one 1:0", "two 1:960", "three 1:1920", "four 1:2880", "five 2:0", "six 2:960",
                "seven 2:1920", "eight 2:2880",
            ])
    }

    @Test func onlyTheChosenTrackHasWords() {
        var song = song([(four, [])], words: "a b")
        song.tracks.append(song.tracks[0])
        #expect(shown(song) == "a b _ _" && shown(song, track: 1) == "_ _ _ _")
        song.header.lyrics.trackChoice = 0
        #expect(shown(song) == "_ _ _ _")
        song.header.lyrics.trackChoice = 1
        #expect(
            NoteEditor(song: song, track: 1).lyricsRefusal()
                == "The words of this song are under the track “\(song.tracks[0].name)”. "
                + "Choose that track to change them.")
        #expect(editor(song).lyricsRefusal() == nil)
        #expect(
            editor(self.song([([rest], four)])).lyricsRefusal()
                == "There are no melody notes to put words under yet.")
    }

    // MARK: The box's text

    @Test func theBoxOpensAtTheCursorsNote() {
        var editor = editor(song([(four, four), ([rest] + four.prefix(3), four)], words: "a b"))
        #expect(editor.lyricsText(at: at(960, beat: 1)) == ("a b", 2))
        // Further on, spaces lead to the note.
        #expect(editor.lyricsText(at: at(2880, beat: 3)) == ("a b  ", 5))
        // A rest goes to the next note, and after the last note it is the last.
        #expect(editor.lyricsText(at: at(0, bar: 1, beat: 0)) == ("a b   ", 6))
        #expect(editor.lyricsText(at: at(3840, bar: 1, beat: nil)).offset == 8)
        editor = self.editor(song([(four, []), (four, [])], words: "c-d", from: 2))
        #expect(editor.lyricsText(at: at(960, bar: 1, beat: 1)) == ("    c-d", 6))
        #expect(LyricText.noteIndex(in: "    c-d", at: 6) == 5)
    }

    @Test func theTextCursorHasANoteAndAWord() {
        let text = "Morn-ing  light"
        #expect(
            [0, 4, 5, 8, 9, 10, 15].map { LyricText.noteIndex(in: text, at: $0) } == [
                0, 0, 1, 1, 2, 3, 3,
            ])
        #expect((0..<4).map { LyricText.offset(ofNote: $0, in: text) } == [0, 5, 9, 10])
        #expect(LyricText.offset(ofNote: 4, in: text) == nil)
        #expect(LyricText.wordRange(in: text, at: 6) == 5..<8)
        #expect(LyricText.wordRange(in: text, at: 9) == 9..<9)
        #expect(LyricText.wordRange(in: text, at: 15) == 10..<15)
    }

    @Test func pastedTextIsTidied() {
        #expect(LyricText.cleaned("  one\ttwo \r\n\r\n three\u{a0}four\n") == "one two\nthree four")
        #expect(LyricText.cleaned("love - oh – re-mem-ber") == "love oh – re-mem-ber")
    }

    // MARK: Saving

    @Test func doneIsOneStep() throws {
        let original = song([(four, []), (four, [])])
        var editor = editor(original)
        let (before, after) = (at(0, beat: 0), at(960, beat: 1))
        let outcome = editor.setLyrics("Morn-ing light", from: before, at: after)
        #expect(outcome.changed && outcome.cursor == after && editor.undoName == "Add Lyrics")
        #expect(shown(editor.song) == "Morn- ing light _ _ _ _ _")
        #expect(try isKept(editor.song))
        #expect(editor.songWithLyrics("Morn-ing light") == editor.song)
        #expect(editor.setLyrics("x", from: before, at: after).changed)
        #expect(editor.undoName == "Change Lyrics")
        #expect(editor.setLyrics(" ", from: before, at: after).changed)
        #expect(editor.undoName == "Remove Lyrics" && text(editor.song).isEmpty)
        for _ in 1...2 { _ = editor.undo() }
        #expect(shown(editor.song).hasPrefix("Morn-") && editor.undo() == before)
        #expect(editor.song == original)
        #expect(!editor.setLyrics("  ", from: before, at: after).changed && editor.undoName == nil)
    }

    /// MuseScore repeats a word to the song's end after "- " or a last "-".
    @Test func whatMuseScoreMisreadsIsNeverWritten() {
        for (typed, stored, expected) in [
            ("qui- et", "qui--et", "qui- _ et _"), ("a b-", "a b", "a b _ _"),
            ("a - b", "a   b", "a _ _ b"), ("a -b", "a  b", "a _ b _"), ("a  ", "a", "a _ _ _"),
            ("a\nb \n", "a\nb", "a b _ _"),
        ] {
            var editor = editor(song([(four, [])]))
            _ = editor.setLyrics(typed, from: at(0, beat: 0), at: at(0, beat: 0))
            #expect(text(editor.song) == stored && shown(editor.song) == expected, "\(typed)")
        }
        // It also starts in the wrong place unless the text starts at bar 1.
        var editor = editor(song([(four, []), (four, [])], words: "a b", from: 2))
        _ = editor.setLyrics("    a c", from: at(0, beat: 0), at: at(0, beat: 0))
        #expect(
            editor.song.header.lyrics.lines[0] == LyricLine(startingMeasure: 1, text: "    a c"))
    }

    @Test func nothingChangedKeepsTheFileAsItWas() {
        for words in ["a b\r\nc", "a- b", "a b  "] {
            let original = song([(four, []), (four, [])], words: words, from: 2)
            var editor = editor(original)
            let box = editor.lyricsText(at: at(0, bar: 1, beat: 0)).text
            #expect(!editor.setLyrics(box, from: at(0, beat: 0), at: at(0, beat: 0)).changed)
            #expect(editor.song == original && text(editor.song) == words)
        }
    }

    @Test func lettersTheFileCannotHoldAreRefused() {
        #expect(LyricText.unstorable(in: "a 和 弦 é ’ 和\n") == ["和", "弦"])
        var editor = editor(song([(four, [])], words: "a"))
        let outcome = editor.setLyrics("a 和", from: at(0, beat: 0), at: at(0, beat: 0))
        #expect(!outcome.changed && outcome.message == "A GP5 file can’t store “和”.")
        #expect(text(editor.song) == "a")
        // An accent typed on its own joins its letter.
        #expect(editor.setLyrics("cafe\u{301}", from: at(0, beat: 0), at: at(0, beat: 0)).changed)
        #expect(text(editor.song) == "café")
    }

    @Test func otherLinesAndWordsWithoutANoteAreKept() {
        var original = song([(four, [])], words: "a b")
        original.header.lyrics.lines[1].text = "second verse"
        var editor = editor(original)
        _ = editor.setLyrics("a b c d e-f g", from: at(0, beat: 0), at: at(0, beat: 0))
        #expect(editor.song.header.lyrics.lines[1].text == "second verse")
        #expect(text(editor.song) == "a b c d e-f g" && shown(editor.song) == "a b c d")
        #expect(editor.wordsWithoutNotes(in: "a b c d e-f g") == 3)
        #expect(editor.wordsWithoutNotes(in: "a b c d  ") == 0)
    }

    // MARK: Words stay under their notes (1a)

    private func words(_ song: Song) -> [String] {
        song.lyricWords(track: 0).map { word in
            let voice = song.tracks[0].measures[word.note.bar].voices[0].beats
            var tick = 0
            let fret = voice.first { beat in
                defer { tick += beat.ticks }
                return tick == word.note.tick && beat.status != 0
            }?.notes.first?.value?.fret
            return "\(word.text)\(fret ?? -1)"
        }
    }

    @Test func aNewNoteHasNoWord() throws {
        let start = song([([beat(0), rest, beat(3), beat(5)], []), (four, [])], words: "a-b c d")
        var editor = editor(start)
        _ = editor.type(digit: 9, at: at(960, beat: 1), time: 0)
        #expect(shown(editor.song) == "a- _ b c d _ _ _")
        #expect(text(editor.song) == "a--b c d" && editor.undoName == "Typing")
        #expect(try isKept(editor.song))
        _ = editor.undo()
        #expect(editor.song == start && text(editor.song) == "a-b c d")
        _ = editor.redo()
        #expect(text(editor.song) == "a--b c d")
        // Also as the second digit joins the first.
        _ = editor.undo()
        _ = editor.type(digit: 1, at: at(960, beat: 1), time: 0)
        _ = editor.type(digit: 2, at: at(960, beat: 1), time: 0.2)
        #expect(shown(editor.song) == "a- _ b c d _ _ _")
    }

    @Test func aDeletedNoteTakesItsWordWithIt() {
        var editor = editor(song([(four, []), (four, [])], words: "re-mem-ber me now"))
        _ = editor.deleteNote(at: at(1920, beat: 2))
        #expect(shown(editor.song) == "re- mem me now _ _ _")
        // Typed again, the note is a new one.
        _ = editor.type(digit: 3, at: at(1920, beat: 2), time: 0)
        #expect(shown(editor.song) == "re- mem _ me now _ _ _")
        _ = editor.undo()
        _ = editor.undo()
        _ = editor.deleteNote(at: at(960, beat: 1))
        #expect(shown(editor.song) == "re- ber me now _ _ _")
        _ = editor.undo()
        let outcome = editor.deleteBeat(at: at(960, beat: 1))
        #expect(outcome.message == "Deleted with this beat: the word “mem”. ⌘Z brings it back.")
        #expect(shown(editor.song) == "re- ber me now _ _ _")
        // Another fret, a rest before it or another length: the same note, the same word.
        _ = editor.type(digit: 7, at: at(0, beat: 0), time: 5)
        _ = editor.insertBeat(at: at(0, beat: 0))
        _ = editor.setLength(1, at: at(960, beat: 1))
        #expect(shown(editor.song) == "re- ber me now _ _ _")
    }

    @Test func wordsMoveWithTheirBars() throws {
        let start = song([(four, []), (four, []), (four, [])], words: "a b c d e f g h i\nj")
        var editor = editor(start)
        _ = editor.insertBar(after: false, at: at(0, bar: 1, beat: 0))
        #expect(shown(editor.song) == "a b c d e f g h i j _ _")
        _ = editor.undo()
        _ = editor.deleteBar(at: at(0, bar: 1, beat: 0))
        #expect(shown(editor.song) == "a b c d i j _ _" && text(editor.song) == "a b c d i\nj")
        #expect(try isKept(editor.song))
        _ = editor.undo()
        #expect(editor.song == start)
    }

    /// The first bar's words are counted from the stored bar, which moves too.
    @Test func aStoredStartingBarStillWorks() {
        var editor = editor(song([(four, []), (four, [])], words: "a b", from: 2))
        _ = editor.insertBar(after: false, at: at(0, beat: 0))
        #expect(shown(editor.song) == "_ _ _ _ a b _ _")
        _ = editor.undo()
        _ = editor.deleteNote(at: at(0, beat: 0))
        #expect(shown(editor.song) == "_ _ _ a b _ _")
    }

    @Test func copiedAndCutNotesBringTheirWords() {
        var editor = editor(song([(four, []), ([], [])], words: "a b-c d"))
        let map = CursorMap(song: editor.song, track: 0)
        let bar = map.bar(at: at(0, beat: 0))
        let clip = editor.copy(bar).clip
        _ = editor.paste(clip, at: at(0, bar: 1, beat: nil))
        #expect(shown(editor.song) == "a b- c d a b- c d")
        _ = editor.undo()
        #expect(shown(editor.song) == "a b- c d")
        let cut = editor.cut(bar, at: at(0, beat: 0)).clip
        #expect(shown(editor.song) == "" && text(editor.song).isEmpty)
        _ = editor.paste(cut, at: at(0, beat: nil))
        #expect(shown(editor.song) == "a b- c d")
    }

    @Test func waitingWordsGoToNotesAddedAtTheEnd() {
        var editor = editor(song([(Array(four.prefix(2)), [])], words: "a b c d"))
        #expect(shown(editor.song) == "a b")
        _ = editor.type(digit: 5, at: at(1920, beat: nil), time: 0)
        #expect(shown(editor.song) == "a b c" && text(editor.song) == "a b c d")
        _ = editor.deleteNote(at: at(0, beat: 0))
        #expect(shown(editor.song) == "b c" && text(editor.song) == "b c d")
    }

    @Test func realSongsWithoutWordsAreLeftAlone() throws {
        for path in RepoFiles.realExamples {
            let bytes = Array(try RepoFiles.data(path))
            let song = try GP5.read(bytes)
            var editor = editor(song)
            let place = CursorMap(song: song, track: 0).start
            _ = editor.insertBeat(at: place)
            #expect(editor.song.header.lyrics == song.header.lyrics)
            _ = editor.undo()
            #expect(try GP5.write(editor.song) == bytes)
        }
    }

    // MARK: Go to (⌘F, then ⌘L)

    @Test func goToFindsWords() {
        let song = song(
            [(four, []), (four, []), (four, [])], words: "Re-mem-ber me, the hill\nre-mem-ber you")
        let box = GoTo(song: song, title: "Song")
        func found(_ query: String, _ kind: GoTo.Kind = .lyrics) -> [String] {
            box.search(query, in: kind).results.map {
                "\($0.title) \($0.bar) \($0.note?.tick ?? -1)"
            }
        }
        #expect(
            found("remember") == [
                "Remember me, the hill 1 0", "remember you 2 1920",
            ])
        #expect(found("REMEMBER me") == ["Remember me, the hill 1 0"])
        #expect(found("hil") == ["hill remember you 2 960"])
        #expect(found("me the") == ["me, the hill remember you 1 2880"])
        #expect(found("hill", .all) == ["hill remember you 2 960"])
        #expect(found("hill", .sections).isEmpty)
        #expect(
            box.search("zebra", in: .lyrics).message
                == .init(text: "No lyrics match “zebra”.", isProblem: true))
        #expect(
            box.search(" ", in: .lyrics).message
                == .init(text: "Type words from the lyrics.", isProblem: false))
    }

    // MARK: On the page

    private func layout(_ song: Song, width: CGFloat = 760) -> TabLayout {
        TabLayout(song: song, track: 0, width: width, rhythm: .aboveAndBelow)
    }

    @Test func wordsStandUnderTheirNotesInARowOfTheirOwn() {
        let bars = [(four, four), (four, four)]
        let plain = layout(song(bars)).lines[0]
        let song = song(bars, words: "Morn-ing light on the qui-et hill")
        let line = layout(song).lines[0]
        #expect(plain.lyrics.words.isEmpty && line.height > plain.height)
        #expect(
            line.lyrics.words.map(\.text)
                == "Morn ing light on the qui et hill"
                .split(separator: " ").map(String.init))
        for word in line.lyrics.words {
            let bar = line.bars[word.bar]
            #expect(abs(word.frame.midX - bar.x(atTick: word.tick)) < 0.01)
            #expect(abs(word.frame.maxY - line.lyrics.words[0].frame.maxY) < 0.01)
            #expect(word.frame.minY > line.staffBottom + 7 + 22)
            #expect(word.frame.maxY < line.top + line.height)
        }
        #expect(line.lyrics.hyphens.count == 2)
        let (first, second) = (line.lyrics.words[0].frame, line.lyrics.words[1].frame)
        #expect(line.lyrics.hyphens[0].minX > first.maxX)
        #expect(line.lyrics.hyphens[0].maxX < second.minX)
    }

    @Test func wordsNeverOverlapOrLeaveThePage() {
        let words = Array(repeating: "through-stretched strengths a", count: 12)
            .joined(separator: " ")
        let quavers = (0..<8).map { Beat(duration: 1, notes: [note(Int8($0))]) }
        let song = song(Array(repeating: (quavers, four), count: 6), words: words)
        for width: CGFloat in [500, 760, 1100] {
            for line in layout(song, width: width).lines {
                let frames = line.lyrics.words.map(\.frame)
                #expect(!frames.isEmpty)
                for (left, right) in zip(frames, frames.dropFirst()) {
                    #expect(right.minX - left.maxX >= 3)
                }
                for hyphen in line.lyrics.hyphens {
                    #expect(frames.allSatisfy { !$0.intersects(hyphen) })
                }
                #expect(frames.allSatisfy { $0.minX >= line.staffLeft - 0.01 })
                #expect(frames.allSatisfy { $0.maxX <= line.staffRight + 0.01 })
            }
        }
    }

    @Test func onlyLinesWithWordsGetTheRow() {
        let bars = Array(repeating: (four, four), count: 12)
        let (plain, some) = (layout(song(bars)), layout(song(bars, words: "a b")))
        #expect(some.lines.count == plain.lines.count && some.lines.count > 1)
        #expect(some.lines[0].height > plain.lines[0].height)
        #expect(some.lines[1].height == plain.lines[1].height)
    }

    @Test(arguments: ["lyrics", "lyrics-dark"])
    func snapshot(name: String) throws {
        let dark = name.hasSuffix("dark")
        let muted = four.map { beat in
            var beat = beat
            beat.notes = [note(0, string: 6)]
            beat.notes[0].effects = NoteEffects(flags2: 0x02)
            return beat
        }
        let layout = layout(
            song(
                [
                    (four, four), ([beat(2), rest, beat(0), beat(3)], muted),
                    ([beat(1), held, beat(5), beat(7)], four), (four, four), (four, four),
                    (four, four),
                ], words: "Morn-ing light on the qui-et hill--side  and strengthened hearts a-wake")
        )
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<layout.lines.count, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    // MARK: Files

    @Test func copiesForOtherReaders() throws {
        let folder = RepoFiles.url("out/s44")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for path in RepoFiles.realExamples {
            var editor = editor(try GP5.read(Array(RepoFiles.data(path))))
            let notes = editor.song.lyricNotes(track: 0)
            // Each word names its note, so other readers can be checked: bar 9 on.
            let start = try #require(notes.firstIndex { $0.bar >= 8 })
            let words = notes[start..<(start + 60)].map { "b\($0.bar + 1)t\($0.tick)" }
            let text = String(repeating: " ", count: start) + words.joined(separator: " ")
            let place = CursorMap(song: editor.song, track: 0).start
            #expect(editor.setLyrics(text, from: place, at: place).changed)
            #expect(try isKept(editor.song))
            try Data(GP5.write(editor.song)).write(
                to: folder.appendingPathComponent(
                    "written-" + (path as NSString).lastPathComponent))
        }
    }
}
