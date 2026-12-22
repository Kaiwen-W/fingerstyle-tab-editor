import Foundation
import Testing

@testable import TabKit

/// Selecting, copying, cutting and pasting (S3.9: C, 1a 2a 3a 4a).
@Suite struct ClipboardTests {
    private func softSpot() throws -> Song {
        try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
    }

    /// Soft Spot's first bars replaced by `bars`, each given as (melody beats, thumb beats).
    private func song(_ bars: [([Beat], [Beat])], time: (Int8, Int8) = (4, 4)) throws -> Song {
        var input = try softSpot()
        input.measureHeaders = Array(input.measureHeaders.prefix(bars.count))
        input.measureHeaders[0].numerator = time.0
        input.measureHeaders[0].denominator = time.1
        input.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: $1)], lineBreak: 0)
        }
        return input
    }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret))
    }

    private func beat(
        _ duration: Int8, _ notes: Note..., dotted: Bool = false, tuplet: Int32? = nil
    ) -> Beat {
        Beat(isDotted: dotted, duration: duration, tuplet: tuplet, notes: notes)
    }

    private func rest(_ duration: Int8, dotted: Bool = false, tuplet: Int32? = nil) -> Beat {
        Beat(isDotted: dotted, status: 2, duration: duration, tuplet: tuplet)
    }

    private func melody(_ frets: Int8...) -> [Beat] { frets.map { beat(0, note(1, $0)) } }
    private func bass(_ frets: Int8...) -> [Beat] { frets.map { beat(-1, note(6, $0)) } }

    /// Two bars with both voices, then two more.
    private func fourBars() throws -> Song {
        try song([
            (melody(0, 1, 3, 5), bass(3, 2)), (melody(7, 8, 10, 12), bass(0, 1)),
            (melody(2, 2, 2, 2), bass(5, 5)), (melody(4, 4, 4, 4), bass(6, 6)),
        ])
    }

    private func at(
        _ bar: Int, _ tick: Int, string: Int = 1, voice: Int = 0, beat: Int?
    ) -> TabCursor {
        TabCursor(bar: bar, tick: tick, string: string, voice: voice, beat: beat)
    }

    private func beats(_ song: Song, _ bar: Int, voice: Int = 0) -> [Beat] {
        song.tracks[0].measures[bar].voices[voice].beats
    }

    /// "0 1 3 5"; rests are "-" and held notes "~", with the length before each when asked.
    private func frets(_ song: Song, _ bar: Int, voice: Int = 0, lengths: Bool = false) -> String {
        beats(song, bar, voice: voice).map { beat in
            let text =
                beat.status == 2
                ? "-"
                : beat.notes.map {
                    $0.value?.isTie == true ? "~" : "\($0.value?.fret ?? -1)"
                }.joined(separator: "+")
            return lengths ? "\(beat.ticks):\(text)" : text
        }.joined(separator: " ")
    }

    /// Presses ⇧ with these moves, starting at `cursor`.
    private func select(
        _ song: Song, from cursor: TabCursor, _ moves: SelectionMove...
    ) -> TabSelection {
        let map = CursorMap(song: song, track: 0)
        var selection: TabSelection?
        for move in moves { selection = map.extended(selection, from: cursor, move) }
        return selection ?? TabSelection(anchor: cursor, head: cursor)
    }

    private func wholeBar(_ song: Song, _ bar: Int) -> TabSelection {
        CursorMap(song: song, track: 0).bar(at: at(bar, 0, beat: 0))
    }

    private func clip(_ song: Song, _ selection: TabSelection) throws -> TabClip {
        try #require(NoteEditor(song: song, track: 0).copy(selection).clip)
    }

    // MARK: Selecting (1a)

    @Test func shiftAndAnArrowTakeTheBeatAndTheNextInYourVoice() throws {
        let song = try fourBars()
        let map = CursorMap(song: song, track: 0)
        var selection = map.extended(nil, from: at(0, 1920, beat: 2), .nextBeat)
        #expect(selection.head == at(0, 2880, beat: 3))
        #expect(map.beats(in: selection).map(\.beat) == [2, 3])
        #expect(map.status(selection) == "Bar 1 · 2 beats selected · melody")
        selection = map.extended(selection, from: selection.head, .nextBeat)
        #expect(map.status(selection) == "Bars 1–2 · 3 beats selected · melody")
        #expect(map.beats(in: selection).allSatisfy { $0.voice == 0 })
        #expect(
            map.numbers(in: selection) == [
                SelectedNumber(bar: 0, tick: 1920, string: 1),
                SelectedNumber(bar: 0, tick: 2880, string: 1),
                SelectedNumber(bar: 1, tick: 0, string: 1),
            ])
        #expect(
            map.spans(of: selection) == [
                SelectedSpan(bar: 0, from: 1920, to: nil), SelectedSpan(bar: 1, from: nil, to: 960),
            ])
        // Back again, and past where it started.
        for _ in 0..<3 { selection = map.extended(selection, from: selection.head, .previousBeat) }
        #expect(map.beats(in: selection).map(\.beat) == [1, 2])
        // The thumb's beats are longer: each press takes a whole one.
        let thumb = map.extended(nil, from: at(0, 0, string: 6, voice: 1, beat: 0), .nextBeat)
        #expect(thumb.head.tick == 1920 && map.beats(in: thumb).count == 2)
        #expect(map.status(thumb) == "Bar 1 · 2 beats selected · thumb")
    }

    @Test func wholeBarsTakeBothVoices() throws {
        let song = try fourBars()
        let map = CursorMap(song: song, track: 0)
        let cursor = at(1, 960, beat: 1)
        let one = map.bar(at: cursor)
        #expect(map.status(one) == "Bar 2 selected · both voices")
        #expect(map.beats(in: one).count == 6)
        #expect(map.spans(of: one) == [SelectedSpan(bar: 1, from: nil, to: nil)])
        let two = map.extended(nil, from: cursor, .nextBar)
        #expect(map.status(two) == "Bars 2–3 selected · both voices")
        #expect(map.status(map.extended(two, from: two.head, .nextBar)).hasPrefix("Bars 2–4 "))
        #expect(map.status(map.everything) == "Bars 1–4 selected · both voices")
        // ⇧→ from whole bars goes on beat by beat, in your voice.
        let more = map.extended(one, from: cursor, .nextBeat)
        #expect(map.status(more) == "Bars 2–3 · 5 beats selected · melody")
    }

    @Test func stringsCanBeNarrowed() throws {
        let song = try fourBars()
        let map = CursorMap(song: song, track: 0)
        let cursor = at(0, 0, string: 2, beat: 0)
        var selection = map.extended(nil, from: cursor, .stringUp)
        #expect(map.status(selection) == "Bar 1 · 1 beat selected · melody · high e and B strings")
        #expect(map.numbers(in: selection).count == 1)
        selection = map.extended(nil, from: cursor, .stringDown)
        #expect(map.status(selection).hasSuffix("· B and G strings"))
        #expect(map.numbers(in: selection).isEmpty)
        selection = map.extended(selection, from: selection.head, .stringDown)
        #expect(map.status(selection).hasSuffix("· B to D strings"))
        for _ in 0..<2 { selection = map.extended(selection, from: selection.head, .stringUp) }
        #expect(map.status(selection).hasSuffix("· B string"))
    }

    @Test func aClickOrDragTakesAStretchOfTime() throws {
        let song = try fourBars()
        let map = CursorMap(song: song, track: 0)
        let selection = map.extended(nil, from: at(0, 960, beat: 1), .moment(bar: 1, tick: 960))
        #expect(map.status(selection) == "Bars 1–2 · 5 beats selected · melody")
        #expect(
            map.extended(nil, from: at(1, 960, beat: 1), .move(.songStart)).head
                == at(0, 0, beat: 0))
    }

    // MARK: Pasting beats (2a)

    @Test func pastedBeatsReplaceTheSameLengthOfTime() throws {
        let song = try fourBars()
        let copied = try clip(song, select(song, from: at(1, 0, beat: 0), .nextBeat))
        var editor = NoteEditor(song: song, track: 0)
        let cursor = at(0, 960, beat: 1)
        let outcome = editor.paste(copied, at: cursor)
        #expect(outcome.changed && outcome.message == nil)
        #expect(frets(editor.song, 0) == "0 7 8 5")
        #expect(beats(editor.song, 0, voice: 1) == beats(song, 0, voice: 1))
        #expect(editor.song.tracks[0].measures[1...] == song.tracks[0].measures[1...])
        #expect(outcome.cursor == at(0, 2880, beat: 3))
        #expect(editor.undoName == "Paste")
        // Again carries on, over the bar line.
        _ = editor.paste(copied, at: outcome.cursor)
        #expect(frets(editor.song, 0) == "0 7 8 7" && frets(editor.song, 1) == "8 8 10 12")
        _ = editor.undo()
        #expect(editor.undo() == cursor && editor.song == song)
    }

    @Test func aLongerNoteCutShortLeavesARest() throws {
        var song = try fourBars()
        song.tracks[0].measures[1].voices[0].beats[0] = beat(0, note(5, 7))
        let copied = try clip(
            song, TabSelection(anchor: at(1, 0, beat: 0), head: at(1, 0, beat: 0)))
        var editor = NoteEditor(song: song, track: 0)
        // A crotchet over the thumb's first minim, in the thumb's voice.
        _ = editor.paste(copied, at: at(0, 0, string: 6, voice: 1, beat: 0))
        #expect(frets(editor.song, 0, voice: 1, lengths: true) == "960:7 960:- 1920:2")
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
    }

    @Test func aNoteOverTheBarLineIsHeld() throws {
        let song = try fourBars()
        let copied = try clip(
            song,
            TabSelection(
                anchor: at(0, 0, voice: 1, beat: 0), head: at(0, 0, voice: 1, beat: 0)))
        var editor = NoteEditor(song: song, track: 0)
        let outcome = editor.paste(copied, at: at(0, 2880, beat: 3))
        #expect(frets(editor.song, 0) == "0 1 3 3" && frets(editor.song, 1) == "~ 8 10 12")
        #expect(outcome.cursor == at(1, 960, beat: 1))
        #expect(editor.song.tracks[0].resolvedFrets()[1][0][0] == [3])
    }

    @Test func pastingInAnEmptyVoiceFillsTheBarWithRests() throws {
        let song = try song([(melody(0, 1, 3, 5), []), (melody(7, 8, 10, 12), [])])
        let copied = try clip(song, select(song, from: at(1, 0, beat: 0), .nextBeat))
        var editor = NoteEditor(song: song, track: 0)
        // The other voice plays the same string there: that is said, and nothing changes.
        let refused = editor.paste(copied, at: at(0, 960, voice: 1, beat: nil))
        #expect(!refused.changed && editor.song == song)
        #expect(
            refused.message
                == "Bar 1: voice 1 already has a note on the high e string where one would go.")
        var other = song
        other.tracks[0].measures[0].voices[0].beats = [rest(-2)]
        editor = NoteEditor(song: other, track: 0)
        #expect(editor.paste(copied, at: at(0, 960, voice: 1, beat: nil)).changed)
        #expect(
            frets(editor.song, 0, voice: 1, lengths: true) == "960:- 960:7 960:8 960:-")
    }

    @Test func pastingPastTheEndAddsBars() throws {
        let song = try fourBars()
        let copied = try clip(song, select(song, from: at(0, 0, beat: 0), .nextBeat, .nextBeat))
        var editor = NoteEditor(song: song, track: 0)
        let outcome = editor.paste(copied, at: at(3, 2880, beat: 3))
        #expect(editor.song.measureHeaders.count == 5)
        #expect(outcome.message == "Added bar 5 to make room. ⌘Z takes it out.")
        #expect(frets(editor.song, 3) == "4 4 4 0")
        #expect(frets(editor.song, 4, lengths: true) == "960:1 960:3 1920:-")
        #expect(outcome.cursor == at(4, 1920, beat: 2))
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
        #expect(editor.undo() != nil && editor.song == song)
    }

    @Test func everythingOnANoteAndBeatComesAlongButNotTheTempo() throws {
        var song = try fourBars()
        var full = beat(0, note(1, 9))
        full.text = "slowly"
        full.effects = BeatEffects(stroke: Stroke(down: 0, up: 2))
        full.notes[0].effects = NoteEffects(flags1: 0x02, slide: 0x02)
        full.notes[0].fingering = Fingering(left: 1, right: 2)
        full.notes[0].dynamic = 7
        song.tracks[0].measures[1].voices[0].beats[0] = full
        let change = try #require(
            softSpot().tracks[0].measures.lazy.flatMap(\.voices).flatMap(\.beats)
                .compactMap(\.mixTableChange).first)
        song.tracks[0].measures[1].voices[0].beats[0].mixTableChange = change
        var tempo = change
        tempo.tempo = 99
        song.tracks[0].measures[0].voices[0].beats[1].mixTableChange = tempo
        let selection = TabSelection(anchor: at(1, 0, beat: 0), head: at(1, 0, beat: 0))
        let copied = try clip(song, selection)
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.paste(copied, at: at(0, 960, beat: 1))
        // What was set on that moment of the song stays there.
        full.mixTableChange = tempo
        #expect(beats(editor.song, 0)[1] == full)
        // Cutting leaves it too.
        _ = editor.cut(
            TabSelection(anchor: at(0, 960, beat: 1), head: at(0, 960, beat: 1)),
            at: at(0, 960, beat: 1))
        var left = rest(0)
        left.mixTableChange = tempo
        #expect(beats(editor.song, 0)[1] == left)
    }

    @Test func heldNotesAreNeverLeftHangingOn() throws {
        // 5 rings on through three beats and into the next bar.
        let held = note(1, 0, kind: 2)
        let song = try song([
            ([beat(0, note(1, 5)), beat(0, held), beat(0, held), beat(0, note(2, 1))], []),
            ([beat(0, held), beat(0, note(1, 3)), beat(-1, note(1, 2))], []),
        ])
        // Copied without its start: played.
        let copied = try clip(song, select(song, from: at(0, 960, beat: 1), .nextBeat))
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.paste(copied, at: at(1, 960, beat: 1))
        #expect(frets(editor.song, 1) == "~ 5 ~ -")
        #expect(editor.song.tracks[0].resolvedFrets()[1][0][0] == [5])
        // Pasted over its start: what rings on after is played, at its own fret.
        let two = try clip(
            song, TabSelection(anchor: at(1, 960, beat: 1), head: at(1, 960, beat: 1)))
        editor = NoteEditor(song: song, track: 0)
        _ = editor.paste(two, at: at(0, 960, beat: 1))
        #expect(frets(editor.song, 0) == "5 3 5 1" && frets(editor.song, 1) == "~ 3 2")
    }

    @Test func tripletsAndSeptupletsKeepBarsExact() throws {
        let sevens = (0..<7).map { beat(2, note(1, Int8($0)), tuplet: 7) }
        let threes = (0..<3).map { beat(1, note(1, Int8($0)), tuplet: 3) }
        let song = try song([
            (sevens + threes + [beat(-1, note(1, 9))], []), (melody(2, 2, 2, 2), []),
        ])
        let copied = try clip(
            song, TabSelection(anchor: at(0, 0, beat: 0), head: at(0, 1599, beat: 9)))
        var editor = NoteEditor(song: song, track: 0)
        let outcome = editor.paste(copied, at: at(1, 960, beat: 1))
        #expect(outcome.changed)
        #expect(frets(editor.song, 1) == "2 0 1 2 3 4 5 6 0 1 2 2")
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
        // Three triplet quavers after a crotchet don't line up with the bar line: refused.
        let one = try clip(song, TabSelection(anchor: at(0, 0, beat: 0), head: at(0, 0, beat: 0)))
        #expect(!editor.paste(one, at: at(1, 0, beat: 0)).changed)
        #expect(outcome.song == editor.song)
    }

    // MARK: Some strings only

    @Test func notesOnSomeStringsAreAddedToTheBeatsThere() throws {
        let chord = beat(0, note(1, 0), note(2, 1), note(3, 2))
        let song = try song([
            ([chord, chord, rest(-1)], bass(3, 2)), (melody(7, 8, 10, 12), bass(0, 1)),
            ([rest(-2)], []),
        ])
        let selection = select(song, from: at(0, 0, string: 2, beat: 0), .stringDown, .nextBeat)
        let copied = try clip(song, selection)
        var editor = NoteEditor(song: song, track: 0)
        let outcome = editor.paste(copied, at: at(1, 960, beat: 1))
        #expect(frets(editor.song, 1) == "7 8+1+2 10+1+2 12")
        #expect(outcome.cursor == at(1, 2880, beat: 3))
        // Over nothing but rests they bring their own rhythm.
        editor = NoteEditor(song: song, track: 0)
        _ = editor.paste(copied, at: at(2, 0, beat: 0))
        #expect(frets(editor.song, 2, lengths: true) == "960:1+2 960:1+2 1920:-")
        // Beats that start at other times can't take them.
        let refused = editor.paste(copied, at: at(1, 0, string: 6, voice: 1, beat: 0))
        #expect(!refused.changed)
        #expect(
            refused.message
                == "The beats here start at other times than the copied ones. Nothing was pasted.")
        // Cutting takes only those notes.
        editor = NoteEditor(song: song, track: 0)
        _ = editor.cut(selection, at: at(0, 960, beat: 1))
        #expect(frets(editor.song, 0) == "0 0 -")
    }

    // MARK: Whole bars (3a)

    @Test func pastedBarsGoInBeforeTheCursorsBar() throws {
        let song = try fourBars()
        let copied = try clip(song, wholeBar(song, 1))
        var editor = NoteEditor(song: song, track: 0)
        let outcome = editor.paste(copied, at: at(3, 960, beat: 1))
        let measures = editor.song.tracks[0].measures
        try #require(measures.count == 5 && editor.song.measureHeaders.count == 5)
        #expect(measures[3].voices == song.tracks[0].measures[1].voices)
        #expect(measures[4] == song.tracks[0].measures[3])
        #expect(outcome.cursor == at(4, 0, beat: 0))
        #expect(outcome.message == "Pasted bar 4. ⌘Z takes it out.")
        #expect(editor.undo() == at(3, 960, beat: 1) && editor.song == song)
    }

    @Test func pastedBarsKeepTheirTimeSignatureAndSoDoTheBarsAfterThem() throws {
        var song = try fourBars()
        song.measureHeaders[2].numerator = 3
        song.measureHeaders[2].denominator = 4
        song.measureHeaders[2].beams = [2, 2, 2, 0]
        song.measureHeaders[2].marker = Marker(
            title: "Chorus", color: Color(red: 0, green: 0, blue: 0))
        for bar in 2...3 {
            song.tracks[0].measures[bar].voices = [Voice(beats: melody(1, 2, 3)), Voice(beats: [])]
        }
        var editor = NoteEditor(song: song, track: 0)
        _ = editor.paste(try clip(song, wholeBar(song, 3)), at: at(1, 0, beat: 0))
        let signatures = editor.song.measureHeaders.indices.map {
            editor.song.timeSignature(ofBar: $0).numerator
        }
        #expect(signatures == [4, 3, 4, 3, 3])
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
        // A section's name stays with its own bar.
        editor = NoteEditor(song: song, track: 0)
        _ = editor.paste(try clip(song, wholeBar(song, 2)), at: at(0, 0, beat: 0))
        #expect(
            editor.song.measureHeaders.map { $0.marker?.title } == [
                nil, "Intro", nil, "Chorus", nil,
            ])
        #expect(editor.song.timeSignature(ofBar: 0).numerator == 3)
        #expect(editor.song.timeSignature(ofBar: 1).numerator == 4)
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
    }

    @Test func cuttingBarsRemovesThemAndDeletingEmptiesThem() throws {
        let song = try fourBars()
        let bars = select(song, from: at(1, 0, beat: 0), .nextBar)
        var editor = NoteEditor(song: song, track: 0)
        let (outcome, clip) = editor.cut(bars, at: at(2, 0, beat: 0))
        #expect(editor.song.measureHeaders.count == 2)
        #expect(frets(editor.song, 0) == "0 1 3 5" && frets(editor.song, 1) == "4 4 4 4")
        #expect(outcome.cursor == at(1, 0, beat: 0) && editor.undoName == "Cut")
        #expect(outcome.message == "Cut bars 2–3. ⌘Z brings them back.")
        // What isn't copied is said.
        var marked = song
        marked.measureHeaders[2].marker = Marker(
            title: "Verse", color: Color(red: 0, green: 0, blue: 0))
        editor = NoteEditor(song: marked, track: 0)
        #expect(
            editor.cut(bars, at: at(2, 0, beat: 0)).outcome.message
                == "Cut bars 2–3. ⌘Z brings them back. "
                + "Their section names, repeats, key and tempo changes are not copied.")
        editor = NoteEditor(song: song, track: 0)
        _ = editor.cut(bars, at: at(2, 0, beat: 0))
        _ = editor.paste(clip, at: outcome.cursor)
        #expect(
            editor.song.tracks[0].measures.map(\.voices) == song.tracks[0].measures.map(\.voices))
        editor = NoteEditor(song: song, track: 0)
        let deleted = editor.delete(bars, at: at(2, 0, beat: 0))
        #expect(deleted.changed && editor.undoName == "Delete")
        #expect(editor.song.measureHeaders == song.measureHeaders)
        #expect(beats(editor.song, 1) == [rest(-2)] && beats(editor.song, 1, voice: 1).isEmpty)
        #expect(frets(editor.song, 3) == "4 4 4 4")
        // The whole song: one empty bar is left.
        editor = NoteEditor(song: song, track: 0)
        _ = editor.cut(CursorMap(song: song, track: 0).everything, at: at(0, 0, beat: 0))
        #expect(editor.song.measureHeaders.count == 1 && beats(editor.song, 0) == [rest(-2)])
        #expect(editor.undo() != nil && editor.song == song)
    }

    @Test func otherTracksGetEmptyBarsAndSayingSo() throws {
        let song = try GP5.read(Array(RepoFiles.data("Fixtures/generated/structure.gp5")))
        var editor = NoteEditor(song: song, track: 0)
        let copied = try clip(song, wholeBar(song, 0))
        let outcome = editor.paste(copied, at: at(1, 0, beat: 0))
        #expect(outcome.message == "Pasted bar 2 (empty in the other tracks). ⌘Z takes it out.")
        #expect(editor.song.tracks[1].measures[1].voices[0].beats == [rest(-2)])
        #expect(editor.song.tracks[1].measures[2...] == song.tracks[1].measures[1...])
        let cut = editor.cut(wholeBar(editor.song, 1), at: at(1, 0, beat: 0)).outcome
        #expect(cut.message == "Cut bar 2 in every track. ⌘Z brings it back.")
        #expect(editor.song.tracks.map(\.measures) == song.tracks.map(\.measures))
    }

    // MARK: Cutting beats (4a)

    @Test func cutBeatsLeaveRests() throws {
        let song = try fourBars()
        let selection = select(song, from: at(0, 960, beat: 1), .nextBeat)
        var editor = NoteEditor(song: song, track: 0)
        let (outcome, clip) = editor.cut(selection, at: at(0, 1920, beat: 2))
        #expect(frets(editor.song, 0) == "0 - - 5")
        #expect(beats(editor.song, 0, voice: 1) == beats(song, 0, voice: 1))
        #expect(outcome.cursor == at(0, 960, beat: 1) && outcome.changed)
        _ = editor.paste(clip, at: outcome.cursor)
        #expect(editor.song == song)
        editor = NoteEditor(song: song, track: 0)
        _ = editor.delete(selection, at: at(0, 1920, beat: 2))
        #expect(frets(editor.song, 0) == "0 - - 5")
        // What rang on from a cut note goes with it.
        let ringing = try self.song([
            ([beat(-1, note(1, 5)), beat(-1, note(1, 0, kind: 2))], [])
        ])
        editor = NoteEditor(song: ringing, track: 0)
        let first = at(0, 0, beat: 0)
        _ = editor.cut(TabSelection(anchor: first, head: first), at: first)
        #expect(frets(editor.song, 0) == "- -")
    }

    @Test func nothingToCopyOrPasteIsSaid() throws {
        let song = try fourBars()
        var editor = NoteEditor(song: song, track: 0)
        let cursor = at(0, 0, beat: 0)
        let hint = "Nothing is selected. Hold ⇧ and press an arrow, or press ⌘B for the bar."
        #expect(editor.copy(nil).message == hint && editor.copy(nil).clip == nil)
        #expect(editor.cut(nil, at: cursor).outcome.message == hint)
        #expect(
            editor.paste(nil, at: cursor).message
                == "There is nothing to paste. Copy something first.")
        let empty = select(song, from: at(0, 0, string: 3, beat: 0), .stringDown)
        #expect(editor.copy(empty).message == "There are no notes on these strings here.")
        #expect(editor.song == song && editor.undoName == nil)
        #expect(
            editor.copy(select(song, from: cursor, .nextBeat)).message == "Copied 2 beats.")
        #expect(editor.copy(wholeBar(song, 1)).message == "Copied bar 2.")
    }

    // MARK: Between songs

    @Test func anotherSongKeepsTheFretsWhateverItsTuning() throws {
        let song = try fourBars()
        var source = song
        source.tracks[0].measures[0].voices[1].beats[0].notes[0].effects = NoteEffects(
            harmonic: .artificial(fretsAbove: 12, playedPitch: 40 + 3))
        let thumb = at(0, 0, string: 6, voice: 1, beat: 0)
        let copied = try clip(source, TabSelection(anchor: thumb, head: thumb))
        var other = NoteEditor(song: song, track: 0)
        _ = other.setTuning([38, 45, 50, 55, 59, 64], at: thumb)
        _ = other.paste(copied, at: thumb)
        #expect(frets(other.song, 0, voice: 1) == "3 2")
        // Still touched 12 frets above.
        #expect(other.techniques(at: thumb)?.harmonicFretsAbove == 12)
        var small = song
        small.tracks[0].fretCount = 5
        small.tracks[0].measures[1] = small.tracks[0].measures[0]
        small.tracks[0].measures[2] = small.tracks[0].measures[0]
        small.tracks[0].measures[3] = small.tracks[0].measures[0]
        var refusing = NoteEditor(song: small, track: 0)
        let high = try clip(song, select(song, from: at(1, 0, beat: 0), .nextBeat))
        #expect(
            refusing.paste(high, at: at(0, 0, beat: 0)).message
                == "Fret 8 is above this guitar's highest fret (5). Nothing was pasted.")
    }

    // MARK: The real songs

    /// Every bar copied and pasted before itself is the same bar; every line survives saving.
    @Test(arguments: ["soft-spot", "no-punctuation"])
    func realSongsSurviveCopyAndPaste(_ name: String) throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/\(name).gp5")))
        let count = song.measureHeaders.count
        let problems = BarCheck(song: song, track: 0).problems.count
        #expect(problems == 0)
        var editor = NoteEditor(song: song, track: 0)
        let map = CursorMap(song: song, track: 0)
        let old = song.tracks[0].resolvedFrets()
        for bar in stride(from: 0, to: count, by: 7) {
            let copied = try clip(song, map.bar(at: at(bar, 0, beat: 0)))
            #expect(editor.paste(copied, at: at(bar, 0, beat: 0)).changed)
            let new = editor.song.tracks[0].resolvedFrets()
            #expect(new[bar] == old[bar] && Array(new[(bar + 1)...]) == Array(old[bar...]))
            #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
            #expect(try GP5.read(try GP5.write(editor.song)) == editor.song)
            _ = editor.undo()
        }
        #expect(editor.song == song)
        // The melody of bars 9–10 over bars 20–21: the thumb keeps its own.
        let first = map.moved(map.start, .firstMoment(ofBar: 8))
        var selection = map.extended(nil, from: first, .move(.lastMoment(ofBar: 9)))
        selection.anchor = first
        let copied = try clip(song, selection)
        let outcome = editor.paste(copied, at: at(19, 0, beat: 0))
        if outcome.changed {
            #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
            #expect(
                editor.song.tracks[0].measures.map { $0.voices[1] }
                    == song.tracks[0].measures.map { $0.voices[1] })
        } else {
            #expect(outcome.message?.contains("already has a note") == true)
        }
        // Written for scripts/compare.sh and MuseScore.
        _ = editor.paste(try clip(song, map.bar(at: first)), at: at(4, 0, beat: 0))
        _ = editor.cut(map.bar(at: at(2, 0, beat: 0)), at: at(2, 0, beat: 0))
        _ = editor.delete(map.bar(at: at(3, 0, beat: 0)), at: at(3, 0, beat: 0))
        #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
        let folder = RepoFiles.root.appendingPathComponent("out/s39")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(try GP5.write(editor.song))
            .write(to: folder.appendingPathComponent("written-\(name).gp5"))
    }

    /// Stretches from all over a real song pasted all over it: only the time they cover changes,
    /// in one voice; every bar still adds up; ⌘Z puts everything back.
    @Test(arguments: ["soft-spot", "no-punctuation"], [0, 1])
    func pastingAnywhereChangesNothingElse(_ name: String, voice: Int) throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/\(name).gp5")))
        let map = CursorMap(song: song, track: 0)
        let places = song.tracks[0].measures.indices.flatMap { bar in
            map.moments(inBar: bar).map {
                at(bar, $0, voice: voice, beat: nil)
            }
        }.map { map.moved($0, .voice(voice)) }.filter { $0.beat != nil }
        let old = song.tracks[0].resolvedFrets()
        var editor = NoteEditor(song: song, track: 0)
        var seed = 7
        func random(_ count: Int) -> Int {
            seed = (seed * 1_103_515_245 + 12345) % 2_147_483_648
            return (seed >> 8) % count
        }
        var pasted = 0
        for _ in 0..<60 {
            let from = random(places.count)
            let to = min(places.count - 1, from + random(12))
            let copied = try clip(song, TabSelection(anchor: places[from], head: places[to]))
            let start = places[random(places.count)]
            let outcome = editor.paste(copied, at: start)
            guard outcome.changed else {
                #expect(outcome.message != nil || outcome.song == song)
                #expect(editor.song == song)
                continue
            }
            pasted += 1
            let new = editor.song.tracks[0]
            #expect(BarCheck(song: editor.song, track: 0).problems.isEmpty)
            let frets = new.resolvedFrets()
            for bar in song.tracks[0].measures.indices {
                #expect(
                    new.measures[bar].voices[1 - voice]
                        == song.tracks[0].measures[bar].voices[1 - voice])
                if bar < start.bar || bar > max(outcome.cursor.bar, start.bar) {
                    #expect(frets[bar][voice] == old[bar][voice])
                }
            }
            #expect(editor.undo() == start && editor.song == song)
        }
        #expect(pasted > 20)
    }
}
