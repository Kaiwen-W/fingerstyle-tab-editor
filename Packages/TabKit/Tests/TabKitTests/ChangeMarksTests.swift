import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// What changed, marked on the tab (S9.7, design B, 1a): only the changed bars, a box round what
/// is different, and a line for how long a note rings.
@Suite struct ChangeMarksTests {
    private static let softSpot = "gp5-examples/soft-spot.gp5"
    private static let noPunctuation = "gp5-examples/no-punctuation.gp5"

    private func load(_ path: String) throws -> Song { try GP5.read(Array(RepoFiles.data(path))) }

    private func note(_ string: Int, _ fret: Int8) -> Note {
        Note(string: string, value: NoteValue(kind: 1, fret: fret), dynamic: 5)
    }

    private func beat(_ duration: Int8, _ notes: Note...) -> Beat {
        Beat(status: notes.isEmpty ? 2 : nil, duration: duration, notes: notes)
    }

    /// Four 4/4 bars: crotchets on the B string, with a minim and a rest in the bass.
    private var plain: Song {
        var song = Song.blank()
        var next = song.measureHeaders[0]
        (next.numerator, next.denominator, next.beams, next.keyChange) = (nil, nil, [], nil)
        song.measureHeaders += [next, next, next]
        song.tracks[0].measures = (0..<4).map { bar in
            Measure(
                voices: [
                    Voice(beats: [3, 5, 7, 8].map { beat(0, note(2, $0 + Int8(bar))) }),
                    Voice(beats: [beat(-1, note(5, 3)), beat(-1)]),
                ], lineBreak: 0)
        }
        return song
    }

    private struct Marked {
        var layout: TabLayout
        var marks: ChangeMarks
    }

    private func marked(
        _ before: Song, _ after: Song, _ side: ChangeMarks.Side, width: CGFloat = 540
    ) -> Marked {
        let changes = SongChanges(before: before, after: after, track: 0)
        let layout = TabLayout(
            song: side == .before ? before : after, track: 0, width: width,
            style: .standard.forChanges, rhythm: .aboveAndBelow, bars: changes.shownBars(side))
        return Marked(layout: layout, marks: ChangeMarks(changes, on: layout, side: side))
    }

    private func edited(_ song: Song, _ command: String) -> Song {
        AssistantTools.run(
            "edit_song", arguments: "{\"commands\": [\(command)]}", on: song, track: 0
        ).song
    }

    private func bar(_ index: Int, _ layout: TabLayout) throws -> (TabLayout.Line, TabLayout.Bar) {
        let line = try #require(layout.lineIndex(ofBar: index).map { layout.lines[$0] })
        return (line, try #require(line.bars.first { $0.index == index }))
    }

    // MARK: Only some bars

    @Test func onlyTheBarsAskedForAreLaidOutWithTheirOwnNumbers() throws {
        let song = try load(Self.softSpot)
        let whole = TabLayout(song: song, track: 0, width: 540, rhythm: .aboveAndBelow)
        let some = TabLayout(
            song: song, track: 0, width: 540, rhythm: .aboveAndBelow, bars: [1, 2, 3, 16])
        #expect(some.lines.flatMap { $0.bars.map(\.index) } == [1, 2, 3, 16])
        #expect(
            some.lines.flatMap { $0.labels.filter { $0.kind == .barNumber }.map(\.text) }
                == ["2", "3", "4", "17"])
        // Bars that aren't neighbours never stand on one line as if they were.
        #expect(some.lineIndex(ofBar: 16) != some.lineIndex(ofBar: 3))
        #expect(some.lines[0].top == 0)
        for index in [1, 2, 3, 16] {
            let (one, other) = (try bar(index, whole).1, try bar(index, some).1)
            #expect(one.notes.map(\.text) == other.notes.map(\.text))
        }
        // The tuning and capo belong to the start of the song.
        #expect(!some.lines.flatMap(\.marks.texts).contains { $0.kind == .tuning })
        let all = TabLayout(
            song: song, track: 0, width: 540, rhythm: .aboveAndBelow,
            bars: Array(song.measureHeaders.indices))
        #expect(all == whole)
        #expect(TabLayout(song: song, track: 0, width: 540, bars: []).lines.isEmpty)
        #expect(TabLayout(song: song, track: 0, width: 540, bars: [500]).lines.isEmpty)
    }

    // MARK: How long notes ring

