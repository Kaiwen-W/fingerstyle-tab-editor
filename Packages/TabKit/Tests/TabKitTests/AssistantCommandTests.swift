import Foundation
import Testing

@testable import TabKit

/// The assistant's commands, as it sends them: JSON in, a changed copy and an answer out (S9.2).
@Suite struct AssistantCommandTests {
    // MARK: Songs to work on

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

    private func melody(_ frets: Int8...) -> [Beat] { frets.map { beat(0, note(1, $0)) } }

    /// 4/4 bars, each given as (melody, thumb).
    private func song(_ bars: [([Beat], [Beat])], words: String = "") -> Song {
        var song = Song.blank()
        let header = song.measureHeaders[0]
        song.measureHeaders = bars.indices.map { bar in
            var next = header
            if bar > 0 {
                (next.numerator, next.denominator, next.beams, next.keyChange) = (nil, nil, [], nil)
            }
            return next
        }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0), Voice(beats: $1)], lineBreak: 0)
        }
        if !words.isEmpty {
            song.header.lyrics.trackChoice = 1
            song.header.lyrics.lines[0] = LyricLine(startingMeasure: 1, text: words)
        }
        return song
    }

    private func beats(_ song: Song, bar: Int = 1, voice: Int = 0) -> [Beat] {
        song.tracks[0].measures[bar - 1].voices[voice].beats
    }

    /// "melody: @1 1/4 e0=E4; …" without the places and pitches.
    private func text(_ song: Song, bar: Int = 1, voice: Int = 0) -> String {
        let name = voice == 0 ? "  melody: " : "  thumb: "
        let lines = SongText.bars(bar...bar, of: song, track: 0).split(separator: "\n")
        let line = lines.first { $0.hasPrefix(name) }.map { String($0.dropFirst(name.count)) } ?? ""
        return line.replacing(#/@[\d.]+ /#, with: "").replacing(#/=[A-G][#b]?-?\d/#, with: "")
    }

    // MARK: Calls

    /// One command; what isn't given is null, as the models send it.
    private func command(
        _ op: String, _ from: Int = 1, _ to: Int? = nil, beats: [Double] = [],
        voice: String? = nil, string: String? = nil, fret: Int? = nil, length: String? = nil,
        mark: String? = nil
    ) -> String {
        func quoted(_ text: String?) -> String { text.map { "\"\($0)\"" } ?? "null" }
        return """
            {"op": "\(op)", "from_bar": \(from), "to_bar": \(to.map(String.init) ?? "null"), \
            "beats": \(beats), "voice": \(quoted(voice)), "string": \(quoted(string)), \
            "fret": \(fret.map(String.init) ?? "null"), "length": \(quoted(length)), \
            "mark": \(quoted(mark))}
            """
    }

    private func edit(_ song: Song, _ commands: String...) -> AssistantTools.Answer {
        AssistantTools.run(
            "edit_song", arguments: "{\"commands\": [\(commands.joined(separator: ","))]}",
            on: song, track: 0)
    }

    private let nothing = "NOTHING CHANGED: the song is exactly as it was before this call."

    private func isGood(_ after: Song, from before: Song) -> Bool {
        AssistantTools.problem(with: after, madeFrom: before, track: 0) == nil
    }

    // MARK: Thumps on every other beat

    /// Where a bar has thumps, in beats.
    private func thumps(_ song: Song, bar: Int) -> [Double] {
        let unit = Double(song.timeSignature(ofBar: bar - 1).beatTicks)
        var places: Set<Double> = []
        for voice in song.tracks[0].measures[bar - 1].voices {
            var tick = 0
            for beat in voice.beats {
                if beat.hasThump { places.insert(Double(tick) / unit + 1) }
                tick += beat.ticks
            }
        }
        return places.sorted()
    }

    private struct Played: Equatable {
        var bar: Int
        var string: Int
        var pitch: Int
        var velocity: Int
        var start: Double
        var length: Double
    }

    private func played(_ song: Song) -> [Played] {
        PlaybackEvents(song: song, track: 0).notes.map {
            Played(
                bar: $0.bar, string: $0.string, pitch: $0.pitch, velocity: $0.velocity,
                start: $0.start, length: $0.length)
        }
    }

    private func sounds(_ song: Song) -> [PlaybackPerformance.Sound] {
        PlaybackPerformance(song: song, track: 0).sounds
    }

    @Test(arguments: [softSpot, noPunctuation])
    func oneCommandPutsThumpsOnTwoAndFour(_ path: String) throws {
        let song = try load(path)
        let count = song.measureHeaders.count
        let answer = edit(song, command("add_mark", 1, count, beats: [2, 4], mark: "thump"))
        let short: Set<Int> = path == Self.noPunctuation ? [7, 20, 33, 42, 55] : []
        for bar in 1...count {
            #expect(
                thumps(answer.song, bar: bar) == (short.contains(bar) ? [2] : [2, 4]), "\(bar)")
        }
        #expect(answer.text.hasPrefix("1. add_mark: \(count * 2 - short.count) done"))
        #expect(answer.text.contains("beat 4 isn't in bars 7, 20, 33, 42, 55") == !short.isEmpty)
        #expect(played(answer.song) == played(song))
        #expect(sounds(answer.song) == sounds(song))
        #expect(isGood(answer.song, from: song))
    }

    // MARK: Ring on

    /// How long the notes on the A and E strings last in bars 2 to 6, in crotchets.
    private func bass(_ song: Song) -> Double {
        played(song).filter { (1...5).contains($0.bar) && $0.string >= 5 }.map(\.length)
            .reduce(0, +)
    }

    @Test(arguments: [(softSpot, 11.5, 21.5), (noPunctuation, 9, 20.25)])
    func theBassRingsOn(_ path: String, _ before: Double, _ after: Double) throws {
        let song = try load(path)
        #expect(bass(song) == before)
        let answer = edit(song, command("ring_on", 2, 6))
        #expect(bass(answer.song) == after)
        #expect(isGood(answer.song, from: song))

        let (old, new) = (played(song), played(answer.song))
        try #require(old.count == new.count)
        let starts = PlaybackEvents(song: song, track: 0).barStarts
        let names = chordNames(song)
        for (was, now) in zip(old, new) where was != now {
            #expect((1...5).contains(now.bar) && now.length > was.length)
            var same = now
            same.length = was.length
            #expect(same == was)
            let end = now.start + now.length
            #expect(end <= starts[now.bar + 1])
            #expect(
                !new.contains { $0.string == now.string && $0.start > now.start && $0.start < end })
            // What is added crosses no change of chord. Soft Spot itself holds the F# of bar 2
            // into the Bm/F# it belongs to.
            let oldEnd = was.start + was.length
            let chord = names.last { $0.place < oldEnd }?.name
            #expect(!names.contains { $0.place >= oldEnd && $0.place < end && $0.name != chord })
        }
        // A second time there is nothing left to do.
        #expect(edit(answer.song, command("ring_on", 2, 6)).song == answer.song)
    }

    /// In songs without repeats, as both are here.
    private func chordNames(_ song: Song) -> [(place: Double, name: String)] {
        let starts = PlaybackEvents(song: song, track: 0).barStarts
        var names: [(place: Double, name: String)] = []
        for (bar, measure) in song.tracks[0].measures.enumerated()
        where starts.indices.contains(bar) {
            for voice in measure.voices {
                var tick = 0
                for beat in voice.beats {
                    if let name = beat.chordName {
                        names.append((starts[bar] + Double(tick) / 960, name))
                    }
                    tick += beat.ticks
                }
            }
        }
        return names.sorted { $0.place < $1.place }
    }

    @Test func ringOnStopsWhereItMust() throws {
        func thumb(_ rest: [Beat]) -> [Beat] { [beat(0, note(5, 3))] + rest }
        func held(_ song: Song, _ command: String) -> String {
            text(edit(song, command).song, voice: 1)
        }
        let ring = command("ring_on")
        // Its string is played again; a rest is filled.
        let again = thumb([beat(0), beat(0, note(5, 5)), beat(0, note(4, 0))])
        #expect(
            held(song([(melody(0, 0, 0, 0), again)]), ring)
                == "1/4 A3; 1/4 A3[tie]; 1/4 A5; 1/4 D0 A5[tie]")
        // The other voice needs the string.
        let other = [beat(-1, note(1, 0)), beat(-1, note(5, 0))]
        let plain = thumb([beat(0, note(4, 0)), beat(0, note(4, 0)), beat(0, note(4, 0))])
        #expect(held(song([(other, plain)]), ring) == "1/4 A3; 1/4 D0 A3[tie]; 1/4 D0; 1/4 D0")
        // The hand can't reach from fret 3 to fret 8.
        #expect(
            held(song([(melody(0, 7, 8, 0), plain)]), ring)
                == "1/4 A3; 1/4 D0 A3[tie]; 1/4 D0; 1/4 D0")
        // Another chord; the same name again is no change.
        var chords = melody(0, 0, 0, 0)
        chords[0].chord = Chord(named: "C")
        chords[1].chord = Chord(named: "C")
        chords[2].chord = Chord(named: "Am")
        #expect(
            held(song([(chords, plain)]), ring) == "1/4 A3; 1/4 D0 A3[tie]; 1/4 D0; 1/4 D0")
        // One string only, in either voice.
        let string = command("ring_on", string: "e")
        let high = [beat(0, note(1, 3)), beat(0, note(2, 1)), beat(-1, note(2, 0))]
        #expect(
            text(edit(song([(high, plain)]), string).song)
                == "1/4 e3; 1/4 e3[tie] B1; 1/2 e3[tie] B0")
    }

    /// The editor's own tie drops the hammer-on; held through other beats, the note still has it.
    @Test func aHeldNoteStillHammersOn() throws {
        var first = note(5, 0)
        first.effects = NoteEffects(flags1: 0x02)
        let song = song([
            (melody(0, 0, 0, 0), [beat(0, first), beat(0, note(3, 0)), beat(-1, note(5, 2))])
        ])
        for call in [
            command("ring_on"), command("hold_note", beats: [2], voice: "thumb", string: "A"),
        ] {
            let result = edit(song, call).song
            #expect(text(result, voice: 1) == "1/4 A0; 1/4 G0 A0[hammer,tie]; 1/2 A2")
            #expect(
                sounds(result).filter { $0.string == 5 }.map(\.attack) == [.plucked, .joined])
        }
    }

    // MARK: Marks

    private var plain: Song {
        song([
            (melody(3, 5, 7, 8), [beat(-1, note(5, 3), note(6, 3)), beat(-1, note(6, 0))]),
            (melody(3, 2, 0, 0), []),
        ])
    }

    @Test func addingTwiceIsAddingOnce() throws {
        let marks =
            Technique.allCases.filter {
                ![.bend, .bendRelease, .grace, .artificialHarmonic, .tappedHarmonic].contains($0)
            }.map { "\($0)" } + GuitarHit.allCases.map(\.rawValue)
        var before = plain
        // Something to hold and to join to.
        before.tracks[0].measures[0].voices[0].beats[1].notes[0].value?.fret = 3
        for mark in marks {
            let add = command("add_mark", beats: [2], voice: "melody", mark: mark)
            let once = edit(before, add)
            #expect(once.text.hasPrefix("1. add_mark: 1 done"), "\(mark): \(once.text)")
            #expect(once.song != before, "\(mark)")
            let twice = edit(once.song, add)
            #expect(twice.song == once.song, "\(mark)")
            #expect(twice.text.contains("1 already so") && twice.text.contains(nothing), "\(mark)")
            #expect(edit(before, add, add).song == once.song, "\(mark)")
            let remove = command("remove_mark", beats: [2], voice: "melody", mark: mark)
            #expect(edit(once.song, remove).song == before, "\(mark)")
            #expect(edit(before, remove).text.contains(nothing), "\(mark)")
            #expect(isGood(once.song, from: before), "\(mark)")
        }
    }

    @Test func marksThatNeedASizeOrADifferentNoteAreRefused() throws {
        for (mark, reason) in [("bend", "size"), ("grace", "size"), ("wobble", "wobble")] {
            let answer = edit(
                plain, command("add_mark", beats: [1], voice: "melody", mark: mark))
            #expect(answer.song == plain)
            #expect(answer.text.contains("refused: bar 1 beat 1: ") || mark == "wobble")
            #expect(answer.text.contains(reason), "\(answer.text)")
        }
        // Two notes: which one?
        let both = edit(plain, command("add_mark", beats: [1], voice: "thumb", mark: "accent"))
        #expect(both.song == plain && both.text.contains("say which string"))
        // A dead note has no pitch to shake: it isn't quietly made a played one.
        let dead = edit(plain, command("add_mark", beats: [1], voice: "melody", mark: "dead")).song
        let shaken = edit(dead, command("add_mark", beats: [1], voice: "melody", mark: "vibrato"))
        #expect(shaken.song == dead && shaken.text.contains("dead note"))
    }

    // MARK: Hits where no beat starts

    @Test func aHeldNoteIsSplitForAThumpAndSoundsTheSame() throws {
        func thump(_ melody: [Beat], _ thumb: [Beat] = [], beats: [Double] = [2]) -> Song {
            edit(song([(melody, thumb)]), command("add_mark", beats: beats, mark: "thump")).song
        }
        #expect(
            text(thump([beat(-2, note(1, 3))], beats: [2, 4]))
                == "1/4 e3; 1/2 e3[tie] {thump}; 1/4 e3[tie] {thump}")
        // A rest rather than a note.
        let resting = thump([beat(-2)], [beat(-2, note(6, 0))])
        #expect(text(resting) == "1/4 rest; 1/4 rest {thump}; 1/2 rest")
        #expect(text(resting, voice: 1) == "1/1 E0")
        // An empty bar gets rests that fill it.
        #expect(isGood(thump([]), from: song([([], [])])))
        #expect(text(thump([]), voice: 1).contains("rest {thump}"))
        #expect(isGood(thump([], beats: [1]), from: song([([], [])])))

        // What a note does at its end, it does at the end of its last part.
        for effects in [
            NoteEffects(flags1: 0x02), NoteEffects(slide: 0x02), NoteEffects(slide: 0x01),
            NoteEffects(slide: 0x14), NoteEffects(flags1: 0x08, flags2: 0x40),
        ] {
            var long = beat(-1, note(1, 3), note(2, 3))
            long.notes[0].effects = effects
            long.chord = Chord(named: "G")
            long.text = "slowly"
            let before = song([([long, beat(-1, note(1, 5))], [])])
            let after = thump([long, beat(-1, note(1, 5))])
            #expect(thumps(after, bar: 1) == [2])
            #expect(sounds(after) == sounds(before), "\(effects)")
            #expect(beats(after)[0].chordName == "G" && beats(after)[0].text == "slowly")
            #expect(isGood(after, from: before))
        }
        // A bend is shaped over the whole note, so that one isn't cut.
        var bent = beat(-1, note(1, 3))
        bent.notes[0].effects = NoteEffects(bend: Bend(quarterTones: 4))
        let before = song([([bent, beat(-1)], [])])
        let refused = edit(before, command("add_mark", beats: [2], mark: "thump"))
        #expect(refused.song == before && refused.text.contains("bend"))
    }

    // MARK: Notes

    @Test func aNewFretKeepsLoudnessAndMarks() throws {
        var before = plain
        before.tracks[0].measures[0].voices[0].beats[1].notes[0].dynamic = 2
        before.tracks[0].measures[0].voices[0].beats[1].notes[0].fingering = Fingering(
            left: 1, right: 2)
        before.tracks[0].measures[0].voices[0].beats[1].notes[0].effects = NoteEffects(
            flags1: 0x08, flags2: 0x40)
        let answer = edit(
            before, command("set_note", beats: [2], voice: "melody", string: "e", fret: 12))
        var expected = before
        expected.tracks[0].measures[0].voices[0].beats[1].notes[0].value?.fret = 12
        #expect(answer.song == expected)
        // A new note is as loud as its beat.
        let added = edit(
            before, command("set_note", beats: [2], voice: "melody", string: "B", fret: 0)
        ).song
        #expect(beats(added)[1].notes.map(\.dynamic) == [2, 2])
        for fret in [-1, 25, 300] {
            let refused = edit(
                before, command("set_note", beats: [2], voice: "melody", string: "e", fret: fret))
            #expect(refused.song == before && refused.text.contains("fret"), "\(refused.text)")
        }
    }

    @Test func notesAreRemovedAndHeld() throws {
        let removed = edit(
            plain, command("remove_note", beats: [1], voice: "thumb", string: "A"),
            command("remove_note", beats: [4], voice: "melody", string: "e")
        ).song
        #expect(text(removed, voice: 1) == "1/2 E3; 1/2 E0")
        #expect(text(removed).hasSuffix("1/4 rest"))
        let held = edit(plain, command("hold_note", beats: [2, 3, 4], string: "e"))
        #expect(text(held.song) == "1/4 e3; 1/4 e3[tie]; 1/4 e3[tie]; 1/4 e3[tie]")
        // Bar 2 starts with the same note, held over the bar line.
        let over = edit(
            plain, command("hold_note", 2, beats: [1], voice: "melody", string: "e")
        ).song
        #expect(text(over, bar: 2).hasPrefix("1/4 e8[tie]; "))
        let first = edit(plain, command("hold_note", beats: [1], voice: "melody", string: "e"))
        #expect(first.song == plain && first.text.contains("no note just before"))
    }

    // MARK: Lengths and beats

    @Test func severalPlacesMeanTheBarAsItWas() throws {
        let shorter = edit(
            plain, command("set_length", beats: [1, 2, 3, 4], voice: "melody", length: "1/8"),
            command("make_rest", beats: [2.5], voice: "melody")
        ).song
        #expect(text(shorter) == "1/8 e3; 1/8 e5; 1/8 e7; 1/8 rest")
        let fewer = edit(plain, command("delete_beat", beats: [1, 2], voice: "melody")).song
        #expect(text(fewer) == "1/4 e7; 1/4 e8")
        let more = edit(plain, command("insert_rest", beats: [1, 2], voice: "melody")).song
        #expect(text(more) == "1/4 rest; 1/4 e3; 1/4 rest; 1/4 e5; 1/4 e7; 1/4 e8")
        let triplets = edit(
            plain, command("set_length", beats: [2], voice: "melody", length: "1/4.t3")
        ).song
        #expect(text(triplets).contains("1/4.t3 e5"))
    }

    /// A bar that doesn't add up in the end is the assistant's to put right.
    @Test func aBarThatIsNotFullIsSaidAndNeverPasses() throws {
        let short = edit(plain, command("set_length", beats: [1], voice: "melody", length: "1/8"))
        #expect(short.text.contains("bar 1 melody: ½ beat missing"))
        let problem = AssistantTools.problem(with: short.song, madeFrom: plain, track: 0)
        #expect(problem?.contains("bar 1 melody") == true)
        let mended = edit(
            short.song, command("set_length", beats: [1.5], voice: "melody", length: "1/4."))
        #expect(!mended.text.contains("missing"))
        #expect(isGood(mended.song, from: plain))
        #expect(isGood(plain, from: plain))
        // Nothing but this track may change.
        var other = plain
        other.header.tempo = 7
        #expect(!isGood(other, from: plain))
    }

    @Test func placesInTripletsAreFoundAsTheyAreWritten() throws {
        let three = [0, 2, 3].map { Beat(duration: 1, tuplet: 3, notes: [note(1, $0)]) }
        let song = song([(three + [beat(0, note(1, 5)), beat(-1, note(1, 7))], [])])
        for place in [1.333, 1.33, 1.3333333] {
            let answer = edit(
                song, command("add_mark", beats: [place], voice: "melody", mark: "accent"))
            #expect(text(answer.song).contains("1/8t3 e2[accent]"), "\(place)")
        }
    }

    // MARK: What goes with a beat

    @Test func whatIsStoredOnABeatIsNotLostUnsaid() throws {
        var bars = melody(3, 5, 7, 8)
        bars[1].chord = Chord(named: "Em7")
        bars[1].text = "softly"
        var song = song([(bars, [])], words: "a b c d")
        let deleted = edit(song, command("delete_beat", beats: [2], voice: "melody"))
        for part in ["bar 1 beat 2", "Em7", "softly", "“b”"] {
            #expect(deleted.text.contains(part), "\(deleted.text)")
        }
        #expect(!deleted.text.contains("⌘"))
        let resting = edit(song, command("make_rest", beats: [3], voice: "melody"))
        #expect(resting.text.contains("“c”"))
        // A tempo change isn't in the text the assistant reads, so it can't mean to delete it.
        song.tracks[0].measures[0].voices[0].beats[1].mixTableChange = try load(
            "Fixtures/generated/techniques.gp5"
        ).tracks[0].measures.flatMap(\.voices).flatMap(\.beats).compactMap(\.mixTableChange).first
        let kept = edit(song, command("delete_beat", beats: [2], voice: "melody"))
        #expect(kept.song == song && kept.text.contains("tempo"))
    }

    // MARK: Refused

    @Test func aRefusedCommandSaysWhyAndTheOthersRun() throws {
        let answer = edit(
            plain, command("add_mark", beats: [1], voice: "melody", mark: "accent"),
            command("dance"), command("remove_note", 1, 2, beats: [1], voice: "thumb", string: "A"),
            command("add_mark", beats: [2], voice: "melody", mark: "accent"))
        let lines = answer.text.split(separator: "\n").map(String.init)
        try #require(lines.count >= 4)
        #expect(lines[0] == "1. add_mark: 1 done")
        #expect(lines[1].hasPrefix("2. dance: refused: ") && lines[1].contains("no command"))
        #expect(lines[2].hasPrefix("3. remove_note: 1 done; refused: bar 2 beat 1: "))
        #expect(lines[3] == "4. add_mark: 1 done")
        #expect(text(answer.song).hasPrefix("1/4 e3[accent]; 1/4 e5[accent]; "))
        #expect(answer.text.contains("\nbar 1 (4/4)\n  melody: @1 1/4 e3[accent]=G4; "))
        #expect(!answer.text.contains("\nbar 2 "))
    }

    /// What is refused halfway leaves nothing behind.
    @Test func aRefusedPlaceChangesNothing() throws {
        // An empty bar would be filled with rests first, but no length ends on beat 1.7.
        let empty = song([([], [])])
        let hit = edit(empty, command("add_mark", beats: [1.7], mark: "thump"))
        #expect(hit.text.contains("refused: bar 1 beat 1.7: "), "\(hit.text)")
        #expect(hit.song == empty)
    }

    @Test func aHitThatGoesWithItsBeatIsSaid() throws {
        let hit = edit(plain, command("add_mark", beats: [2], voice: "melody", mark: "thump")).song
        let deleted = edit(hit, command("delete_beat", beats: [2], voice: "melody"))
        #expect(thumps(deleted.song, bar: 1) == [])
        #expect(deleted.text.contains("thump"), "\(deleted.text)")
    }

    @Test func commandsThatMakeNoSenseAreRefused() throws {
        let good = command("add_mark", beats: [1], voice: "melody", mark: "accent")
        for (command, reason) in [
            (command("add_mark", 0, beats: [1], mark: "thump"), "no bar 0"),
            (command("add_mark", 1, 3, beats: [1], mark: "thump"), "no bar 3"),
            (command("ring_on", 2, 1), "comes before"),
            (command("ring_on", .min, .max), "no bar"),
            (command("add_mark", mark: "thump"), "which beats"),
            (command("add_mark", beats: [5], mark: "thump"), "beat 5"),
            (command("add_mark", beats: [0.5], mark: "thump"), "beat 0.5"),
            (command("add_mark", beats: [1e300], mark: "thump"), "beat"),
            (command("add_mark", beats: [1], voice: "melody"), "which mark"),
            (command("add_mark", beats: [1], voice: "soprano", mark: "accent"), "soprano"),
            (command("set_note", beats: [1], voice: "melody", string: "Q", fret: 1), "Q"),
            (command("set_note", beats: [1], voice: "melody", fret: 1), "which string"),
            (command("set_note", beats: [1], voice: "melody", string: "e"), "which fret"),
            (command("set_length", beats: [1], voice: "melody"), "which length"),
            (command("set_length", beats: [1], voice: "melody", length: "1/5"), "1/5"),
            (command("set_length", beats: [1.7], voice: "melody", length: "1/8"), "no beat"),
            // Both voices have a beat there.
            (command("make_rest", beats: [1]), "which voice"),
        ] {
            let answer = edit(plain, command, good)
            #expect(answer.text.contains("refused: "), "\(command)")
            #expect(answer.text.contains(reason), "\(answer.text)")
            #expect(answer.song == edit(plain, good).song, "\(command)")
            #expect(edit(plain, command).text.contains(nothing), "\(command)")
        }
    }

    @Test func callsThatCanNotBeReadAreRefused() throws {
        let one = command("add_mark", beats: [1], mark: "thump")
        func run(_ name: String, _ arguments: String) -> String {
            let answer = AssistantTools.run(name, arguments: arguments, on: plain, track: 0)
            #expect(answer.song == plain)
            return answer.text
        }
        let many = Array(repeating: one, count: 501).joined(separator: ",")
        #expect(run("edit_song", "{\"commands\": [\(many)]}").contains("500"))
        #expect(run("edit_song", "{\"commands\": []}").contains(nothing))
        for (name, arguments, reason) in [
            ("edit_song", "", "JSON"), ("edit_song", "{\"commands\": [", "JSON"),
            ("edit_song", "{}", "commands"),
            ("edit_song", "{\"commands\": [{\"op\": \"ring_on\"}]}", "from_bar"),
            (
                "edit_song", "{\"commands\": [{\"op\": \"ring_on\", \"from_bar\": \"two\"}]}",
                "from_bar"
            ),
            ("rewrite_bars", "{\"bars\": [{}]}", "bar"), ("save_file", "{}", "save_file"),
        ] {
            let text = run(name, arguments)
            #expect(text.hasPrefix("REFUSED, nothing changed: "), "\(arguments)")
            #expect(text.contains(reason), "\(text)")
        }
        // Fields a model leaves out are the same as null.
        let short = "{\"commands\": [{\"op\": \"ring_on\", \"from_bar\": 1}]}"
        #expect(
            AssistantTools.run("edit_song", arguments: short, on: plain, track: 0).text
                .hasPrefix("1. ring_on: "))
        let bass = AssistantTools.run(
            "edit_song", arguments: "{\"commands\": [\(one)]}",
            on: try load("Fixtures/generated/structure.gp5"), track: 1)
        #expect(bass.text.hasPrefix("REFUSED, nothing changed: "))
    }

    // MARK: Rewriting

    @Test func rewriteBarsAnswersToo() throws {
        func run(_ bars: String) -> AssistantTools.Answer {
            AssistantTools.run(
                "rewrite_bars", arguments: "{\"bars\": [\(bars)]}", on: plain, track: 0)
        }
        let done = run("{\"bar\": 2, \"melody\": null, \"thumb\": \"1/1 A3 {chord C}\"}")
        #expect(text(done.song, bar: 2, voice: 1) == "1/1 A3 {chord C}")
        #expect(done.text.contains("bar 2 (4/4)\n  melody: "))
        let refused = run("{\"bar\": 2, \"melody\": \"1/4 e0\", \"thumb\": null}")
        #expect(refused.song == plain)
        #expect(refused.text.hasPrefix("REFUSED, nothing changed: bar 2 melody: 3 beats missing"))
        #expect(run("{\"bar\": 2, \"melody\": null, \"thumb\": null}").text == nothing)
    }

    /// A long answer would cost more than it tells.
    @Test func onlyTheFirstChangedBarsAreSentBack() throws {
        let song = try load(Self.softSpot)
        let text = edit(song, command("add_mark", 1, 89, beats: [2], mark: "thump")).text
        #expect(text.split(separator: "\n").count { $0.hasPrefix("bar ") } == 8)
        #expect(text.contains("81 more bars changed: 9–89"))
    }
}
