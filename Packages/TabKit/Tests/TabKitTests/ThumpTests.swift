import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Wrist thumps (S4.1, look A with 1a 2a 3b): "(T)" at the start of a beat's text, drawn as a ring.
@Suite struct ThumpTests {
    private func note(_ fret: Int8, string: Int = 2, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: 6)
    }

    private let rest = Beat(status: 2)

    /// Bars of (melody, thumb) in 4/4.
    private func song(_ bars: ([Beat], [Beat])...) -> Song {
        var song = Song.blank()
        song.measureHeaders = bars.map { _ in song.measureHeaders[0] }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    /// 3 5 7 5 on the B string.
    private var melody: [Beat] { [3, 5, 7, 5].map { Beat(notes: [note($0)]) } }

    private func at(
        _ tick: Int, voice: Int = 0, beat: Int?, bar: Int = 0, string: Int = 2
    ) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat)
    }

    private func texts(_ song: Song, voice: Int = 0, bar: Int = 0) -> [String?] {
        song.tracks[0].measures[bar].voices[voice].beats.map(\.text)
    }

    private func editor(_ song: Song) -> NoteEditor { NoteEditor(song: song, track: 0) }

    private func isKept(_ song: Song) throws -> Bool { try GP5.read(GP5.write(song)) == song }

    // MARK: On and off

    @Test func itGoesOnAndOffAndIsUndoable() throws {
        let original = song((melody, []))
        var editor = editor(original)
        let outcome = editor.toggleThump(at: at(960, beat: 1))
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == at(960, beat: 1))
        #expect(texts(editor.song) == [nil, "(T)", nil, nil])
        #expect(editor.hasThump(at: at(960, beat: 1)) && !editor.hasThump(at: at(0, beat: 0)))
        // The string doesn't matter: it is for the beat.
        #expect(editor.hasThump(at: at(960, beat: 1, string: 6)))
        #expect(try isKept(editor.song))
        #expect(editor.undoName == "Wrist Thump")
        let with = editor.song
        #expect(editor.undo() == at(960, beat: 1))
        #expect(editor.song == original && editor.undoName == nil)
        _ = editor.redo()
        #expect(editor.song == with)
        #expect(editor.toggleThump(at: at(960, beat: 1, string: 5)).changed)
        #expect(editor.song == original)
    }

    @Test func otherTextOnTheBeatIsKept() throws {
        for (text, with) in [("Em7", "(T) Em7"), ("let (T) ring", "(T) let (T) ring")] {
            var original = song((melody, []))
            original.tracks[0].measures[0].voices[0].beats[1].text = text
            var editor = editor(original)
            _ = editor.toggleThump(at: at(960, beat: 1))
            #expect(texts(editor.song)[1] == with)
            _ = editor.toggleThump(at: at(960, beat: 1))
            #expect(editor.song == original)
        }
        // One from a file, with no space after it.
        var beat = Beat(text: "(T)slow")
        #expect(beat.hasThump)
        beat = Beat(text: "")
        var empty = editor(song(([beat] + melody.dropFirst(), [])))
        _ = empty.toggleThump(at: at(0, beat: 0))
        #expect(texts(empty.song)[0] == "(T)")
    }

    @Test func onlyTheExactCodeAtTheStartCounts() {
        for text in ["(T)", "(T) let ring", "(T)  x"] { #expect(Beat(text: text).hasThump) }
        for text in ["(t)", " (T)", "let (T) ring", "(T", "T", "[T]", ""] {
            #expect(!Beat(text: text).hasThump, "\(text)")
        }
        #expect(!Beat().hasThump)
    }

    @Test func aTextTooLongForTheFileIsRefused() throws {
        var original = song((melody, []))
        original.tracks[0].measures[0].voices[0].beats[1].text = String(repeating: "é", count: 251)
        var editor = editor(original)
        #expect(editor.toggleThump(at: at(960, beat: 1)).changed)  // 255: the most that fits
        #expect(try isKept(editor.song))
        original.tracks[0].measures[0].voices[0].beats[1].text?.append("é")
        editor = self.editor(original)
        let outcome = editor.toggleThump(at: at(960, beat: 1))
        #expect(!outcome.changed && editor.song == original)
        #expect(outcome.message == "The text on this beat is too long to add a thump to.")
    }

    @Test func restsAndHeldNotesCanHaveOne() throws {
        let original = song(
            ([Beat(notes: [note(5)]), Beat(notes: [note(5, kind: 2)]), rest, rest], []))
        var editor = editor(original)
        #expect(editor.toggleThump(at: at(960, beat: 1)).changed)
        #expect(editor.toggleThump(at: at(1920, beat: 2)).changed)
        #expect(texts(editor.song) == [nil, "(T)", "(T)", nil])
        #expect(editor.song.tracks[0].measures[0].voices[0].beats[2].status == 2)
        #expect(try isKept(editor.song))
    }

    // MARK: Two voices (1a)

    /// Melody: two minims. Thumb: four crotchets on the low E string.
    private var twoVoices: Song {
        song(
            (
                [Beat(duration: -1, notes: [note(3)]), Beat(duration: -1, notes: [note(5)])],
                [3, 2, 0, 2].map { Beat(notes: [note($0, string: 6)]) }
            ))
    }

    @Test func withoutABeatInYourVoiceTheOtherVoicesBeatGetsIt() throws {
        var editor = editor(twoVoices)
        let outcome = editor.toggleThump(at: at(960, beat: nil))
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == at(960, beat: nil))
        #expect(texts(editor.song) == [nil, nil])
        #expect(texts(editor.song, voice: 1) == [nil, "(T)", nil, nil])
        // With a beat in both, your own.
        _ = editor.toggleThump(at: at(1920, beat: 1))
        #expect(texts(editor.song) == [nil, "(T)"])
        #expect(texts(editor.song, voice: 1) == [nil, "(T)", nil, nil])
    }

    @Test func thereIsOneForEachMomentWhicheverVoiceHoldsIt() throws {
        var editor = editor(twoVoices)
        _ = editor.toggleThump(at: at(0, voice: 1, beat: 0))
        #expect(editor.hasThump(at: at(0, beat: 0)))
        // From the melody: it goes off, no second one is added.
        _ = editor.toggleThump(at: at(0, beat: 0))
        #expect(editor.song == twoVoices)
        // A file with one in each voice: both go.
        var both = twoVoices
        both.tracks[0].measures[0].voices[0].beats[0].text = "(T) a"
        both.tracks[0].measures[0].voices[1].beats[0].text = "(T)"
        editor = self.editor(both)
        _ = editor.toggleThump(at: at(0, beat: 0))
        #expect(texts(editor.song) == ["a", nil])
        #expect(texts(editor.song, voice: 1) == [nil, nil, nil, nil])
    }

    // MARK: A free place (2a)

    @Test func inAFreePlaceItComesWithARest() throws {
        let short = song((Array(melody.prefix(3)), []))
        var editor = editor(short)
        let outcome = editor.toggleThump(at: at(2880, beat: nil))
        #expect(outcome.changed && outcome.message == nil)
        #expect(outcome.cursor == at(2880, beat: 3))
        let beats = editor.song.tracks[0].measures[0].voices[0].beats
        try #require(beats.count == 4)
        #expect(beats[3] == Beat(status: 2, text: "(T)"))
        #expect(BarCheck(song: editor.song, track: 0).problems[0] == nil)
        #expect(try isKept(editor.song))
        // The rest and its thump are one step.
        #expect(editor.undo() == at(2880, beat: nil))
        #expect(editor.song == short)
    }

    @Test func inAnEmptyBarItWritesACrotchetRest() throws {
        var editor = editor(song(([], [])))
        let outcome = editor.toggleThump(at: at(0, beat: nil))
        #expect(outcome.changed)
        #expect(
            editor.song.tracks[0].measures[0].voices[0].beats == [Beat(status: 2, text: "(T)")])
    }

    @Test func whileYourVoiceHoldsANoteAndTheOtherHasNothingItSaysSo() throws {
        let original = song(([Beat(duration: -2, notes: [note(3)])], []))
        var editor = editor(original)
        let outcome = editor.toggleThump(at: at(960, beat: nil))
        #expect(!outcome.changed && editor.song == original)
        #expect(
            outcome.message
                == "The melody is still holding a semibreve here. Shorten it first.")
        #expect(!editor.toggleThump(at: at(0, beat: nil, bar: 9)).changed)
    }

    // MARK: A selection (3b)

    private func beats(_ from: TabCursor, _ to: TabCursor) -> TabSelection {
        TabSelection(anchor: from, head: to)
    }

    @Test func everySelectedBeatGetsOneInOneStep() throws {
        let original = song((melody, []), (melody, []))
        var editor = editor(original)
        let cursor = at(0, beat: 0, bar: 1)
        let selection = beats(at(1920, beat: 2), cursor)
        let outcome = editor.toggleThump(at: cursor, in: selection)
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == cursor)
        #expect(texts(editor.song) == [nil, nil, "(T)", "(T)"])
        #expect(texts(editor.song, bar: 1) == ["(T)", nil, nil, nil])
        #expect(try isKept(editor.song))
        #expect(editor.undoName == "Wrist Thumps")
        _ = editor.toggleThump(at: cursor, in: selection)
        #expect(editor.song == original)
        _ = editor.undo()
        _ = editor.undo()
        #expect(editor.song == original && editor.undoName == nil)
    }

    @Test func ifOnlySomeHaveOneTheRestGetIt() throws {
        var editor = editor(song((melody, [])))
        _ = editor.toggleThump(at: at(960, beat: 1))
        let all = beats(at(0, beat: 0), at(2880, beat: 3))
        _ = editor.toggleThump(at: at(2880, beat: 3), in: all)
        #expect(texts(editor.song) == ["(T)", "(T)", "(T)", "(T)"])
    }

    @Test func wholeBarsGetOneForEachMomentOfEitherVoice() throws {
        var editor = editor(twoVoices)
        let cursor = at(0, beat: 0)
        let bar = TabSelection(anchor: cursor, head: cursor, isWholeBars: true)
        _ = editor.toggleThump(at: cursor, in: bar)
        #expect(texts(editor.song) == ["(T)", "(T)"])
        #expect(texts(editor.song, voice: 1) == [nil, "(T)", nil, "(T)"])
        _ = editor.toggleThump(at: cursor, in: bar)
        #expect(editor.song == twoVoices)
    }

    @Test func oneInTheOtherVoiceCountsForASelectedBeat() throws {
        var original = twoVoices
        original.tracks[0].measures[0].voices[1].beats[0].text = "(T)"
        var editor = editor(original)
        let both = beats(at(0, beat: 0), at(1920, beat: 1))
        _ = editor.toggleThump(at: at(1920, beat: 1), in: both)
        #expect(texts(editor.song) == [nil, "(T)"])
        _ = editor.toggleThump(at: at(1920, beat: 1), in: both)
        #expect(editor.song == twoVoices)
    }

    @Test func aSelectionThatCantAllHaveOneIsLeftAsItIs() throws {
        var long = song((melody, []))
        long.tracks[0].measures[0].voices[0].beats[2].text = String(repeating: "a", count: 253)
        var editor = editor(long)
        let outcome = editor.toggleThump(
            at: at(0, beat: 0), in: beats(at(2880, beat: 3), at(0, beat: 0)))
        #expect(!outcome.changed && editor.song == long)
        #expect(
            outcome.message == "The text on a beat in bar 1 is too long to add a thump to.")
        // Nothing in it at all.
        editor = self.editor(song(([], [])))
        let empty = at(0, beat: nil)
        let nothing = editor.toggleThump(
            at: empty, in: TabSelection(anchor: empty, head: empty, isWholeBars: true))
        #expect(!nothing.changed && nothing.message == "There are no beats selected.")
    }

    // MARK: Other edits

    @Test func itStaysWhenTheNotesGoAndGoesWithTheBeat() throws {
        var editor = editor(song((melody, [])))
        _ = editor.toggleThump(at: at(960, beat: 1))
        _ = editor.deleteNote(at: at(960, beat: 1))
        #expect(texts(editor.song)[1] == "(T)")
        #expect(editor.song.tracks[0].measures[0].voices[0].beats[1].status == 2)
        let outcome = editor.deleteBeat(at: at(960, beat: 1))
        #expect(texts(editor.song) == [nil, nil, nil])
        #expect(outcome.message == "Deleted with this beat: the wrist thump. ⌘Z brings it back.")
        var worded = song((melody, []))
        worded.tracks[0].measures[0].voices[0].beats[0].text = "(T) slow"
        editor = self.editor(worded)
        #expect(
            editor.deleteBeat(at: at(0, beat: 0)).message
                == "Deleted with this beat: the wrist thump, the text “slow”. ⌘Z brings it back.")
    }

    @Test func itIsCopiedAndPastedWithItsBeat() throws {
        var editor = editor(song((melody, []), (melody, [])))
        _ = editor.toggleThump(at: at(960, beat: 1))
        let (clip, _) = editor.copy(beats(at(960, beat: 1), at(1920, beat: 2)))
        _ = editor.paste(clip, at: at(0, beat: 0, bar: 1))
        #expect(texts(editor.song, bar: 1) == ["(T)", nil, nil, nil])
    }

    @Test func theStatusBarNamesIt() throws {
        var editor = editor(twoVoices)
        func status(_ cursor: TabCursor) -> String {
            CursorMap(song: editor.song, track: 0).status(cursor)
        }
        _ = editor.toggleThump(at: at(960, beat: nil))
        #expect(status(at(960, beat: nil)).hasSuffix(" · Wrist thump"))
        #expect(
            status(at(960, voice: 1, beat: 1, string: 6)).hasSuffix(
                "Fret 2 · Loudness f · Wrist thump"))
        #expect(!status(at(0, beat: 0)).contains("thump"))
        editor = self.editor(song(([rest] + melody.dropFirst(), [])))
        _ = editor.toggleThump(at: at(0, beat: 0))
        #expect(status(at(0, beat: 0)).hasSuffix("Crotchet rest · Wrist thump"))
    }

    // MARK: Drawing (look A, in a row of its own)

    private func layout(
        _ song: Song, width: CGFloat = 760, rhythm: RhythmStyle? = .aboveAndBelow
    ) -> TabLayout {
        TabLayout(song: song, track: 0, width: width, rhythm: rhythm)
    }

    /// `song` with "(T)" on these beats of its first bar's melody.
    private func thumping(_ beats: [Beat], _ places: Int...) -> Song {
        var song = song((beats, []))
        for place in places { song.tracks[0].measures[0].voices[0].beats[place].text = "(T)" }
        return song
    }

    @Test func aRingIsDrawnRightAboveTheStringsOverItsBeat() throws {
        for rhythm in [RhythmStyle.aboveAndBelow, .underTab, .onNumbers] {
            let line = try #require(
                layout(thumping(melody, 1, 3), rhythm: rhythm).lines.first)
            let bar = try #require(line.bars.first)
            let thumps = line.techniques.thumps
            try #require(thumps.count == 2)
            #expect(abs(thumps[0].center.x - bar.x(atTick: 960)) < 0.01)
            #expect(abs(thumps[1].center.x - bar.x(atTick: 2880)) < 0.01)
            #expect(thumps[0].center.y == thumps[1].center.y)
            #expect((4...5).contains(thumps[0].radius))
            let row = try #require(line.techniques.row)
            #expect(row.upperBound - row.lowerBound == TabStyle.standard.techniqueRowHeight)
            let top = try #require(line.stringYs.first)
            for thump in thumps {
                #expect(thump.frame.minY >= row.lowerBound && thump.frame.maxY <= row.upperBound)
                #expect(thump.frame.maxY < top - 5)  // clear of a number on the top string
            }
            if rhythm != .onNumbers { #expect(row.upperBound == top) }
        }
    }

    @Test func theRowIsOnlyOnLinesWithOne() throws {
        let plain = layout(song((melody, [])))
        let with = layout(thumping(melody, 0))
        #expect(plain.lines[0].techniques.row == nil && plain.lines[0].techniques.thumps.isEmpty)
        #expect(
            abs(
                with.lines[0].height - plain.lines[0].height
                    - TabStyle.standard.techniqueRowHeight) < 0.01)
        var words = song((melody, []))
        words.tracks[0].measures[0].voices[0].beats[0].text = "(t) let (T) ring"
        #expect(layout(words).lines == plain.lines)
    }

    @Test func bothVoicesMakeOneRing() throws {
        var both = twoVoices
        both.tracks[0].measures[0].voices[0].beats[0].text = "(T)"
        both.tracks[0].measures[0].voices[1].beats[0].text = "(T)"
        both.tracks[0].measures[0].voices[1].beats[1].text = "(T)"
        #expect(layout(both).lines[0].techniques.thumps.count == 2)
    }

    @Test func aRestCanHaveOne() throws {
        let line = layout(thumping([rest] + melody.dropFirst(), 0)).lines[0]
        #expect(line.techniques.thumps.count == 1)
    }

    /// Beat 1 has the mark, beat 3 has none; both are thumped. The rings are level, above the mark.
    @Test func ringsAreLevelInARowAboveOtherMarks() throws {
        let marks: [(String, (inout Beat) -> Void)] = [
            ("accent", { $0.notes[0].isAccent = true }),
            ("staccato", { $0.notes[0].effects = NoteEffects(flags2: 0x01) }),
            ("hammer", { $0.notes[0].effects = NoteEffects(flags1: 0x02) }),
            ("slide", { $0.notes[0].effects = NoteEffects(slide: 1) }),
            ("vibrato", { $0.notes[0].effects = NoteEffects(flags2: 0x40) }),
            ("tap", { $0.effects = BeatEffects(slap: 1) }),
            (
                "harmonic",
                { $0.notes[0].effects = NoteEffects(harmonic: .tapped(fret: 15)) }
            ),
            (
                "artificial",
                {
                    $0.notes[0].effects = NoteEffects(
                        harmonic: .artificial(semitone: 2, accidental: 0, octave: 1))
                }
            ),
        ]
        for (name, mark) in marks {
            var beats = melody
            mark(&beats[0])
            let line = layout(thumping(beats, 0, 2)).lines[0]
            let thumps = line.techniques.thumps
            try #require(thumps.count == 2, "\(name)")
            #expect(thumps[0].center.y == thumps[1].center.y, "\(name)")
            let row = try #require(line.techniques.row)
            #expect(thumps[0].frame.minY >= row.lowerBound, "\(name)")
            for frame in occupied(line) {
                #expect(frame.minY >= thumps[0].frame.maxY, "\(name)")
            }
        }
    }

    /// The row is right below the stems, as far from them with other marks on the line as without.
    @Test func theRowIsRightBelowTheStems() throws {
        var accented = melody
        accented[2].notes[0].isAccent = true
        var gaps: [CGFloat] = []
        for beats in [melody, accented] {
            let line = layout(thumping(beats, 0)).lines[0]
            let stems = line.rhythm.stems.filter { $0.voice == 1 }.map(\.bottom)
            let ring = try #require(line.techniques.thumps.first).frame
            gaps.append(ring.minY - (try #require(stems.max())))
        }
        #expect(abs(gaps[0] - gaps[1]) < 0.01)
        #expect((2...12).contains(gaps[0]))
    }

    /// The boxes of everything else in the row above the tab.
    private func occupied(_ line: TabLayout.Line) -> [CGRect] {
        let marks = line.techniques
        return marks.texts.map { $0.box ?? $0.frame }
            + marks.articulations.map {
                CGRect(x: $0.center.x - 3.2, y: $0.center.y - 2.8, width: 6.4, height: 5.6)
            }
            + marks.vibratos.map {
                CGRect(x: $0.from, y: $0.y - 2.5, width: $0.to - $0.from, height: 5)
            }
            + marks.bends.map {
                CGRect(x: $0.tip.x - 2.3, y: $0.tip.y, width: 4.6, height: $0.start.y - $0.tip.y)
            }
            + marks.ranges.map {
                CGRect(
                    x: $0.frame.minX, y: $0.frame.minY,
                    width: max($0.to, $0.frame.maxX) - $0.frame.minX, height: $0.frame.height)
            }
            + marks.chords.map(\.frame)
    }

    /// A thump on every beat of every real song and fixture, in every style, wide and narrow.
    @Test(arguments: RepoFiles.allFixtures)
    func ringsNeverTouchAnythingElse(_ path: String) throws {
        var song = try GP5.read(Array(RepoFiles.data(path)))
        for bar in song.tracks[0].measures.indices {
            for voice in song.tracks[0].measures[bar].voices.indices {
                for beat in song.tracks[0].measures[bar].voices[voice].beats.indices {
                    song.tracks[0].measures[bar].voices[voice].beats[beat].text = "(T)"
                }
            }
        }
        var count = 0
        for rhythm in [RhythmStyle.aboveAndBelow, .underTab, .onNumbers] {
            for width in [500, 760] as [CGFloat] {
                for line in layout(song, width: width, rhythm: rhythm).lines {
                    let rings = line.techniques.thumps.map(\.frame)
                    // One for every moment a beat starts in either voice.
                    let moments = line.bars.reduce(0) { sum, bar in
                        let voices = song.tracks[0].measures[bar.index].voices.map(\.beats)
                        let isEmpty = voices.joined().allSatisfy { $0.status == 0 }
                        return sum + (isEmpty ? 0 : bar.moments.count)
                    }
                    #expect(rings.count == moments)
                    guard !rings.isEmpty else { continue }
                    let row = try #require(line.techniques.row)
                    let others = occupied(line)
                    count += rings.count
                    #expect(Set(rings.map(\.minY)).count == 1)
                    var problems = 0
                    for (index, ring) in rings.enumerated() {
                        if ring.minY < row.lowerBound - 0.01 || ring.maxY > row.upperBound {
                            problems += 1
                        }
                        problems += others.filter { $0.intersects(ring) }.count
                        problems += rings[..<index].filter { $0.intersects(ring) }.count
                    }
                    let bar = line.bars.first?.index ?? 0
                    #expect(problems == 0, "\(rhythm) at \(width), line from bar \(bar + 1)")
                }
            }
        }
        // Every bar of the structure file is empty.
        #expect((count > 0) == !path.hasSuffix("structure.gp5"))
    }

    /// Three bars after the design: a plain beat, an accent, a rest, a hammer-on and a thumb note
    /// alone.
    @Test(arguments: ["thumps", "thumps-dark"])
    func snapshot(name: String) throws {
        let dark = name.hasSuffix("dark")
        let image = try #require(
            TabImage.render(
                layout(designTune), lines: 0..<layout(designTune).lines.count,
                colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    private var designTune: Song {
        var accent = Beat(text: "(T)", notes: [note(0, string: 1)])
        accent.notes[0].isAccent = true
        var hammer = Beat(duration: 1, text: "(T)", notes: [note(1)])
        hammer.notes[0].effects = NoteEffects(flags1: 0x02)
        let bass = [6, 4, 5, 4].map { Beat(notes: [note(2, string: $0)]) }
        var thumbAlone = bass
        thumbAlone[3].text = "(T)"
        return song(
            (
                [
                    Beat(notes: [note(0)]), Beat(text: "(T)", notes: [note(3)]),
                    Beat(notes: [note(2, string: 1)]), accent,
                ], bass
            ),
            (
                [
                    Beat(notes: [note(0, string: 1)]), Beat(status: 2, text: "(T)"), hammer,
                    Beat(duration: 1, notes: [note(3)]), Beat(notes: [note(0, string: 1)]),
                ], bass
            ),
            (
                [
                    Beat(notes: [note(3)]), Beat(notes: [note(1)]),
                    Beat(duration: -1, notes: [note(3)]),
                ],
                thumbAlone
            ))
    }

    // MARK: Files

    /// Both real songs with thumps, for PyGuitarPro and MuseScore to read.
    @Test(arguments: RepoFiles.realExamples)
    func aCopyForOtherReaders(_ path: String) throws {
        let folder = RepoFiles.url("out/s41")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var editor = editor(try GP5.read(Array(RepoFiles.data(path))))
        let map = CursorMap(song: editor.song, track: 0)
        for bar in 0..<8 {
            #expect(editor.toggleThump(at: map.moved(map.start, .firstMoment(ofBar: bar))).changed)
        }
        #expect(try isKept(editor.song))
        try Data(GP5.write(editor.song)).write(
            to: folder.appendingPathComponent("written-" + (path as NSString).lastPathComponent))
    }
}
