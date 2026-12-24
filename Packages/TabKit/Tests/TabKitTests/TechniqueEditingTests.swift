import Foundation
import TabRender
import Testing

@testable import TabKit

/// Putting techniques on the note at the cursor and taking them off (S3.7, choices 1a 2a 3b 4a).
@Suite struct TechniqueEditingTests {
    /// A new song (standard tuning) whose bars are `bars`, melody only.
    private func song(_ bars: [Beat]...) -> Song {
        var song = Song.blank()
        song.measureHeaders = bars.map { _ in song.measureHeaders[0] }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: [])], lineBreak: 0)
        }
        return song
    }

    private func note(_ fret: Int8, string: Int = 2, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: 6)
    }

    private func beat(_ notes: Note...) -> Beat { Beat(notes: notes) }
    private let rest = Beat(status: 2)

    /// 3 5 7 5 on the B string.
    private var tune: Song { song([3, 5, 7, 5].map { beat(note($0)) }) }

    private func at(_ beat: Int, string: Int = 2, bar: Int = 0) -> TabCursor {
        TabCursor(bar: bar, tick: beat * 960, string: string, voice: 0, beat: beat)
    }

    private func editor(_ song: Song) -> NoteEditor { NoteEditor(song: song, track: 0) }

    private func theNote(
        _ editor: NoteEditor, _ beat: Int, string: Int = 2, bar: Int = 0
    ) throws -> Note {
        let beats = editor.song.tracks[0].measures[bar].voices[0].beats
        try #require(beats.indices.contains(beat))
        return try #require(beats[beat].notes.first { $0.string == string })
    }

    private func on(_ editor: NoteEditor, _ beat: Int) -> Set<Technique> {
        editor.techniques(at: at(beat))?.on ?? []
    }

    // MARK: Every technique

    /// On, off, undo and redo, one step each. (Bend takes several presses to go off, and a grace
    /// note needs a fret: both have tests of their own.)
    @Test(arguments: Technique.allCases.filter { ![.bend, .grace].contains($0) })
    func eachTogglesOnAndOffAndIsUndoable(_ technique: Technique) throws {
        // A tie takes the fret of the note it holds, so that both have the same one.
        let original = technique == .tie ? song([5, 5, 7, 5].map { beat(note($0)) }) : tune
        var editor = editor(original)
        let outcome = editor.toggle(technique, at: at(1))
        #expect(outcome.changed && outcome.message == nil && outcome.cursor == at(1))
        #expect(on(editor, 1) == [technique])
        let with = editor.song
        #expect(with != original)
        #expect(try GP5.read(GP5.write(with)) == with)
        #expect(editor.undoName == technique.title)
        #expect(editor.undo() == at(1))
        #expect(editor.song == original && editor.undoName == nil)
        #expect(editor.redo() == at(1))
        #expect(editor.song == with)
        #expect(editor.toggle(technique, at: at(1)).changed)
        #expect(editor.song == original)
        #expect(on(editor, 1) == [])
    }

    @Test func eachIsStoredWhereOtherAppsLookForIt() throws {
        func toggled(_ technique: Technique) throws -> (Note, Beat) {
            var editor = editor(tune)
            _ = editor.toggle(technique, at: at(1))
            return (try theNote(editor, 1), editor.song.tracks[0].measures[0].voices[0].beats[1])
        }
        #expect(try toggled(.hammer).0.effects?.isHammer == true)
        for (technique, bits) in [
            (Technique.shiftSlide, UInt8(0x01)), (.legatoSlide, 0x02), (.slideOutDown, 0x04),
            (.slideOutUp, 0x08), (.slideInFromBelow, 0x10), (.slideInFromAbove, 0x20),
        ] {
            #expect(try toggled(technique).0.effects?.slide == bits)
        }
        #expect(try toggled(.vibrato).0.effects?.isVibrato == true)
        let wide = try toggled(.wideVibrato)
        #expect(wide.1.effects?.isVibrato == true && wide.0.effects == nil)
        #expect(try toggled(.dead).0.value == NoteValue(kind: 3, fret: 5))
        #expect(try toggled(.tie).0.value == NoteValue(kind: 2, fret: 3))
        #expect(try toggled(.ghost).0.isGhost)
        #expect(try toggled(.accent).0.isAccent)
        #expect(try toggled(.heavyAccent).0.isHeavyAccent)
        #expect(try toggled(.staccato).0.effects?.isStaccato == true)
        #expect(try toggled(.naturalHarmonic).0.effects?.harmonic == .natural)
    }

    @Test func otherThingsOnTheNoteStay() throws {
        var full = tune
        full.tracks[0].measures[0].voices[0].beats[1].notes[0].effects = NoteEffects(
            flags1: 0x08, flags2: 0x02, trill: Trill(fret: 7, period: 2))
        full.tracks[0].measures[0].voices[0].beats[1].effects = BeatEffects(slap: 1)
        // Those of the whole beat, two of which are on this note: `RightHandEditingTests`.
        for technique in Technique.allCases
        where technique != .grace && technique != .tie && !technique.isForWholeBeat {
            var editor = editor(full)
            _ = editor.toggle(technique, at: at(1))
            #expect(editor.song != full)
            let effects = try theNote(editor, 1).effects
            #expect(effects?.isLetRing == true && effects?.isPalmMute == true)
            #expect(effects?.trill == Trill(fret: 7, period: 2))
            #expect(editor.song.tracks[0].measures[0].voices[0].beats[1].effects?.slap == 1)
        }
    }

    // MARK: What replaces what

    @Test func techniquesThatCannotGoTogetherReplaceEachOther() throws {
        for (first, second) in [
            (Technique.vibrato, Technique.wideVibrato), (.wideVibrato, .vibrato),
            (.accent, .heavyAccent), (.heavyAccent, .accent), (.legatoSlide, .shiftSlide),
            (.shiftSlide, .legatoSlide), (.naturalHarmonic, .artificialHarmonic),
            (.artificialHarmonic, .tappedHarmonic), (.tappedHarmonic, .naturalHarmonic),
            (.naturalHarmonic, .dead), (.bend, .dead), (.vibrato, .dead), (.wideVibrato, .dead),
            (.dead, .naturalHarmonic), (.dead, .bend), (.dead, .vibrato), (.dead, .wideVibrato),
        ] {
            var editor = editor(tune)
            _ = editor.toggle(first, at: at(1))
            _ = editor.toggle(second, at: at(1))
            #expect(on(editor, 1) == [second], "\(first) then \(second)")
            // Still one step each.
            _ = editor.undo()
            #expect(on(editor, 1) == [first])
        }
    }

    @Test func othersAddUp() throws {
        var editor = editor(tune)
        let all: [Technique] = [
            .hammer, .slideInFromBelow, .bend, .vibrato, .ghost, .accent, .staccato,
            .naturalHarmonic,
        ]
        for technique in all { _ = editor.toggle(technique, at: at(1)) }
        #expect(on(editor, 1) == Set(all))
    }

    /// Wide vibrato is stored for the whole beat, so one muted note of a chord leaves it on.
    @Test func aDeadNoteInAChordLeavesTheBeatsWideVibrato() throws {
        var editor = editor(song([beat(note(3, string: 1), note(5)), rest, rest, rest]))
        _ = editor.toggle(.wideVibrato, at: at(0))
        _ = editor.toggle(.dead, at: at(0))
        #expect(on(editor, 0) == [.dead])
        #expect(editor.techniques(at: at(0, string: 1))?.on == [.wideVibrato])
        _ = editor.toggle(.dead, at: at(0, string: 1))
        #expect(editor.song.tracks[0].measures[0].voices[0].beats[0].effects == nil)
    }

    // MARK: Nothing to put it on, or to join to

    @Test func withoutANoteNothingChanges() throws {
        let original = song([beat(note(5)), rest, beat(note(5, string: 1))], [])
        for cursor in [at(1), at(2), at(0, string: 1), at(0, bar: 1)] {
            for technique in Technique.allCases where technique != .tie {
                var editor = editor(original)
                let outcome = editor.toggle(technique, at: cursor)
                #expect(!outcome.changed && outcome.message == "There is no note here.")
                #expect(editor.refusal(of: technique, at: cursor) == "There is no note here.")
                #expect(editor.song == original && editor.undoName == nil)
            }
        }
        #expect(editor(original).techniques(at: at(1)) == nil)
    }

    @Test func joiningNeedsANoteAfterOnTheSameString() throws {
        let message = "There is no note after this one on this string to join to."
        let cases: [(Song, String)] = [
            (song([beat(note(5))]), message),
            (song([beat(note(5)), beat(note(7, string: 1))]), message),
            (song([beat(note(5)), rest, beat(note(7))]), message),
            (song([beat(note(5))], [Beat(notes: [note(1, string: 1)])], [beat(note(7))]), message),
            (
                song([beat(note(5)), beat(note(5, kind: 2)), beat(note(7))]),
                "This note is held into the next beat, so it can’t join to another note."
            ),
        ]
        for (song, message) in cases {
            for technique in [Technique.hammer, .legatoSlide, .shiftSlide] {
                var editor = editor(song)
                let outcome = editor.toggle(technique, at: at(0))
                #expect(!outcome.changed && outcome.message == message)
            }
        }
        // Over a bar line, and past a beat on another string.
        var next = editor(song([beat(note(5))], [beat(note(7))]))
        #expect(next.toggle(.hammer, at: at(0)).changed)
        next = editor(song([beat(note(5)), beat(note(1, string: 1)), beat(note(7))]))
        #expect(next.toggle(.hammer, at: at(0)).changed)
    }

    /// One whose next note has gone can still be taken off.
    @Test func aJoinToNothingCanBeTakenOff() throws {
        var editor = editor(tune)
        _ = editor.toggle(.hammer, at: at(1))
        _ = editor.deleteNote(at: at(2))
        #expect(on(editor, 1) == [.hammer])
        #expect(editor.toggle(.hammer, at: at(1)).changed)
        #expect(on(editor, 1) == [])
    }

    /// Every join in the user's songs follows these rules: taken off, each can be put back, and the
    /// song is then exactly as it was. (Those of the whole beat: `RightHandEditingTests`.)
    @Test(arguments: RepoFiles.realExamples)
    func everyTechniqueInTheRealSongsCanBePutBack(_ path: String) throws {
        let original = try GP5.read(Array(RepoFiles.data(path)))
        var editor = editor(original)
        var count = 0
        for (bar, measure) in original.tracks[0].measures.enumerated() {
            for (voice, beats) in measure.voices.map(\.beats).enumerated() {
                var tick = 0
                for (index, beat) in beats.enumerated() {
                    defer { tick += beat.ticks }
                    for note in beat.notes {
                        let cursor = TabCursor(
                            bar: bar, tick: tick, string: note.string, voice: voice, beat: index)
                        for technique in editor.techniques(at: cursor)?.on ?? []
                        where !technique.isForWholeBeat {
                            count += 1
                            #expect(editor.toggle(technique, at: cursor).changed)
                            #expect(editor.song != original)
                            #expect(editor.toggle(technique, at: cursor).changed)
                            if editor.song != original {
                                Issue.record("\(technique) at bar \(bar + 1), tick \(tick)")
                                return
                            }
                        }
                    }
                }
            }
        }
        #expect(count > 100)
    }

    // MARK: Ties

    @Test func aTieOnAnEmptyStringHoldsTheNoteBefore() throws {
        var editor = editor(song([beat(note(5)), beat(note(0, string: 1)), rest, beat(note(1))]))
        #expect(editor.toggle(.tie, at: at(1)).changed)
        let held = try theNote(editor, 1)
        #expect(held == note(5, kind: 2))
        #expect(try theNote(editor, 1, string: 1) == note(0, string: 1))
        // On a rest: a held note as long as the rest, holding the held one.
        #expect(editor.toggle(.tie, at: at(2)).changed)
        let beats = editor.song.tracks[0].measures[0].voices[0].beats
        #expect(beats[2] == beat(note(5, kind: 2)))
        // Taking it off plays the note again.
        #expect(editor.toggle(.tie, at: at(2)).changed)
        #expect(try theNote(editor, 2) == note(5))
    }

    @Test func aTieInAFreePlaceAddsAHeldNote() throws {
        var editor = editor(song([beat(note(5)), beat(note(7))]))
        let outcome = editor.toggle(
            .tie, at: TabCursor(bar: 0, tick: 1920, string: 2, voice: 0, beat: nil))
        #expect(outcome.changed && outcome.cursor == at(2))
        #expect(try theNote(editor, 2) == note(7, kind: 2))
    }

    /// Techniques aren't drawn on a held note, so none may be left hidden on it.
    @Test func aNoteThatBecomesHeldLosesItsOwnTechniquesAndTheJoinToIt() throws {
        var editor = editor(tune)
        _ = editor.toggle(.hammer, at: at(0))
        for technique in [Technique.hammer, .accent, .vibrato, .staccato, .naturalHarmonic] {
            _ = editor.toggle(technique, at: at(1))
        }
        #expect(editor.toggle(.tie, at: at(1)).changed)
        #expect(on(editor, 1) == [.tie])
        #expect(on(editor, 0) == [])
        #expect(editor.undo() != nil)
        #expect(on(editor, 1).count == 5 && on(editor, 0) == [.hammer])
    }

    @Test func aTieNeedsAPlayedNoteJustBefore() throws {
        let message = "There is no note just before this one on this string to hold."
        for (song, cursor) in [
            (tune, at(0)), (tune, at(1, string: 1)),
            (song([beat(note(5)), rest, beat(note(5))]), at(2)),
        ] {
            var editor = editor(song)
            let outcome = editor.toggle(.tie, at: cursor)
            #expect(!outcome.changed && outcome.message == message)
        }
        var dead = editor(song([beat(note(5, kind: 3)), beat(note(5))]))
        #expect(dead.toggle(.tie, at: at(1)).message == "A dead note can’t be held.")
        var held = editor(song([beat(note(5)), beat(note(5, kind: 2))]))
        #expect(held.toggle(.dead, at: at(0)).message == "This note is held. A dead note can’t be.")
        // Over a bar line; the notes that go on holding it take its fret.
        var across = editor(song([beat(note(5))], [beat(note(7)), beat(note(7, kind: 2))]))
        #expect(across.toggle(.tie, at: at(0, bar: 1)).changed)
        #expect(across.song.tracks[0].resolvedFrets()[1][0] == [[5], [5]])
        #expect(try theNote(across, 1, bar: 1).value?.fret == 5)
    }

    @Test func aHeldNoteTakesNoOtherTechnique() throws {
        let original = song([beat(note(5)), beat(note(5, kind: 2)), beat(note(7))])
        for technique in Technique.allCases where technique != .tie {
            var editor = editor(original)
            let outcome = editor.toggle(technique, at: at(1))
            #expect(!outcome.changed)
            #expect(outcome.message == "This note is held. Use the note it starts from.")
        }
        // One that a file already has there can go.
        var marked = original
        marked.tracks[0].measures[0].voices[0].beats[1].notes[0].isAccent = true
        var editor = editor(marked)
        #expect(editor.toggle(.accent, at: at(1)).changed && editor.song == original)
    }

    @Test func aTieIsRefusedWhereTheOtherVoiceHasANumber() throws {
        var both = tune
        both.tracks[0].measures[0].voices[1].beats = [
            beat(note(5, string: 6)), beat(note(3, string: 6)),
        ]
        both.tracks[0].measures[0].voices[0].beats[0].notes.append(note(1, string: 6))
        var editor = editor(both)
        let outcome = editor.toggle(.tie, at: at(1, string: 6))
        #expect(!outcome.changed)
        #expect(outcome.message?.hasPrefix("Voice 2 already has fret 3") == true)
    }

    // MARK: Bends (2a)

    @Test func bStepsThroughTheSizes() throws {
        var editor = editor(tune)
        var sizes: [Int?] = []
        for _ in 0..<4 {
            _ = editor.toggle(.bend, at: at(1))
            sizes.append(editor.techniques(at: at(1))?.bendQuarterTones)
        }
        #expect(sizes == [2, 4, 6, nil])
        #expect(editor.song == tune)
        for _ in 0..<4 { _ = editor.undo() }
        #expect(editor.undoName == nil)
    }

    /// A full tone is stored as 100, as MuseScore reads it.
    @Test func bendsAreStoredAsOtherAppsReadThem() throws {
        var editor = editor(tune)
        for (size, stored) in zip(NoteEditor.bendSizes, [25, 50, 100, 150, 200, 250, 300]) {
            #expect(editor.setBend(quarterTones: size, at: at(1)).changed)
            let bend = try #require(try theNote(editor, 1).effects?.bend)
            #expect(bend.value == Int32(stored) && bend.type == 1)
            #expect(bend.points.map(\.value) == [0, Int32(stored), Int32(stored)])
            #expect(bend.points.map(\.position) == [0, 30, 60])
        }
        // From a size between, B goes on to the next one, and from a bigger one to none.
        _ = editor.setBend(quarterTones: 1, at: at(1))
        _ = editor.toggle(.bend, at: at(1))
        #expect(editor.techniques(at: at(1))?.bendQuarterTones == 2)
        _ = editor.setBend(quarterTones: 8, at: at(1))
        _ = editor.toggle(.bend, at: at(1))
        #expect(on(editor, 1) == [])
    }

    @Test func aReleaseKeepsTheSizeAndBack() throws {
        var editor = editor(tune)
        _ = editor.toggle(.bendRelease, at: at(1))
        #expect(on(editor, 1) == [.bendRelease])
        #expect(editor.techniques(at: at(1))?.bendQuarterTones == 4)
        _ = editor.setBend(quarterTones: 2, at: at(1))
        #expect(on(editor, 1) == [.bendRelease])
        let bend = try #require(try theNote(editor, 1).effects?.bend)
        #expect(bend.type == 2 && bend.points.map(\.value) == [0, 50, 50, 0])
        _ = editor.toggle(.bend, at: at(1))
        #expect(on(editor, 1) == [.bend])
        #expect(editor.techniques(at: at(1))?.bendQuarterTones == 2)
        _ = editor.toggle(.bendRelease, at: at(1))
        #expect(on(editor, 1) == [.bendRelease])
        #expect(editor.techniques(at: at(1))?.bendQuarterTones == 2)
    }

    @Test func theTabNamesTheSizeAsStored() throws {
        for (value, label) in [(Int32(25), "¼"), (50, "½"), (100, "full"), (150, "1½")] {
            var song = tune
            song.tracks[0].measures[0].voices[0].beats[1].notes[0].effects = NoteEffects(
                bend: Bend(
                    type: 1, value: value,
                    points: [
                        BendPoint(position: 0, value: 0, vibrato: false),
                        BendPoint(position: 60, value: value, vibrato: false),
                    ]))
            let layout = TabLayout(song: song, track: 0, width: 760)
            let texts = layout.lines.flatMap(\.techniques.texts).filter { $0.kind == .bend }
            #expect(texts.map(\.text) == [label])
        }
    }

    // MARK: Grace notes (3b)

    @Test func aGraceNoteHasAFretAndAJoin() throws {
        for (join, stored) in [(GraceJoin.hammer, UInt8(3)), (.slide, 1), (.plain, 0)] {
            var editor = editor(tune)
            #expect(editor.refusal(of: .grace, at: at(2)) == nil)
            #expect(editor.setGrace(fret: 5, join: join, at: at(2)).changed)
            #expect(on(editor, 2) == [.grace])
            let grace = try #require(try theNote(editor, 2).effects?.grace)
            // As loud as its note, before the beat, a demisemiquaver.
            #expect(
                grace == Grace(fret: 5, dynamic: 6, transition: stored, duration: 2, flags: 0))
            #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
            #expect(editor.undoName == "Grace note")
            #expect(editor.toggle(.grace, at: at(2)).changed)
            #expect(editor.song == tune)
        }
    }

    @Test func aGraceNotesFretMustExist() throws {
        var editor = editor(tune)
        let outcome = editor.setGrace(fret: 25, join: .plain, at: at(2))
        #expect(!outcome.changed)
        #expect(outcome.message == "Fret 25 is above this guitar's highest fret (24).")
        #expect(!editor.setGrace(fret: -1, join: .plain, at: at(2)).changed)
        #expect(
            editor.setGrace(fret: 5, join: .plain, at: at(2, string: 1)).message
                == "There is no note here.")
    }

    // MARK: Harmonics (4a)

    @Test func harmonicsAreTwelveFretsAboveUnlessToldOtherwise() throws {
        var editor = editor(tune)
        _ = editor.toggle(.tappedHarmonic, at: at(1))
        #expect(try theNote(editor, 1).effects?.harmonic == .tapped(fret: 17))
        #expect(editor.techniques(at: at(1))?.harmonicFretsAbove == 12)
        // The B string's 5th fret is an E: an octave up, an octave and a fifth, two octaves.
        for (above, harmonic) in [
            (12, Harmonic.artificial(semitone: 4, accidental: 0, octave: 1)),
            (7, .artificial(semitone: 11, accidental: 0, octave: 1)),
            (5, .artificial(semitone: 4, accidental: 0, octave: 2)),
        ] {
            _ = editor.setHarmonic(.artificialHarmonic, fretsAbove: above, at: at(1))
            #expect(try theNote(editor, 1).effects?.harmonic == harmonic)
            #expect(editor.techniques(at: at(1))?.harmonicFretsAbove == above)
            let layout = TabLayout(song: editor.song, track: 0, width: 760)
            #expect(layout.lines[0].bars[0].notes.contains { $0.text == "<\(5 + above)>" })
        }
        _ = editor.setHarmonic(.tappedHarmonic, fretsAbove: 7, at: at(1))
        #expect(try theNote(editor, 1).effects?.harmonic == .tapped(fret: 12))
        // A black key is a sharp: 7 on the B string is F♯.
        _ = editor.toggle(.artificialHarmonic, at: at(2))
        #expect(
            try theNote(editor, 2).effects?.harmonic
                == .artificial(semitone: 5, accidental: 1, octave: 1))
    }

    @Test func typingAnotherFretKeepsTheTechniquesAndMovesTheHarmonic() throws {
        for (technique, above) in [
            (Technique.tappedHarmonic, 12), (.tappedHarmonic, 7), (.artificialHarmonic, 7),
            (.artificialHarmonic, 5),
        ] {
            var editor = editor(tune)
            _ = editor.toggle(.accent, at: at(1))
            _ = editor.setHarmonic(technique, fretsAbove: above, at: at(1))
            _ = editor.type(digit: 8, at: at(1), time: 0)
            #expect(try theNote(editor, 1).value?.fret == 8)
            #expect(on(editor, 1) == [technique, .accent])
            #expect(editor.techniques(at: at(1))?.harmonicFretsAbove == above)
        }
    }

    // MARK: Words

    @Test func theStatusBarNamesTheTechniques() throws {
        var editor = editor(tune)
        #expect(
            CursorMap(song: editor.song, track: 0).status(at(1)).hasSuffix("· Fret 5 · Loudness f"))
        for technique in [Technique.bend, .hammer, .bend, .accent] {
            _ = editor.toggle(technique, at: at(1))
        }
        #expect(
            CursorMap(song: editor.song, track: 0).status(at(1))
                .hasSuffix("· Fret 5 · Loudness f · Hammer-on, full bend, accent"))
        _ = editor.toggle(.hammer, at: at(2))
        #expect(
            CursorMap(song: editor.song, track: 0).status(at(2)).hasSuffix(
                "· Fret 7 · Loudness f · Pull-off"))
        let map = CursorMap(song: editor.song, track: 0)
        #expect(map.noteTitle(at(1)) == "Fret 5 on the B string")
        #expect(map.noteTitle(at(1, string: 1)) == "No note on the high e string")
    }

    // MARK: Files

    /// A song with every technique, for PyGuitarPro and MuseScore to read.
    @Test func aCopyWithEveryTechniqueForOtherReaders() throws {
        let folder = RepoFiles.root.appendingPathComponent("out/s37")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let all = Technique.allCases
        var bars: [[Beat]] = []
        for _ in 0..<((all.count + 1) / 2) {
            bars.append([5, 7, 5, 7].map { beat(note($0)) })
        }
        var written = Song.blank()
        written.measureHeaders = bars.map { _ in written.measureHeaders[0] }
        written.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: [])], lineBreak: 0)
        }
        var editor = editor(written)
        for (index, technique) in all.enumerated() {
            // The second and fourth beats stay plain (a tie goes on the second).
            let cursor = at(index % 2 * 2 + (technique == .tie ? 1 : 0), bar: index / 2)
            let outcome =
                technique == .grace
                ? editor.setGrace(fret: 3, join: .hammer, at: cursor)
                : editor.toggle(technique, at: cursor)
            #expect(outcome.changed, "\(technique)")
        }
        #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
        try Data(GP5.write(editor.song)).write(
            to: folder.appendingPathComponent("written-techniques.gp5"))
        for path in RepoFiles.realExamples {
            var editor = self.editor(try GP5.read(Array(RepoFiles.data(path))))
            var cursor = CursorMap(song: editor.song, track: 0).start
            let beats = editor.song.tracks[0].measures[0].voices[0].beats
            let first = try #require(beats.firstIndex { $0.notes.contains { $0.value?.kind == 1 } })
            cursor.beat = first
            cursor.tick = beats[..<first].reduce(0) { $0 + $1.ticks }
            cursor.string = try #require(beats[first].notes.first { $0.value?.kind == 1 }).string
            #expect(editor.toggle(.bend, at: cursor).changed)
            #expect(editor.toggle(.accent, at: cursor).changed)
            #expect(editor.setGrace(fret: 2, join: .slide, at: cursor).changed)
            #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
            try Data(GP5.write(editor.song)).write(
                to: folder.appendingPathComponent(
                    "written-" + (path as NSString).lastPathComponent))
        }
    }
}
