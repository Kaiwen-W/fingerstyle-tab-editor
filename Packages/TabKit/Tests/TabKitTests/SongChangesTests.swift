import Foundation
import Testing

@testable import TabKit

/// What changed between two versions of a song, found by the app itself (S9.3).
@Suite struct SongChangesTests {
    private static let softSpot = "gp5-examples/soft-spot.gp5"
    private static let noPunctuation = "gp5-examples/no-punctuation.gp5"

    private func load(_ path: String) throws -> Song { try GP5.read(Array(RepoFiles.data(path))) }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: 5)
    }

    /// Duration as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver.
    private func beat(_ duration: Int8, _ notes: Note...) -> Beat {
        Beat(status: notes.isEmpty ? 2 : nil, duration: duration, notes: notes)
    }

    /// Three 4/4 bars. Melody: 3 5 7 8 on the e string, then a bar of 0s, then one of 1s. The
    /// thumb has the A string's third fret for a semibreve in bar 1.
    private var plain: Song {
        var song = Song.blank()
        var next = song.measureHeaders[0]
        (next.numerator, next.denominator, next.beams, next.keyChange) = (nil, nil, [], nil)
        song.measureHeaders += [next, next]
        let frets: [[Int8]] = [[3, 5, 7, 8], [0, 0, 0, 0], [1, 1, 1, 1]]
        song.tracks[0].measures = frets.enumerated().map { bar, frets in
            Measure(
                voices: [
                    Voice(beats: frets.map { beat(0, note(1, $0)) }),
                    Voice(beats: bar == 0 ? [beat(-2, note(5, 3))] : []),
                ], lineBreak: 0)
        }
        return song
    }

    private func changes(_ before: Song, _ after: Song) -> SongChanges {
        SongChanges(before: before, after: after, track: 0)
    }

    /// What a change to the plain song gives.
    private func changes(_ change: (inout Song) -> Void) -> SongChanges {
        var after = plain
        change(&after)
        #expect(after != plain)
        return changes(plain, after)
    }

    /// The same, for the melody of its first bar.
    private func melody(_ change: (inout [Beat]) -> Void) -> SongChanges {
        changes { change(&$0.tracks[0].measures[0].voices[0].beats) }
    }

    private func edited(_ song: Song, _ command: String) -> Song {
        AssistantTools.run(
            "edit_song", arguments: "{\"commands\": [\(command)]}", on: song, track: 0
        ).song
    }

    private func pair(_ before: Int?, _ after: Int?) -> SongChanges.BarPair {
        .init(before: before, after: after)
    }

    // MARK: Whole songs

    @Test(arguments: [
        softSpot, noPunctuation, "Fixtures/generated/techniques.gp5",
        "Fixtures/generated/structure.gp5", "Fixtures/generated/lyrics-thump.gp5",
    ])
    func equalSongsHaveNoChanges(_ path: String) throws {
        let song = try load(path)
        let same = changes(song, song)
        #expect(same.isEmpty && same.words.isEmpty && same.settings.isEmpty)
        #expect(same.bars.isEmpty && same.notes.isEmpty && same.beats.isEmpty)
        // And a change to it isn't missed.
        var other = song
        other.trailingBytes.append(7)
        #expect(!changes(song, other).isEmpty)
    }

    /// The tab looks the same before and after: only the lengths tell.
    @Test func ringingOnListsEachLongerNote() throws {
        let before = try load(Self.softSpot)
        let after = edited(before, #"{"op": "ring_on", "from_bar": 2, "to_bar": 6}"#)
        let found = changes(before, after)
        #expect(found.bars == (1...5).map { pair($0, $0) })
        #expect(found.notes.count == 13)
        #expect(found.notes.allSatisfy { $0.kinds == [.longer] })
        #expect(found.beats.isEmpty && found.settings.isEmpty)
        // On the A and E strings 11.5 crotchets become 21.5 (S9.2).
        let gained = found.notes.filter { $0.after!.string >= 5 }
            .map { $0.after!.length - $0.before!.length }
        #expect(gained.reduce(0, +) == 10)
        // Against playback, which works lengths out for itself.
        for (song, side) in [
            (before, \SongChanges.NoteChange.before), (after, \SongChanges.NoteChange.after),
        ] {
            let played = PlaybackEvents(song: song, track: 0).notes
            for note in found.notes.compactMap({ $0[keyPath: side] }) {
                #expect(
                    played.contains {
                        $0.bar == note.bar && $0.string == note.string && $0.fret == note.fret
                            && $0.length == note.length
                    })
            }
        }
        #expect(
            found.notes.map(\.text).contains(
                "Bar 4, beat 1: fret 0 on the E string rings longer: dotted crotchet → semibreve"))
        #expect(found.words == ["Bars 2–6: 13 bass notes ring longer, by up to 2½ beats"])
    }

    @Test func thumpsThroughoutAreOneLine() throws {
        let before = try load(Self.noPunctuation)
        let after = edited(
            before,
            #"{"op": "add_mark", "from_bar": 1, "to_bar": 83, "beats": [2, 4], "mark": "thump"}"#)
        let found = changes(before, after)
        #expect(found.notes.isEmpty && found.settings.isEmpty)
        #expect(found.bars.count == 83 && found.beats.count == 161)
        #expect(found.words == ["Bars 1–83: 161 wrist thumps added, on beats 2 and 4"])
        #expect(
            changes(after, before).words == [
                "Bars 1–83: 161 wrist thumps removed, on beats 2 and 4"
            ])
    }

    // MARK: Bars

    @Test func anInsertedBarIsOneChange() throws {
        for path in [Self.softSpot, Self.noPunctuation] {
            let before = try load(path)
            var editor = NoteEditor(song: before, track: 0)
            let place = TabCursor(bar: 39, tick: 0, string: 1, voice: 0, beat: nil)
            #expect(editor.insertBar(after: true, at: place).changed)
            let found = changes(before, editor.song)
            #expect(found.bars == [pair(nil, 40)])
            #expect(found.notes.isEmpty && found.beats.isEmpty && found.settings.isEmpty)
            #expect(found.words == ["Bar 41 added"])
            let back = changes(editor.song, before)
            #expect(back.bars == [pair(40, nil)] && back.words == ["Bar 41 deleted"])
        }
    }

    @Test func barsAreMatchedAroundOtherChanges() throws {
        // A bar changed, and a new one after it that is like the next.
        let found = changes { song in
            song.tracks[0].measures[0].voices[0].beats[1].notes[0].isAccent = true
            song.tracks[0].measures.insert(song.tracks[0].measures[1], at: 1)
            song.measureHeaders.insert(song.measureHeaders[1], at: 1)
        }
        #expect(found.bars.count == 2 && found.bars.contains(pair(0, 0)))
        #expect(found.bars.filter { $0.before == nil }.count == 1)
        #expect(found.notes.map(\.kinds) == [[.marks]])
        // A bar whose notes are all different is changed, not deleted and added.
        let other = changes {
            $0.tracks[0].measures[1].voices[0].beats = [beat(-2, note(3, 9))]
        }
        #expect(other.bars == [pair(1, 1)])
        // Several in a row are one line.
        let more = changes { song in
            for _ in 0..<3 {
                song.tracks[0].measures.append(
                    Measure(voices: [Voice(beats: []), Voice(beats: [])]))
                song.measureHeaders.append(song.measureHeaders[1])
            }
        }
        #expect(more.words == ["Bars 4–6 added"])
    }

    // MARK: Notes

    @Test func notesAddedAndRemoved() {
        let added = melody { $0[1].notes.append(note(3, 2)) }
        #expect(added.bars == [pair(0, 0)] && added.notes.count == 1)
        #expect(added.notes.allSatisfy { $0.before == nil })
        #expect(added.notes.first?.kinds == [.added] && added.notes.first?.after?.string == 3)
        #expect(added.words == ["Bar 1, beat 2: fret 2 on the G string added (crotchet)"])
        let removed = melody { $0[1] = beat(0) }
        #expect(removed.notes.allSatisfy { $0.after == nil })
        #expect(
            removed.notes.map(\.kinds) == [[.removed]] && removed.notes.first?.before?.fret == 5)
        #expect(removed.words == ["Bar 1, beat 2: fret 5 on the e string removed"])
        let three = melody { for index in 0..<3 { $0[index] = beat(0) } }
        #expect(three.words == ["Bar 1: 3 melody notes removed"])
    }

    @Test func notesMoved() {
        // A rest at the start pushes the others on.
        let later = melody { $0 = [beat(0)] + $0.dropLast() }
        #expect(later.notes.map(\.kinds).filter { $0 == [.moved] }.count == 3)
        #expect(later.notes.map(\.kinds).filter { $0 == [.removed] }.count == 1)
        #expect(later.words.contains("Bar 1: 3 melody notes moved"))
        let string = melody { $0[1].notes = [note(2, 10)] }
        #expect(string.notes.map(\.kinds) == [[.moved]])
        #expect(
            string.words == [
                "Bar 1, beat 2: fret 5 on the e string moved to fret 10 on the B string"
            ])
        let voice = changes {
            $0.tracks[0].measures[0].voices[0].beats[0].notes = [note(5, 3)]
            $0.tracks[0].measures[0].voices[1].beats[0] = beat(-2)
        }
        #expect(voice.notes.contains { $0.kinds.contains(.moved) && $0.after?.voice == 0 })
    }

    /// The same fret at the other end of the bar is another note.
    @Test func farFromWhereItWasIsNotMoved() {
        let found = melody { $0 = [beat(0), $0[1], $0[2], beat(0, note(1, 3))] }
        #expect(found.notes.allSatisfy { !$0.kinds.contains(.moved) })
        #expect(found.notes.contains { $0.kinds == [.removed] && $0.before?.fret == 3 })
    }

    /// What is said beside a new fret is said of the note as it is now.
    @Test func aNoteIsNamedAsItIsNow() {
        let found = melody {
            $0[1].notes[0].value?.fret = 6
            $0[1].notes[0].isAccent = true
        }
        #expect(
            found.words == [
                "Bar 1, beat 2: fret 5 → 6 on the e string",
                "Bar 1, beat 2: accent added to fret 6 on the e string",
            ])
    }

    @Test func otherFretsAndLengths() {
        let fret = melody { $0[1].notes[0].value?.fret = 6 }
        #expect(fret.notes.map(\.kinds) == [[.fret]])
        #expect(fret.words == ["Bar 1, beat 2: fret 5 → 6 on the e string"])
        let shorter = melody { $0.replaceSubrange(1...1, with: [beat(1, note(1, 5)), beat(1)]) }
        #expect(shorter.notes.map(\.kinds) == [[.shorter]])
        #expect(
            shorter.words == [
                "Bar 1, beat 2: fret 5 on the e string is shorter: crotchet → quaver"
            ])
        // Held over the bar line: the note is in bar 1, and bar 2 has changed too.
        let over = changes {
            $0.tracks[0].measures[1].voices[0].beats[0].notes[0] = note(1, 8, kind: 2)
        }
        #expect(over.bars == [pair(0, 0), pair(1, 1)])
        #expect(over.notes.contains { $0.kinds == [.longer] && $0.after?.length == 2 })
        #expect(over.notes.contains { $0.kinds == [.removed] && $0.before?.bar == 1 })
    }

    @Test func marksLoudnessAndFingers() {
        let marks = melody {
            $0[1].notes[0].isAccent = true
            $0[1].notes[0].effects = NoteEffects(flags2: 0x40)
        }
        #expect(marks.notes.map(\.kinds) == [[.marks]])
        #expect(marks.words.contains("Bar 1, beat 2: accent added to fret 5 on the e string"))
        #expect(marks.words.contains("Bar 1, beat 2: vibrato added to fret 5 on the e string"))
        let many = melody { for index in 0..<4 { $0[index].notes[0].isAccent = true } }
        #expect(many.words == ["Bar 1: accent added to 4 melody notes"])
        // The same mark with another size.
        var bent = plain
        bent.tracks[0].measures[0].voices[0].beats[1].notes[0].effects = NoteEffects(
            bend: Bend(quarterTones: 4))
        var less = bent
        less.tracks[0].measures[0].voices[0].beats[1].notes[0].effects?.bend = Bend(
            quarterTones: 2)
        let size = changes(bent, less)
        #expect(size.notes.map(\.kinds) == [[.marks]])
        #expect(size.words == ["Bar 1, beat 2: bend changed on fret 5 on the e string"])

        let loud = melody { $0[1].notes[0].dynamic = 3 }
        #expect(loud.notes.map(\.kinds) == [[.loudness]])
        #expect(loud.words == ["Bar 1, beat 2: fret 5 on the e string is softer: mf → p"])
        let louder = melody { for index in 0..<4 { $0[index].notes[0].dynamic = 7 } }
        #expect(louder.words == ["Bar 1: 4 melody notes are louder"])

        let finger = melody { $0[1].notes[0].fingering = Fingering(left: 2, right: -1) }
        #expect(finger.notes.map(\.kinds) == [[.fingering]])
        #expect(
            finger.words == ["Bar 1, beat 2: fretting finger 2 added to fret 5 on the e string"])
        let fingers = melody {
            for index in 0..<4 { $0[index].notes[0].fingering = Fingering(left: 1, right: 1) }
        }
        #expect(fingers.words == ["Bar 1: fingering changed on 4 melody notes"])
    }

    // MARK: Beats

    @Test func hitsChordNamesTextAndLetRing() {
        let hit = melody { $0[2].text = "(knock)" }
        #expect(hit.beats.map(\.kind) == [.hit(.knock, isAdded: true)])
        #expect(hit.beats.first?.bar == pair(0, 0) && hit.beats.first?.tick == 1920)
        #expect(hit.words == ["Bar 1, beat 3: knock added"])
        let chord = melody { $0[0].chord = Chord(named: "Em7") }
        #expect(chord.beats.map(\.kind) == [.chord(from: nil, to: "Em7")])
        #expect(chord.words == ["Bar 1, beat 1: chord name Em7 added"])
        let text = melody { $0[0].text = "(T) slower" }
        #expect(
            text.beats.map(\.kind) == [
                .hit(.thump, isAdded: true), .text(from: nil, to: "slower"),
            ])
        #expect(text.words.contains("Bar 1, beat 1: text “slower” added"))
        let ring = melody { $0[0].notes[0].effects = NoteEffects(flags1: 0x08) }
        #expect(ring.beats.map(\.kind) == [.mark(.letRing, isAdded: true)] && ring.notes.isEmpty)
        #expect(ring.words == ["Bar 1, beat 1: let ring added"])
        // Changed, and taken away.
        var named = plain
        named.tracks[0].measures[0].voices[0].beats[0].chord = Chord(named: "G")
        var renamed = named
        renamed.tracks[0].measures[0].voices[0].beats[0].chord = Chord(named: "C")
        #expect(changes(named, renamed).words == ["Bar 1, beat 1: chord name G → C"])
        #expect(changes(named, plain).words == ["Bar 1, beat 1: chord name G removed"])
        // Stored on the other voice's beat, it is drawn in the same place.
        var other = plain
        other.tracks[0].measures[0].voices[1].beats[0].chord = Chord(named: "G")
        #expect(changes(named, other).beats.map(\.kind) == [.other])
    }

    @Test func wordsOfTheLyrics() {
        var sung = plain
        sung.header.lyrics.trackChoice = 1
        sung.header.lyrics.lines[0] = LyricLine(startingMeasure: 1, text: "a b c d")
        var other = sung
        other.header.lyrics.lines[0].text = "a b see d"
        let found = changes(sung, other)
        #expect(found.beats.map(\.kind) == [.word(from: "c", to: "see")])
        #expect(found.bars == [pair(0, 0)])
        #expect(found.words == ["Bar 1, beat 3: word “c” → “see”"])
    }

    /// It sounds the same but looks different, so something must be said.
    @Test func aNoteCutInTwoIsNotLonger() {
        let found = changes {
            $0.tracks[0].measures[0].voices[1].beats = [
                beat(-1, note(5, 3)), beat(-1, note(5, 3, kind: 2)),
            ]
        }
        #expect(found.notes.isEmpty && found.beats.map(\.kind) == [.other])
        #expect(found.words == ["Bar 1: written differently"])
    }

    // MARK: Settings

    @Test func settingsOfTheSong() {
        func words(_ change: (inout Song) -> Void) -> [String] {
            let found = changes(change)
            #expect(found.notes.isEmpty && found.beats.isEmpty)
            #expect(found.words == found.settings)
            return found.words
        }
        let tempo = Int(plain.header.tempo)
        #expect(words { $0.header.tempo = 77 } == ["Tempo: \(tempo) → 77 bpm"])
        #expect(words { $0.header.title = "New" } == ["Title: “” → “New”"])
        #expect(words { $0.tracks[0].capo = 3 } == ["Capo: \(plain.tracks[0].capo) → 3"])
        #expect(
            words { $0.tracks[0].tuning[5] = 38 } == ["Tuning: E A D G B E → D A D G B E"])
        #expect(
            words {
                $0.measureHeaders[1].marker = Marker(
                    title: "Verse", color: Color(red: 1, green: 2, blue: 3))
            } == ["Bar 2: section “Verse” added"])
        // Bars that don't store one go on with the last.
        #expect(
            words {
                $0.measureHeaders[1].numerator = 3
                $0.measureHeaders[1].denominator = 4
            } == ["Bars 2–3: time signature 4/4 → 3/4"])
        #expect(
            words { $0.measureHeaders[1].keyChange = KeyChange(root: 1, type: 0) }
                == ["Bars 2–3: key C major → G major"])
        #expect(
            words { $0.measureHeaders[2].tripletFeel = 1 }
                == ["Bar 3: straight → swung quavers"])
        #expect(words { $0.measureHeaders[0].isRepeatOpen = true } == ["Bar 1: repeat start added"])
        #expect(words { $0.measureHeaders[1].repeatClose = 1 } == ["Bar 2: repeat end added"])
        #expect(words { $0.measureHeaders[1].repeatAlternative = 1 } == ["Bar 2: ending changed"])
        #expect(words { $0.measureHeaders[1].hasDoubleBar = true } == ["Bar 2: double bar added"])
        #expect(words { $0.header.directions[0] = 2 } == ["Coda: added at bar 2"])
    }

    @Test func tempoChanges() throws {
        var editor = NoteEditor(song: plain, track: 0)
        let place = TabCursor(bar: 1, tick: 0, string: 1, voice: 0, beat: 0)
        #expect(editor.setTempo(100, at: place).changed)
        let found = changes(plain, editor.song)
        #expect(found.bars == [pair(1, 1)])
        #expect(found.words == ["Bar 2, beat 1: tempo change to 100 bpm added"])
    }

    /// Whatever is stored differently, the list isn't empty: "nothing changed" is a promise.
    @Test func nothingIsMissed() throws {
        let song = try load("Fixtures/generated/structure.gp5")
        try #require(song.tracks.count > 1)
        let edits: [(inout Song) -> Void] = [
            { $0.header.notice.append("x") }, { $0.header.lyrics.lines[3].text = "x" },
            { $0.header.masterReverb += 1 }, { $0.header.pageSetup.width += 1 },
            { $0.tracks[0].name += "x" }, { $0.tracks[0].channel += 1 },
            { $0.tracks[1].capo += 1 }, { $0.tracks[1].measures[0].lineBreak = 1 },
            { $0.tracks[0].measures[0].lineBreak = 1 }, { $0.trackListTrailer = [9] },
            { $0.measureHeaders[1].blankAfter = 9 }, { $0.measureHeaders[0].beams = [9, 9, 9, 9] },
        ]
        for (index, edit) in edits.enumerated() {
            var after = song
            edit(&after)
            #expect(after != song && !changes(song, after).isEmpty, "\(index)")
        }
        let beatEdits: [(inout Beat) -> Void] = [
            { $0.displayFlags = 1 }, { $0.effects = BeatEffects(pickStroke: 1) },
            { $0.effects = BeatEffects(tremoloBar: Bend(quarterTones: 4)) },
            { $0.effects = BeatEffects(stroke: Stroke(down: 0, up: 3)) },
            { $0.notes[0].flags2 = 2 }, { $0.notes[0].durationPercent = 0.5 },
            { $0.notes[0].effects = NoteEffects(tremoloPicking: 1) },
            { $0.notes[0].effects = NoteEffects(trill: Trill(fret: 7, period: 1)) },
            { $0.notes[0].effects = NoteEffects(harmonic: .pinch) },
            { $0.duration = 1 }, { $0.notes[0].dynamic = nil }, { $0.unknownFlag = true },
        ]
        for (index, edit) in beatEdits.enumerated() {
            let found = melody { edit(&$0[1]) }
            #expect(!found.isEmpty && found.bars == [pair(0, 0)], "\(index)")
            // Beside another change in the same bar it isn't hidden either.
            guard ![0, 4, 9, 10, 11].contains(index) else { continue }
            let both = melody {
                edit(&$0[1])
                $0[0].notes[0].isGhost = true
            }
            #expect(both.words.count == 2, "\(index): \(both.words)")
        }
    }

    /// Songs that have nothing to do with each other, too.
    @Test func anyTwoSongsCanBeCompared() throws {
        let songs = try [
            "gp5-examples/no-punctuation.gp5", "Fixtures/generated/techniques.gp5",
            "Fixtures/generated/structure.gp5", "Fixtures/generated/lyrics-thump.gp5",
            "Fixtures/generated/new-song.gp5",
        ].map(load)
        for (from, before) in songs.enumerated() {
            for (to, after) in songs.enumerated() where from != to {
                let found = changes(before, after)
                #expect(!found.isEmpty)
                let bars = before.measureHeaders.count - after.measureHeaders.count
                #expect(
                    found.bars.count { $0.after == nil } - found.bars.count { $0.before == nil }
                        == bars)
            }
        }
        let away = SongChanges(before: songs[0], after: songs[1], track: 7)
        #expect(!away.isEmpty)
    }

    /// The other direction finds the same places.
    @Test func aRewrittenBarIsFoundBothWays() throws {
        let before = try load(Self.softSpot)
        let after = AssistantTools.run(
            "rewrite_bars",
            arguments: #"""
                {"bars": [{"bar": 17, "melody": "1/2 e3; 1/4 B1[vibrato]; 1/4 rest", \#
                "thumb": "1/2 E3 {chord G}; 1/2 A3 {chord C}"}]}
                """#, on: before, track: 0
        ).song
        try #require(after != before)
        let (there, back) = (changes(before, after), changes(after, before))
        #expect(there.bars == [pair(16, 16)] && back.bars == there.bars)
        #expect(there.notes.count == back.notes.count)
        #expect(
            there.notes.count { $0.kinds == [.added] }
                == back.notes.count { $0.kinds == [.removed] })
    }

    // MARK: Wording

    private static let lengths: [(Double, String)] = [
        (4.0, "semibreve"), (3.0, "dotted minim"), (2.0, "minim"), (1.5, "dotted crotchet"),
        (1.0, "crotchet"), (0.75, "dotted quaver"), (0.5, "quaver"), (0.25, "semiquaver"),
        (0.125, "demisemiquaver"), (0.33333333333333331, "triplet quaver"),
        (0.66666666666666663, "triplet crotchet"),
        (2.5, "2½ crotchets"), (5.0, "5 crotchets"), (4.75, "4¾ crotchets"),
        (1.3333333333333333, "triplet minim"), (3.3333333333333335, "3⅓ crotchets"),
        (0.14285714285714285, "0.14 crotchets"),
    ]

    @Test(arguments: lengths)
    func lengthsHaveBritishNames(_ crotchets: Double, _ name: String) {
        #expect(SongChanges.lengthName(crotchets) == name)
    }

    @Test func farApartBarsAreNotAllNumbered() throws {
        let song = try load(Self.softSpot)
        let odd = stride(from: 1, through: 89, by: 2).map {
            #"{"op": "add_mark", "from_bar": \#($0), "beats": [1], "mark": "golpe"}"#
        }.joined(separator: ",")
        #expect(
            changes(song, edited(song, odd)).words == [
                "45 bars from 1 to 89: 45 golpes added, on beat 1"
            ])
        let two = [3, 9].map {
            #"{"op": "add_mark", "from_bar": \#($0), "beats": [1], "mark": "golpe"}"#
        }.joined(separator: ",")
        #expect(
            changes(song, edited(song, two)).words == ["Bars 3, 9: 2 golpes added, on beat 1"])
    }
}
