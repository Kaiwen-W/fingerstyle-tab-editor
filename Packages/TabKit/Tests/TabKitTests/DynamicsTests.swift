import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Dynamics (S8.1, look A with 1a 2a 3b): one letter per passage, worked out from the notes.
@Suite struct DynamicsTests {
    private func note(
        _ fret: Int8, _ level: Dynamic?, string: Int = 2, kind: UInt8 = 1
    ) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: level?.rawValue)
    }

    private func beats(_ levels: [Dynamic?], string: Int = 2) -> [Beat] {
        levels.map { Beat(notes: [note(3, $0, string: string)]) }
    }

    /// Bars of (melody, thumb) in 4/4.
    private func song(_ bars: [([Beat], [Beat])]) -> Song {
        var song = Song.blank()
        song.measureHeaders = bars.map { _ in song.measureHeaders[0] }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    private func real(_ name: String) throws -> Song {
        try GP5.read([UInt8](RepoFiles.data("gp5-examples/\(name).gp5")))
    }

    private func marks(_ song: Song) -> [String] {
        DynamicMarks.marks(in: song.tracks[0]).map { "\($0.bar + 1) \($0.level.label)" }
    }

    private func levels(_ song: Song, voice: Int = 0, bar: Int = 0) -> [[Int8?]] {
        song.tracks[0].measures[bar].voices[voice].beats.map { $0.notes.map(\.dynamic) }
    }

    private func at(_ tick: Int, voice: Int = 0, beat: Int?, bar: Int = 0) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: 2, voice: voice, beat: beat)
    }

    private func bars(_ first: Int, _ last: Int) -> TabSelection {
        TabSelection(
            anchor: at(0, beat: 0, bar: first), head: at(0, beat: 0, bar: last), isWholeBars: true)
    }

    // MARK: The letters

    @Test func theRealSongsGetTheApprovedLetters() throws {
        #expect(try marks(real("soft-spot")) == ["1 mf", "9 mp", "16 mf", "49 f", "81 mf"])
        #expect(
            try marks(real("no-punctuation")) == [
                "1 p", "3 mf", "8 mp", "16 mf", "38 mp", "40 mf", "56 f", "60 mp", "62 mf", "70 f",
                "78 mf",
            ])
    }

    @Test func accentsAndTheThumbDoNotAddLetters() {
        let accents = beats([.f, .mf, .mf, .mf])
        let thumb = beats([.p, .mp, .p, .pp], string: 6)
        #expect(marks(song([(accents, thumb), (accents, thumb), (accents, thumb)])) == ["1 mf"])
        // With no melody at all, the thumb decides.
        #expect(marks(song([([], thumb), ([], beats([.f, .f, .f, .f]))])) == ["1 p", "2 f"])
    }

    @Test func aLetterStandsWhereTheMelodyComesIn() {
        let quiet = beats([.p, .p, .p, .p])
        let loud = beats([.f, .f, .f, .f])
        let rests = [Beat(status: 2, duration: -2)]
        #expect(
            marks(song([(rests, quiet), (loud, []), (rests, []), (quiet, [])])) == ["2 f", "4 p"])
        #expect(marks(song([(rests, [])])).isEmpty)
        // Held notes aren't played; a note with nothing stored plays as f.
        let held = [Beat(duration: -2, notes: [note(3, .pp, kind: 2)])]
        #expect(marks(song([(beats([nil, nil]), []), (held, [])])) == ["1 f"])
    }

    @Test func impossibleLevelsInAFileAreKeptAndDrawnAsTheNearest() throws {
        var odd = song([(beats([.f, .f, .f, .f]), [])])
        for index in 0..<4 {
            odd.tracks[0].measures[0].voices[0].beats[index].notes[0].dynamic = 99
        }
        #expect(marks(odd) == ["1 fff"])
        for index in 0..<4 {
            odd.tracks[0].measures[0].voices[0].beats[index].notes[0].dynamic = -5
        }
        #expect(marks(odd) == ["1 ppp"])
        #expect(try GP5.read(GP5.write(odd)) == odd)
    }

    // MARK: Drawing

    private func layout(
        _ song: Song, width: CGFloat = 760, rhythm: RhythmStyle? = .aboveAndBelow,
        shown: Bool = true, staff: Bool = false
    ) -> TabLayout {
        var style = TabStyle.standard
        style.showDynamics = shown
        style.showNotation = staff
        return TabLayout(song: song, track: 0, width: width, style: style, rhythm: rhythm)
    }

    @Test func lettersAreDrawnOnceAndOnlyTheirLinesGrow() throws {
        let song = try real("soft-spot")
        let (with, without) = (layout(song), layout(song, shown: false))
        #expect(with.lines.flatMap(\.dynamics).map(\.bar) == [0, 8, 15, 48, 80])
        #expect(with.lines.flatMap(\.dynamics).map(\.level) == [.mf, .mp, .mf, .f, .mf])
        #expect(without.lines.allSatisfy { $0.dynamics.isEmpty })
        for (line, plain) in zip(with.lines, without.lines) {
            #expect(line.bars.map(\.index) == plain.bars.map(\.index))
            let extra = line.dynamics.isEmpty ? 0 : TabStyle.standard.dynamicsRowHeight
            #expect(abs(line.height - plain.height - extra) < 0.001)
        }
    }

    @Test(arguments: RhythmStyle.allCases)
    func lettersSitUnderTheThumbsRhythmAndClearOfEverything(rhythm: RhythmStyle) throws {
        for name in ["soft-spot", "no-punctuation"] {
            let song = try real(name)
            for width in [250.0, 500, 760, 1100] as [CGFloat] {
                let lines = layout(song, width: width, rhythm: rhythm).lines
                #expect(lines.flatMap(\.dynamics).count == (name == "soft-spot" ? 5 : 11))
                for line in lines {
                    let below =
                        (line.rhythm.stems.map(\.frame) + line.rhythm.beams.map(\.frame))
                        .map(\.maxY).max() ?? line.staffBottom
                    for mark in line.dynamics {
                        #expect(mark.frame.minY >= max(below, line.staffBottom))
                        #expect(mark.frame.maxY <= line.top + line.height)
                        #expect(mark.frame.minX >= line.staffLeft - 4)
                    }
                    for (one, next) in zip(line.dynamics, line.dynamics.dropFirst()) {
                        #expect(one.frame.maxX < next.frame.minX)
                    }
                }
            }
        }
    }

    @Test func withTheStaffLettersSitBetweenStaffAndTab() throws {
        for name in ["soft-spot", "no-punctuation"] {
            let lines = layout(try real(name), staff: true).lines
            #expect(lines.flatMap(\.dynamics).count == (name == "soft-spot" ? 5 : 11))
            for line in lines {
                let staff = try #require(line.staff)
                let lowest =
                    staff.rhythm.stems.map(\.frame.maxY).max() ?? staff.lineYs.max() ?? line.top
                for mark in line.dynamics {
                    #expect(mark.frame.minY >= lowest && mark.frame.maxY <= line.staffTop)
                    if let row = line.techniques.row {
                        #expect(mark.frame.maxY <= row.lowerBound)
                    }
                }
            }
        }
    }

    @Test func wordsStayBelowTheLetters() throws {
        var editor = NoteEditor(song: song([(beats([.mf, .mf, .mf, .mf]), [])]), track: 0)
        _ = editor.setLyrics(
            "one two three four", from: at(0, beat: 0), at: at(0, beat: 0))
        let line = try #require(layout(editor.song).lines.first)
        let mark = try #require(line.dynamics.first)
        let word = try #require(line.lyrics.words.first)
        #expect(mark.frame.maxY <= word.frame.minY)
    }

    @Test func snapshots() throws {
        let song = try real("no-punctuation")
        for (name, colors, background) in [
            ("dynamics", TabColors.light, TabColors.lightBackground),
            ("dynamics-dark", .dark, TabColors.darkBackground),
        ] {
            let image = TabImage.render(
                layout(song), lines: 0..<4, colors: colors, background: background)
            try Snapshot.check(#require(image), named: name)
        }
        let staff = TabImage.render(
            layout(try real("soft-spot"), staff: true), lines: 2..<4, colors: .light,
            background: TabColors.lightBackground)
        try Snapshot.check(#require(staff), named: "dynamics-staff")
    }

    // MARK: One beat (1a)

    /// Melody: a chord of f and mf, then three mf. Thumb: four p.
    private var small: Song {
        var melody = beats([.f, .mf, .mf, .mf])
        melody[0].notes.append(note(2, .mf, string: 3))
        return song([(melody, beats([.p, .p, .p, .p], string: 6))])
    }

    @Test func louderAndSofterChangeYourVoicesWholeBeat() throws {
        let original = small
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.changeLoudness(by: 1, at: at(0, beat: 0))
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == at(0, beat: 0))
        #expect(levels(editor.song) == [[7, 6], [5], [5], [5]])
        #expect(levels(editor.song, voice: 1) == levels(original, voice: 1))
        #expect(editor.undoName == "Louder")
        #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
        #expect(editor.changeLoudness(by: -1, at: at(0, beat: 0)).changed)
        #expect(editor.undoName == "Softer" && editor.song == original)
        _ = editor.undo()
        _ = editor.undo()
        #expect(editor.song == original && editor.undoName == nil)
    }

    @Test func theStringUnderTheCursorDoesNotMatter() {
        var editor = NoteEditor(song: small, track: 0)
        var cursor = at(0, beat: 0)
        cursor.string = 5
        #expect(editor.changeLoudness(by: 1, at: cursor).changed)
    }

    @Test func aLetterGivesTheBeatExactlyThatLevel() {
        var editor = NoteEditor(song: small, track: 0)
        #expect(editor.setDynamic(.p, at: at(0, beat: 0)).changed)
        #expect(levels(editor.song) == [[3, 3], [5], [5], [5]])
        #expect(editor.undoName == "Dynamics")
        #expect(editor.dynamic(at: at(0, beat: 0)) == .p)
        // The same again changes nothing and leaves nothing to undo twice.
        #expect(!editor.setDynamic(.p, at: at(0, beat: 0)).changed)
        _ = editor.undo()
        #expect(editor.undoName == nil)
    }

    @Test func theEndsOfTheScaleSaySo() {
        var editor = NoteEditor(song: song([(beats([.fff, .ppp, .f, .f]), [])]), track: 0)
        let loud = editor.changeLoudness(by: 1, at: at(0, beat: 0))
        #expect(!loud.changed && loud.message == "This is already as loud as it goes (fff).")
        let soft = editor.changeLoudness(by: -1, at: at(960, beat: 1))
        #expect(!soft.changed && soft.message == "This is already as soft as it goes (ppp).")
    }

    @Test func whereNothingIsPlayedNothingChanges() {
        let held = Beat(notes: [note(3, .f, kind: 2)])
        let original = song([([Beat(notes: [note(3, .f)]), held, Beat(status: 2)], [])])
        var editor = NoteEditor(song: original, track: 0)
        for cursor in [at(960, beat: 1), at(1920, beat: 2), at(0, voice: 1, beat: nil)] {
            let outcome = editor.changeLoudness(by: 1, at: cursor)
            #expect(!outcome.changed && outcome.message == "There is no note here.")
            #expect(!editor.setDynamic(.p, at: cursor).changed && editor.dynamic(at: cursor) == nil)
        }
        #expect(editor.song == original)
    }

    @Test func graceNotesAndHeldNotesGoAlong() throws {
        var first = note(5, .mf)
        first.effects = NoteEffects()
        first.effects?.grace = Grace(fret: 3, dynamic: 5, transition: 0, duration: 1, flags: 0)
        let tied = Beat(notes: [note(5, .mf, kind: 2)])
        var editor = NoteEditor(
            song: song([([Beat(notes: [first]), tied], []), ([tied], [])]), track: 0)
        #expect(editor.changeLoudness(by: 1, at: at(0, beat: 0)).changed)
        #expect(levels(editor.song) == [[6], [6]] && levels(editor.song, bar: 1) == [[6]])
        #expect(
            editor.song.tracks[0].measures[0].voices[0].beats[0].notes[0].effects?.grace?.dynamic
                == 6)
    }

    // MARK: A selection (2a)

    @Test func aPassageMovesTogether() throws {
        let original = try real("soft-spot")
        var editor = NoteEditor(song: original, track: 0)
        let outcome = editor.setDynamic(.f, at: at(0, beat: 0), in: bars(0, 7))
        #expect(outcome.changed && outcome.message == nil)
        #expect(marks(editor.song).prefix(2) == ["1 f", "9 mp"])
        // Every note one step louder, melody and thumb; nothing after bar 8.
        for bar in 0..<8 {
            for voice in 0..<2 {
                #expect(
                    levels(editor.song, voice: voice, bar: bar)
                        == levels(original, voice: voice, bar: bar).map {
                            $0.map { $0.map { $0 + 1 } }
                        })
            }
        }
        #expect(editor.undo() != nil && editor.song == original)
    }

    @Test func theKeysMoveEverySelectedNoteOneStep() {
        var editor = NoteEditor(song: small, track: 0)
        #expect(editor.changeLoudness(by: -1, at: at(0, beat: 0), in: bars(0, 0)).changed)
        #expect(levels(editor.song) == [[5, 4], [4], [4], [4]])
        #expect(levels(editor.song, voice: 1) == [[2], [2], [2], [2]])
    }

    @Test func beatsInOneVoiceLeaveTheOtherAlone() {
        var editor = NoteEditor(song: small, track: 0)
        let selection = TabSelection(anchor: at(960, beat: 1), head: at(1920, beat: 2))
        #expect(editor.setDynamic(.ff, at: at(960, beat: 1), in: selection).changed)
        #expect(levels(editor.song) == [[6, 5], [7], [7], [5]])
        #expect(levels(editor.song, voice: 1) == [[3], [3], [3], [3]])
    }

    @Test func onlySelectedStringsChange() {
        var editor = NoteEditor(song: small, track: 0)
        var head = at(0, beat: 0)
        head.string = 3
        let selection = TabSelection(anchor: head, head: head, stringAnchor: 3)
        #expect(editor.changeLoudness(by: 1, at: at(0, beat: 0), in: selection).changed)
        #expect(levels(editor.song)[0] == [6, 6])
    }

    @Test func notesAtTheEndOfTheScaleStayThereAndTheMessageSaysSo() {
        var editor = NoteEditor(song: small, track: 0)
        let outcome = editor.setDynamic(.pp, at: at(0, beat: 0), in: bars(0, 0))
        #expect(levels(editor.song) == [[3, 2], [2], [2], [2]])
        #expect(levels(editor.song, voice: 1) == [[1], [1], [1], [1]])
        #expect(
            outcome.changed
                && outcome.message == "Some notes went only as far as ppp, the softest there is.")
    }

    @Test func choosingTheLetterItHasChangesNothing() throws {
        var editor = NoteEditor(song: try real("soft-spot"), track: 0)
        #expect(!editor.setDynamic(.mf, at: at(0, beat: 0), in: bars(0, 7)).changed)
        var empty = NoteEditor(song: Song.blank(), track: 0)
        let outcome = empty.setDynamic(.f, at: at(0, beat: 0), in: bars(0, 0))
        #expect(!outcome.changed && outcome.message == "There are no notes selected.")
    }

    // MARK: Words and sound

    @Test func theStatusBarNamesTheLoudness() {
        let held = Beat(notes: [note(3, .f, kind: 2)])
        let map = CursorMap(
            song: song([([Beat(notes: [note(3, .mp)]), held, Beat(status: 2)], [])]), track: 0)
        #expect(map.status(at(0, beat: 0)).contains("· Fret 3 · Loudness mp"))
        #expect(!map.status(at(960, beat: 1)).contains("Loudness"))
        #expect(!map.status(at(1920, beat: 2)).contains("Loudness"))
    }

    @Test func playbackFollows() {
        var editor = NoteEditor(song: small, track: 0)
        func velocities() -> [Int] {
            PlaybackEvents(song: editor.song, track: 0).notes.map(\.velocity)
        }
        let before = velocities()
        _ = editor.changeLoudness(by: 1, at: at(0, beat: 0), in: bars(0, 0))
        #expect(before.count == 9 && velocities() == before.map { $0 + 16 })
    }
}