    /// The case the whole comparison is for: the tab itself looks the same before and after.
    @Test func ringingOnInSoftSpotIsVisible() throws {
        let before = try load(Self.softSpot)
        let after = edited(before, #"{"op": "ring_on", "from_bar": 2, "to_bar": 6}"#)
        let (old, new) = (marked(before, after, .before), marked(before, after, .after))
        #expect(old.layout == new.layout)
        #expect(old.marks != new.marks)
        #expect(old.layout.lines.flatMap { $0.bars.map(\.index) } == [1, 2, 3, 4, 5])

        #expect(old.marks.boxes.count == 13 && new.marks.boxes.count == 13)
        #expect(new.marks.boxes.allSatisfy { $0.kind == .note && $0.sign == .changed })
        #expect(old.marks.lengths.map(\.kind) == Array(repeating: .rang, count: 13))
        let rang = new.marks.lengths.filter { $0.kind == .rang }
        let added = new.marks.lengths.filter { $0.kind == .added }
        #expect(rang.count == 13 && added.count == 13)
        #expect(rang.map(\.to) == old.marks.lengths.map(\.to))
        for (old, more) in zip(rang, added) {
            #expect(old.y == more.y && old.bar == more.bar && old.to == more.from)
            #expect(more.to - more.from > 6)  // enough to see
        }
        // On its string, from its number, and into no other number and no other bar.
        for length in new.marks.lengths {
            let (line, bar) = try bar(length.bar, new.layout)
            #expect(line.stringYs.contains(length.y))
            #expect(length.from >= bar.left && length.to < bar.right)
            let string = try #require(line.stringYs.firstIndex(of: length.y)) + 1
            for note in bar.notes where note.string == string {
                #expect(note.frame.maxX <= length.from || note.frame.minX >= length.to)
            }
        }
    }

    @Test func aShorterNoteShowsWhatItLost() throws {
        var after = plain
        after.tracks[0].measures[1].voices[1].beats = [
            beat(0, note(5, 3)), beat(0), beat(-1),
        ]
        let marks = marked(plain, after, .after).marks
        try #require(marks.lengths.map(\.kind) == [.rang, .lost])
        #expect(marks.lengths[0].to == marks.lengths[1].from)
        #expect(marked(plain, after, .before).marks.lengths.map(\.kind) == [.rang])
    }

    @Test func aNoteHeldOverTheBarLineRingsOnInTheNextBar() throws {
        var after = plain
        var held = note(5, 3)
        held.value?.kind = 2
        after.tracks[0].measures[0].voices[1].beats[1] = beat(-1, held)
        after.tracks[0].measures[1].voices[1].beats[0] = beat(-1, held)
        after.tracks[0].measures[1].voices[1].beats[1] = beat(-1)
        let shown = marked(plain, after, .after)
        let added = shown.marks.lengths.filter { $0.kind == .added }
        #expect(added.map(\.bar) == [0, 1])
        #expect(added.map(\.isEnd) == [false, true])
        let (_, first) = try bar(0, shown.layout)
        #expect(added.first?.to == first.right)
    }

    // MARK: Every change is marked

    @Test func thumpsOverTheWholeSongAreEachMarked() throws {
        let before = try load(Self.noPunctuation)
        let after = edited(
            before,
            #"{"op": "add_mark", "from_bar": 1, "to_bar": 83, "beats": [2, 4], "mark": "thump"}"#)
        let new = marked(before, after, .after)
        #expect(new.layout.lines.flatMap { $0.bars.map(\.index) } == Array(0..<83))
        #expect(new.marks.boxes.count == 161)
        #expect(new.marks.boxes.allSatisfy { $0.kind == .hit && $0.sign == .added })
        let hits = new.layout.lines.flatMap(\.techniques.hits).filter { $0.kind == .thump }
        for box in new.marks.boxes {
            #expect(hits.contains { box.frame.contains($0.center) })
        }
        #expect(marked(before, after, .before).marks.boxes.isEmpty)
    }

    @Test func eachKindOfChangeHasItsMark() throws {
        typealias Box = ChangeMarks.Box
        func melody(_ change: (inout [Beat]) -> Void) -> Song {
            var song = plain
            change(&song.tracks[0].measures[1].voices[0].beats)
            return song
        }
        /// On the After tab, in bar 2.
        func boxes(_ after: Song) -> [Box] { marked(plain, after, .after).marks.boxes }
        func expect(
            _ after: Song, _ kinds: [(Box.Kind, ChangeMarks.Sign)], _ comment: Comment
        ) {
            let found = boxes(after)
            #expect(found.map(\.kind) == kinds.map(\.0), comment)
            #expect(found.map(\.sign) == kinds.map(\.1), comment)
            #expect(found.allSatisfy { $0.bar == 1 }, comment)
        }
        expect(melody { $0[0].notes[0].value?.fret = 9 }, [(.note, .changed)], "fret")
        expect(melody { $0[0].notes[0].isAccent = true }, [(.note, .changed)], "marks")
        expect(melody { $0[0].notes[0].dynamic = 2 }, [(.note, .changed)], "loudness")
        expect(melody { $0[0].notes.append(note(3, 2)) }, [(.note, .added)], "added")
        expect(melody { $0[0] = beat(0) }, [(.note, .removed)], "removed")
        expect(melody { $0[0].text = "(T)" }, [(.hit, .added)], "hit")
        expect(melody { $0[0].text = "slowly" }, [(.beat, .changed)], "text")
    }

    @Test func aRemovedNoteStaysReadableOnBothSides() throws {
        var after = plain
        after.tracks[0].measures[1].voices[0].beats[2] = beat(0)
        let (old, new) = (marked(plain, after, .before), marked(plain, after, .after))
        #expect(old.marks.boxes.map(\.sign) == [.removed] && old.marks.ghosts.isEmpty)
        try #require(new.marks.ghosts.map(\.text) == ["8"])
        #expect(new.marks.boxes.first?.frame.contains(new.marks.ghosts[0].frame) == true)
    }

    @Test func aChordNameIsMarkedAtItsName() throws {
        var editor = NoteEditor(song: plain, track: 0)
        let place = TabCursor(bar: 1, tick: 0, string: 2, voice: 0, beat: 0)
        #expect(editor.setChordName("Am7", at: place).changed)
        let shown = marked(plain, editor.song, .after)
        let box = try #require(shown.marks.boxes.first)
        #expect(shown.marks.boxes.count == 1 && box.kind == .chord && box.sign == .added)
        let name = try #require(shown.layout.lines.flatMap(\.techniques.chords).first)
        #expect(box.frame.contains(name.frame))
        // There is no name to mark on the other side.
        let old = marked(plain, editor.song, .before)
        #expect(old.marks.boxes.isEmpty)
        // Taken away again, its beat is marked.
        let gone = marked(editor.song, plain, .after)
        #expect(gone.marks.boxes.map(\.kind) == [.beat] && gone.marks.boxes.first?.sign == .removed)
    }

    @Test func aBarWithOnlyASettingChangedIsMarkedAtItsNumber() throws {
        var editor = NoteEditor(song: plain, track: 0)
        let place = TabCursor(bar: 2, tick: 0, string: 2, voice: 0, beat: 0)
        #expect(editor.setSectionName("Verse", at: place).changed)
        let shown = marked(plain, editor.song, .after)
        try #require(shown.marks.boxes.map(\.kind) == [.bar])
        let number = try #require(
            shown.layout.lines.flatMap(\.labels).first { $0.kind == .barNumber && $0.text == "3" })
        #expect(shown.marks.boxes[0].frame.contains(number.frame))
    }

    @Test func addedAndDeletedBarsAreMarkedWhereTheyAre() {
        var editor = NoteEditor(song: plain, track: 0)
        let place = TabCursor(bar: 1, tick: 0, string: 2, voice: 0, beat: 0)
        #expect(editor.insertBar(after: true, at: place).changed)
        let new = marked(plain, editor.song, .after)
        #expect(new.layout.lines.flatMap { $0.bars.map(\.index) } == [2])
        #expect(new.marks.boxes.map(\.kind) == [.bar] && new.marks.boxes.first?.sign == .added)
        #expect(marked(plain, editor.song, .before).layout.lines.isEmpty)
        let gone = marked(editor.song, plain, .before)
        #expect(gone.marks.boxes.map(\.sign) == [.removed])
    }

    /// The marks are told apart by shape and sign, so the key names only those that are there.
    @Test func theKeyNamesWhatIsThere() throws {
        let song = try load(Self.softSpot)
        let ringing = edited(song, #"{"op": "ring_on", "from_bar": 2, "to_bar": 6}"#)
        #expect(marked(song, ringing, .after).marks.key == [.rang, .rings])
        var after = plain
        after.tracks[0].measures[1].voices[0].beats[2] = beat(0)
        after.tracks[0].measures[2].voices[0].beats[2].notes.append(note(3, 2))
        after.tracks[0].measures[2].voices[0].beats[0].notes[0].value?.fret = 9
        #expect(marked(plain, after, .after).marks.key == [.changed, .added, .removed])
    }

    // MARK: Pictures

    /// A bit of everything, in five bars.
    private func mixed() -> (Song, Song) {
        var after = plain
        after.tracks[0].measures[0].voices[1].beats = [beat(-2, note(5, 3))]
        after.tracks[0].measures[1].voices[0].beats[1].notes[0].value?.fret = 11
        after.tracks[0].measures[1].voices[0].beats[3] = beat(0)
        after.tracks[0].measures[1].voices[0].beats[0].notes.append(note(3, 2))
        after.tracks[0].measures[2].voices[0].beats[1].text = "(T)"
        after.tracks[0].measures[2].voices[0].beats[3].text = "(T)"
        after.tracks[0].measures[2].voices[1].beats = [beat(0, note(5, 3)), beat(0), beat(-1)]
        return (plain, after)
    }

    @Test(arguments: [false, true])
    func snapshot(dark: Bool) throws {
        let (before, after) = mixed()
        let shown = marked(before, after, .after, width: 480)
        let image = try #require(
            TabImage.render(
                shown.layout, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground,
                marks: shown.marks, markColors: dark ? .dark : .light))
        try Snapshot.check(image, named: "changes" + (dark ? "-dark" : ""))
    }
}
