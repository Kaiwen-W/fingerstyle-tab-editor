import Foundation
import TabRender
import Testing

@testable import TabKit

/// The right hand's techniques and both hands' fingers on the note at the cursor (S3.8, choices
/// 3a 4a). That each goes on, off and back is in `TechniqueEditingTests`, with the others.
@Suite struct RightHandEditingTests {
    private func note(_ fret: Int8, string: Int, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: 6)
    }

    /// A C chord (3 2 0 1 on the A, D, G and B strings), then 3 and 5 on the B string.
    private var chordTune: Song {
        var song = Song.blank()
        let chord = Beat(notes: [
            note(1, string: 2), note(0, string: 3), note(2, string: 4), note(3, string: 5),
        ])
        let beats =
            [chord] + [Beat(notes: [note(3, string: 2)]), Beat(notes: [note(5, string: 2)])]
            + [Beat(status: 2)]
        song.tracks[0].measures = [
            Measure(voices: [Voice(beats: beats), Voice(beats: [])], lineBreak: 0)
        ]
        return song
    }

    private func at(_ beat: Int, string: Int = 2) -> TabCursor {
        TabCursor(bar: 0, tick: beat * 960, string: string, voice: 0, beat: beat)
    }

    private func beat(_ editor: NoteEditor, _ index: Int) -> Beat {
        editor.song.tracks[0].measures[0].voices[0].beats[index]
    }

    private func on(_ editor: NoteEditor, _ beat: Int, string: Int = 2) -> Set<Technique> {
        editor.techniques(at: at(beat, string: string))?.on ?? []
    }

    // MARK: The whole beat

    @Test func mutingAndRingingAreForEveryNoteOfTheBeat() throws {
        for technique in [Technique.palmMute, .letRing] {
            var editor = NoteEditor(song: chordTune, track: 0)
            #expect(editor.toggle(technique, at: at(0)).changed)
            let has = beat(editor, 0).notes.map {
                technique == .palmMute
                    ? $0.effects?.isPalmMute == true : $0.effects?.isLetRing == true
            }
            #expect(has == [true, true, true, true])
            #expect(on(editor, 0, string: 5) == [technique] && on(editor, 1) == [])
            // Off from any of its notes.
            #expect(editor.toggle(technique, at: at(0, string: 5)).changed)
            #expect(editor.song == chordTune)
        }
    }

    /// A file can have it on one note only: the tab writes P.M. for the beat, so it counts as on.
    @Test func aBeatMutedInPartCountsAsMuted() throws {
        var song = chordTune
        song.tracks[0].measures[0].voices[0].beats[0].notes[3].effects = NoteEffects(flags2: 0x02)
        var editor = NoteEditor(song: song, track: 0)
        #expect(on(editor, 0) == [.palmMute])
        _ = editor.toggle(.palmMute, at: at(0))
        #expect(editor.song == chordTune)
    }

    /// Taken off and put back, every strum and let ring in the user's songs is as it was. The one
    /// difference is meant (3a): where only some of a beat's notes rang, all of them do. ⌘Z always
    /// brings back exactly what was there.
    @Test(arguments: RepoFiles.realExamples)
    func thoseInTheRealSongsCanBePutBack(_ path: String) throws {
        let original = try GP5.read(Array(RepoFiles.data(path)))
        var editor = NoteEditor(song: original, track: 0)
        var count = 0
        for (bar, measure) in original.tracks[0].measures.enumerated() {
            for (voice, beats) in measure.voices.map(\.beats).enumerated() {
                var tick = 0
                for (index, beat) in beats.enumerated() {
                    defer { tick += beat.ticks }
                    guard let string = beat.notes.first?.string else { continue }
                    let cursor = TabCursor(
                        bar: bar, tick: tick, string: string, voice: voice, beat: index)
                    for technique in editor.techniques(at: cursor)?.on ?? []
                    where technique.isForWholeBeat {
                        count += 1
                        var expected = original
                        if technique == .letRing {
                            for note in beat.notes.indices
                            where beat.notes[note].value?.isTie != true {
                                var effects = beat.notes[note].effects ?? NoteEffects()
                                effects.flags1 |= 0x08
                                expected.tracks[0].measures[bar].voices[voice].beats[index]
                                    .notes[note].effects = effects
                            }
                        }
                        #expect(editor.toggle(technique, at: cursor).changed)
                        #expect(editor.techniques(at: cursor)?.on.contains(technique) == false)
                        #expect(editor.toggle(technique, at: cursor).changed)
                        let isAsExpected = editor.song == expected
                        #expect(isAsExpected, "\(technique) at bar \(bar + 1), tick \(tick)")
                        _ = editor.undo()
                        _ = editor.undo()
                        let isBack = editor.song == original
                        #expect(isBack)
                    }
                }
            }
        }
        #expect(count > 50)
    }

    @Test func aNoteTypedIntoAMutedBeatIsMutedToo() throws {
        var editor = NoteEditor(song: chordTune, track: 0)
        _ = editor.toggle(.palmMute, at: at(0))
        _ = editor.toggle(.letRing, at: at(0))
        _ = editor.type(digit: 3, at: at(0, string: 1), time: 0)
        let new = try #require(beat(editor, 0).notes.first { $0.string == 1 })
        #expect(new.effects?.isPalmMute == true && new.effects?.isLetRing == true)
        _ = editor.type(digit: 3, at: at(1, string: 1), time: 9)
        #expect(beat(editor, 1).notes.first?.effects == nil)
    }

    @Test func theyAreStoredWhereOtherAppsLookForThem() throws {
        func toggled(_ technique: Technique) -> BeatEffects? {
            var editor = NoteEditor(song: chordTune, track: 0)
            _ = editor.toggle(technique, at: at(0))
            return beat(editor, 0).effects
        }
        #expect(toggled(.tap)?.slap == 1 && toggled(.slap)?.slap == 2 && toggled(.pop)?.slap == 3)
        // As fast as the strums in the user's songs (a 64th); .gp5 has the two bytes swapped.
        #expect(toggled(.brushDown)?.stroke == Stroke(down: 0, up: 2))
        #expect(toggled(.brushUp)?.stroke == Stroke(down: 2, up: 0))
        #expect(toggled(.rolledDown)?.stroke == Stroke(down: 0, up: 4))
        #expect(toggled(.rolledUp)?.stroke == Stroke(down: 4, up: 0))
        #expect(toggled(.rasgueado)?.isRasgueado == true)
    }

    @Test func thoseThatCannotGoTogetherReplaceEachOther() throws {
        for group in [
            [Technique.tap, .slap, .pop], [.brushDown, .brushUp, .rolledDown, .rolledUp],
        ] {
            var editor = NoteEditor(song: chordTune, track: 0)
            for technique in group + group.reversed().dropFirst() {
                #expect(editor.toggle(technique, at: at(0)).changed)
                #expect(on(editor, 0) == [technique])
            }
        }
        var editor = NoteEditor(song: chordTune, track: 0)
        let together: [Technique] = [.palmMute, .letRing, .slap, .brushDown, .rasgueado, .accent]
        for technique in together { _ = editor.toggle(technique, at: at(0)) }
        #expect(on(editor, 0) == Set(together))
        #expect(on(editor, 0, string: 5) == Set(together).subtracting([.accent]))
    }

    @Test func otherThingsOnTheBeatStay() throws {
        var song = chordTune
        var effects = BeatEffects()
        effects.flags1 = 0x12  // wide vibrato and fade-in
        effects.pickStroke = 1
        song.tracks[0].measures[0].voices[0].beats[0].effects = effects
        song.tracks[0].measures[0].voices[0].beats[0].text = "Rit."
        var editor = NoteEditor(song: song, track: 0)
        for technique in Technique.allCases where technique.isForWholeBeat {
            #expect(editor.toggle(technique, at: at(0)).changed)
            #expect(beat(editor, 0).effects?.isFadeIn == true)
            #expect(beat(editor, 0).effects?.pickStroke == 1)
            #expect(editor.toggle(technique, at: at(0)).changed)
            #expect(editor.song == song)
        }
    }

    @Test func aBeatOfHeldNotesTakesNone() throws {
        var song = chordTune
        song.tracks[0].measures[0].voices[0].beats[2].notes = [note(3, string: 2, kind: 2)]
        var editor = NoteEditor(song: song, track: 0)
        for technique in Technique.allCases where technique.isForWholeBeat {
            #expect(
                editor.toggle(technique, at: at(2)).message
                    == "This note is held. Use the note it starts from.")
        }
        // With a played note beside it, that one gets it.
        song.tracks[0].measures[0].voices[0].beats[2].notes.append(note(2, string: 3))
        editor = NoteEditor(song: song, track: 0)
        #expect(editor.toggle(.palmMute, at: at(2)).changed)
        #expect(beat(editor, 2).notes.map { $0.effects?.isPalmMute == true } == [false, true])
        #expect(editor.toggle(.palmMute, at: at(2)).changed)
        #expect(editor.song == song)
    }

    @Test func aBeatWhoseNotesBecomeHeldLosesThem() throws {
        var editor = NoteEditor(song: chordTune, track: 0)
        for technique in [Technique.palmMute, .letRing, .slap, .brushDown, .rasgueado] {
            #expect(editor.toggle(technique, at: at(2)).changed)
        }
        _ = editor.toggleFinger(Finger(hand: .left, value: 3), at: at(2))
        #expect(editor.toggle(.tie, at: at(2)).changed)
        #expect(on(editor, 2) == [.tie])
        #expect(beat(editor, 2).effects == nil)
        #expect(
            beat(editor, 2).notes[0].effects == nil && beat(editor, 2).notes[0].fingering == nil)
    }

    // MARK: Fingers

    @Test func eachFingerGoesOnOffAndBack() throws {
        let labels = Technique.Hand.allCases.map { Finger.all(of: $0).map(\.label) }
        #expect(labels == [["1", "2", "3", "4", "T"], ["p", "i", "m", "a"]])
        for finger in Finger.all(of: .left) + Finger.all(of: .right) {
            var editor = NoteEditor(song: chordTune, track: 0)
            #expect(editor.toggleFinger(finger, at: at(0)).changed)
            let stored = beat(editor, 0).notes.map(\.fingering)
            let expected =
                finger.hand == .left
                ? Fingering(left: finger.value, right: -1)
                : Fingering(left: -1, right: finger.value)
            #expect(stored == [expected, nil, nil, nil])
            #expect(editor.techniques(at: at(0))?.fingers == [finger.hand: finger])
            #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
            #expect(
                editor.undoName == (finger.hand == .left ? "Fretting Finger" : "Picking Finger"))
            #expect(editor.toggleFinger(finger, at: at(0)).changed)
            #expect(editor.song == chordTune)
            _ = editor.undo()
            _ = editor.undo()
            #expect(editor.song == chordTune)
        }
    }

    @Test func theTwoHandsAreApartAndAnotherFingerReplaces() throws {
        var editor = NoteEditor(song: chordTune, track: 0)
        for (hand, value) in [(Technique.Hand.left, 1), (.right, 0), (.left, 3)] {
            _ = editor.toggleFinger(Finger(hand: hand, value: Int8(value)), at: at(0))
        }
        #expect(beat(editor, 0).notes[0].fingering == Fingering(left: 3, right: 0))
        _ = editor.toggleFinger(Finger(hand: .left, value: 3), at: at(0))
        #expect(beat(editor, 0).notes[0].fingering == Fingering(left: -1, right: 0))
    }

    @Test func fingersNeedAPlayedNote() throws {
        var editor = NoteEditor(song: chordTune, track: 0)
        let finger = Finger(hand: .left, value: 1)
        #expect(
            editor.toggleFinger(finger, at: at(0, string: 1)).message == "There is no note here.")
        #expect(editor.toggleFinger(finger, at: at(3)).message == "There is no note here.")
        _ = editor.toggle(.tie, at: at(2))
        #expect(
            editor.toggleFinger(finger, at: at(2)).message
                == "This note is held. Use the note it starts from.")
    }

    // MARK: Words and the tab

    @Test func theStatusBarNamesThem() throws {
        var editor = NoteEditor(song: chordTune, track: 0)
        for technique in [Technique.palmMute, .brushDown] {
            _ = editor.toggle(technique, at: at(0))
        }
        _ = editor.toggleFinger(Finger(hand: .left, value: 1), at: at(0))
        _ = editor.toggleFinger(Finger(hand: .right, value: 2), at: at(0))
        #expect(
            CursorMap(song: editor.song, track: 0).status(at(0))
                .hasSuffix(
                    "· Fret 1 · Loudness f · Palm mute, brush down, fretting finger 1, picking finger m"
                ))
    }

    /// What is put on is what the tab draws.
    @Test func theTabDrawsWhatWasPutOn() throws {
        var editor = NoteEditor(song: chordTune, track: 0)
        for technique in [Technique.palmMute, .letRing, .pop, .rolledUp] {
            _ = editor.toggle(technique, at: at(0))
        }
        _ = editor.toggleFinger(Finger(hand: .left, value: 0), at: at(0))
        _ = editor.toggleFinger(Finger(hand: .right, value: 3), at: at(0))
        var style = TabStyle.standard
        style.showTabFingering = true
        let line = try #require(
            TabLayout(song: editor.song, track: 0, width: 700, style: style).lines.first)
        let marks = line.techniques
        #expect(marks.ranges.contains { $0.text == "P.M." })
        #expect(marks.ranges.contains { $0.text == "let ring" })
        #expect(marks.texts.contains { $0.text == "Pop" })
        #expect(marks.strums.count == 1)
        #expect(marks.fingers.map(\.text).sorted() == ["T", "a"])
    }

    // MARK: Files

    /// A song with every right-hand technique and finger, for PyGuitarPro and MuseScore to read.
    @Test func aCopyForOtherReaders() throws {
        let folder = RepoFiles.root.appendingPathComponent("out/s38")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let all = Technique.allCases.filter(\.isForWholeBeat)
        var song = chordTune
        song.measureHeaders = all.map { _ in song.measureHeaders[0] }
        song.tracks[0].measures = all.map { _ in chordTune.tracks[0].measures[0] }
        var editor = NoteEditor(song: song, track: 0)
        let fingers = Finger.all(of: .left) + Finger.all(of: .right)
        for (bar, technique) in all.enumerated() {
            var cursor = at(0)
            cursor.bar = bar
            #expect(editor.toggle(technique, at: cursor).changed)
            cursor = at(1)
            cursor.bar = bar
            #expect(editor.toggleFinger(fingers[bar % fingers.count], at: cursor).changed)
        }
        #expect(editor.setTuning([38, 45, 50, 55, 57, 62], at: at(0)).changed)
        #expect(editor.setCapo(2, at: at(0)).changed)
        #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
        try Data(GP5.write(editor.song)).write(
            to: folder.appendingPathComponent("written-right-hand.gp5"))
        for path in RepoFiles.realExamples {
            var editor = NoteEditor(song: try GP5.read(Array(RepoFiles.data(path))), track: 0)
            let cursor = CursorMap(song: editor.song, track: 0).start
            #expect(editor.setTuning([38, 45, 50, 55, 59, 64], at: cursor).changed)
            #expect(editor.setCapo(7, at: cursor).changed)
            #expect(try GP5.read(GP5.write(editor.song)) == editor.song)
            try Data(GP5.write(editor.song)).write(
                to: folder.appendingPathComponent(
                    "written-" + (path as NSString).lastPathComponent))
        }
    }
}
