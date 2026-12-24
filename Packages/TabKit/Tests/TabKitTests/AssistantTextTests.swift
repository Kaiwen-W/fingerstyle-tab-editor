import Foundation
import Testing

@testable import TabKit

/// The song as text for the assistant, and rewritten bars read back into it (S9.1).
@Suite struct AssistantTextTests {
    // MARK: Songs to work on

    private func load(_ path: String) throws -> Song { try GP5.read(Array(RepoFiles.data(path))) }

    private func note(_ string: Int, _ fret: Int8, kind: UInt8 = 1) -> Note {
        Note(string: string, value: NoteValue(kind: kind, fret: fret), dynamic: 5)
    }

    /// Duration as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver.
    private func beat(_ duration: Int8, _ notes: Note...) -> Beat {
        Beat(status: notes.isEmpty ? 2 : nil, duration: duration, notes: notes)
    }

    /// Four crotchets on the high e string.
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

    // MARK: Text and back

    /// What `SongText` wrote, as the assistant would send it. A voice with no line has nothing.
    private func rewrites(from text: String) throws -> [BarRewrite] {
        var result: [BarRewrite] = []
        for line in text.split(separator: "\n").map(String.init) {
            if line.hasPrefix("bar ") {
                let number = Int(line.dropFirst(4).prefix(while: \.isNumber))
                result.append(BarRewrite(bar: try #require(number), melody: "", thumb: ""))
                continue
            }
            guard var last = result.popLast() else { continue }
            if line.hasPrefix("  melody: ") { last.melody = String(line.dropFirst(10)) }
            if line.hasPrefix("  thumb: ") { last.thumb = String(line.dropFirst(9)) }
            result.append(last)
        }
        return result
    }

    private func rewritten(
        _ song: Song, bar: Int = 1, melody: String? = nil, thumb: String? = nil
    ) throws -> Song {
        try BarText.rewrite(
            [BarRewrite(bar: bar, melody: melody, thumb: thumb)], in: song, track: 0
        ).song
    }

    /// Why this can't be done; nil, and a failed test, when it can.
    private func refusal(
        _ song: Song, _ bars: BarRewrite..., track: Int = 0,
        at location: SourceLocation = #_sourceLocation
    ) -> String? {
        do throws(AssistantRefusal) {
            _ = try BarText.rewrite(bars, in: song, track: track)
            Issue.record("not refused", sourceLocation: location)
            return nil
        } catch { return error.description }
    }

    private func bar(_ number: Int, _ song: Song) -> String {
        SongText.bars(number...number, of: song, track: 0)
    }

    private func isKept(_ song: Song) throws -> Bool { try GP5.read(GP5.write(song)) == song }

    // MARK: Every bar comes back equal

    @Test(arguments: RepoFiles.allFixtures) func everyBarComesBackEqual(_ path: String) throws {
        let song = try load(path)
        let bytes = Array(try RepoFiles.data(path))
        for guitar in SongOverview(song, fileName: "").guitarTracks {
            let track = guitar.trackIndex
            let count = song.measureHeaders.count
            for number in 1...count {
                let text = SongText.bars(number...number, of: song, track: track)
                let bars = try rewrites(from: text)
                try #require(bars.map(\.bar) == [number])
                let result = try BarText.rewrite(bars, in: song, track: track)
                #expect(result.song == song, "bar \(number)")
                #expect(result.lost.isEmpty, "bar \(number)")
            }
            let all = try rewrites(from: SongText.song(song, track: track))
            #expect(all.map(\.bar) == Array(1...count))
            let result = try BarText.rewrite(all, in: song, track: track)
            #expect(result.song == song)
            #expect(try GP5.write(result.song) == bytes)
        }
    }

    /// The assistant may leave these out.
    @Test(arguments: RepoFiles.allFixtures)
    func placesAndPitchesMayBeLeftOut(_ path: String) throws {
        let song = try load(path)
        let full = SongText.song(song, track: 0)
        let short = full.replacing(#/@[\d.]+ /#, with: "").replacing(#/=[A-G]#?-?\d/#, with: "")
        let bars = try rewrites(from: short)
        #expect(bars.count == song.measureHeaders.count)
        #expect(try BarText.rewrite(bars, in: song, track: 0).song == song)
    }

    @Test func theFretUnderADeadNoteIsKept() throws {
        let song = try load("Fixtures/generated/techniques.gp5")
        let old = beats(song, bar: 3)
        try #require(old[0].notes[0].value == NoteValue(kind: 3, fret: 5))
        #expect(bar(3, song).contains("Gx"))
        // Another beat of the bar changes; this one doesn't.
        let result = try rewritten(song, bar: 3, melody: "1/4 Gx; 1/4 rest; 1/4 G7; 1/4 G5")
        let new = beats(result, bar: 3)
        #expect(new[0] == old[0])
        #expect(new[1].status == 2 && new[1].notes.isEmpty)
        #expect(new[2].notes[0].value?.fret == 7)
        #expect(new[3] == old[3])
        // A note made dead keeps its fret underneath, as in the editor.
        let dead = try rewritten(
            self.song([(melody(3, 5, 7, 8), [])]), melody: "1/4 e3; 1/4 ex; 1/4 e7; 1/4 e8")
        #expect(beats(dead)[1].notes[0].value == NoteValue(kind: 3, fret: 5))
    }

    // MARK: What the text says

    /// The form in plans/ai-assistant/tested-prompt.md, with pitches as shapes (no capo).
    @Test func softSpotIsWrittenInTheTestedForm() throws {
        let song = try load("gp5-examples/soft-spot.gp5")
        let lines = bar(2, song).split(separator: "\n").map(String.init)
        try #require(lines.count == 3)
        #expect(lines[0] == "bar 2 (4/4)")
        #expect(
            lines[1]
                == "  melody: @1 1/8 e3[legatoSlide]=G4; @1.5 1/8 e5=A4; @2 1/8 e5[tie]=A4; "
                + "@2.5 1/8 e2=F#4; @3 1/8 B2[hammer]=C#4; @3.5 1/8 B3=D4; @4 1/4 B0=B3")
        #expect(
            lines[2].hasPrefix(
                "  thumb: @1 1/8 E3=G2 {chord Gadd9}; @1.5 1/8 D0=D3 E3[tie]=G2 {letRing}; "))
        #expect(bar(1, song).hasPrefix("bar 1 (4/4) section \"Intro\"\n"))
    }

    @Test func theTopTellsTheKeyCapoTuningAndTempo() throws {
        let song = try load("gp5-examples/soft-spot.gp5")
        let top = SongText.song(song, track: 0).prefix { $0 != "@" }
        for part in [
            "Title: Soft Spot — keshi\n", "Tempo: 106 bpm", "before the capo): G major",
            "Capo: 4", "E2 A2 D3 G3 B3 E4", "Bars: 89",
        ] {
            #expect(top.contains(part), "\(part)")
        }
    }

    @Test func repeatsEndingsAndKeysAreWrittenWithTheirBar() throws {
        let song = try load("Fixtures/generated/structure.gp5")
        let text = SongText.song(song, track: 0)
        #expect(text.contains("\nbar 2 (4/4) repeat-start\n"))
        #expect(text.contains("\nbar 3 (4/4) repeat-end x3 ending 1\n"))
        #expect(text.contains("\nbar 4 (4/4) ending 2\n"))
        #expect(text.contains("\nbar 5 (3/4) key D major\n"))
    }

    @Test func harmonicsAreWrittenAsTheySound() throws {
        var beat = beat(-2, note(3, 7))
        beat.notes[0].effects = NoteEffects(harmonic: .natural)
        // A third of the string: an octave and a fifth above open G.
        #expect(bar(1, song([([beat], [])])).contains("G7[naturalHarmonic]=D5"))
    }

    @Test func nothingTellsWhoMadeTheTabOrWhereItIs() throws {
        var song = try load("gp5-examples/soft-spot.gp5")
        let secret = "Zebedee"
        song.header.subtitle = secret
        song.header.album = secret
        song.header.words = secret
        song.header.music = secret
        song.header.copyright = secret
        song.header.tab = secret
        song.header.instructions = secret
        song.header.notice = [secret]
        song.tracks[0].name = secret
        #expect(SongText.song(song, track: 0).contains("bar 89"))
        #expect(!SongText.song(song, track: 0).contains(secret))
        song.header.title = ""
        #expect(SongText.song(song, track: 0).hasPrefix("Title: Untitled — keshi\n"))
        for path in RepoFiles.allFixtures {
            let song = try load(path)
            let text = SongText.song(song, track: 0)
            #expect(text.contains("bar 1 "))
            #expect(!text.contains("gp5") && !text.contains("/Users"))
            for hidden in [song.header.tab, song.header.copyright] where !hidden.isEmpty {
                #expect(!text.contains(hidden))
            }
        }
    }

    // MARK: Refused, and nothing changes

    private var plain: Song {
        song([
            (melody(0, 2, 3, 5), [beat(-1, note(5, 3)), beat(-1, note(6, 3))]),
            ([beat(0, note(1, 5, kind: 2))] + melody(3, 2, 0), []),
        ])
    }

    @Test(arguments: [
        ("1/4 e0; 1/4 e2; 1/4 e3", "1 beat missing"),
        ("1/4 e0; 1/4 e2; 1/4 e3; 1/4 e5; 1/8 e5", "½ beat too long"),
        ("1/8t3 e0; 1/8t3 e2; 1/4 e3; 1/2 e5", "⅓ beat missing"),
        ("1/4 e0[tie]; 1/4 e2; 1/4 e3; 1/4 e5", "just before"),
        ("1/4 e0; 1/4 rest; 1/4 e0[tie]; 1/4 e5", "just before"),
        ("1/4 e0; 1/4 e2; 1/4 e3[tie]; 1/4 e5", "fret 2"),
        ("1/4 ex; 1/4 e0[tie]; 1/4 e3; 1/4 e5", "dead"),
        ("1/4 e0 e3; 1/4 e2; 1/4 e3; 1/4 e5", "two notes on the e string"),
        ("1/4 A5; 1/4 e2; 1/4 e3; 1/4 e5", "both voices play the A string"),
        ("1/4 A3; 1/4 e2; 1/4 e3; 1/4 e5", "both voices play the A string"),
        ("1/4 e25; 1/4 e2; 1/4 e3; 1/4 e5", "highest fret (24)"),
        ("1/4 e-1; 1/4 e2; 1/4 e3; 1/4 e5", "e-1"),
        ("1/4 e999999999999999999999; 1/4 e2; 1/4 e3; 1/4 e5", "e999"),
        ("1/4 e0[wobble]; 1/4 e2; 1/4 e3; 1/4 e5", "wobble"),
        ("1/4 e0 {sparkle}; 1/4 e2; 1/4 e3; 1/4 e5", "sparkle"),
        ("1/4 e0 {chord F♯m}; 1/4 e2; 1/4 e3; 1/4 e5", "♯"),
        ("1/4 e0 {text \"C♯\"}; 1/4 e2; 1/4 e3; 1/4 e5", "♯"),
        ("1/4 e0 {text \"\(String(repeating: "a", count: 256))\"}; 1/4 e2; 1/4 e3; 1/4 e5", "255"),
        ("1/4 e0 {text \"(T)\"}; 1/4 e2; 1/4 e3; 1/4 e5", "thump"),
        ("1/3 e0; 1/4 e2; 1/4 e3; 1/4 e5", "1/3"),
        ("1/4t4 e0; 1/4 e2; 1/4 e3; 1/4 e5", "1/4t4"),
        ("1/4 H0; 1/4 e2; 1/4 e3; 1/4 e5", "H0"),
        ("1/4 e0[vibrato; 1/4 e2; 1/4 e3; 1/4 e5", "]"),
        ("1/4 e0 {letRing; 1/4 e2; 1/4 e3; 1/4 e5", "}"),
        ("1/4 e0 {text \"oh; 1/4 e2; 1/4 e3; 1/4 e5", "quotation mark"),
        ("1/4 rest e0; 1/4 e2; 1/4 e3; 1/4 e5", "rest"),
        // Marks that can't be there, or whose size the text can't give.
        ("1/4 B0[hammer]; 1/4 e2; 1/4 e3; 1/4 e5", "join"),
        ("1/4 e0[accent,heavyAccent]; 1/4 e2; 1/4 e3; 1/4 e5", "together"),
        ("1/4 rest {letRing}; 1/4 e2; 1/4 e3; 1/4 e5", "rest"),
        ("1/4 e0[bend]; 1/4 e2; 1/4 e3; 1/4 e5", "bend"),
        ("1/4 e0[grace]; 1/4 e2; 1/4 e3; 1/4 e5", "grace"),
        // Bar 2 starts by holding this bar's last note.
        ("1/4 e0; 1/4 e2; 1/4 e3; 1/4 rest", "bar 2"),
        ("1/4 e0; 1/4 e2; 1/4 e3; 1/4 e7", "bar 2"),
    ])
    func isRefused(_ melody: String, _ reason: String) throws {
        let message = try #require(refusal(plain, BarRewrite(bar: 1, melody: melody)))
        #expect(message.contains(reason), "\(message)")
        // Every reason says where.
        #expect(message.contains("bar 1") || message.contains("bar 2"), "\(message)")
    }

    @Test func barsThatAreNotThereAreRefused() throws {
        for number in [0, -1, 3, .max, .min] {
            let message = refusal(plain, BarRewrite(bar: number, melody: ""))
            #expect(message?.contains("no bar \(number)") == true)
        }
        let twice = refusal(plain, BarRewrite(bar: 1, melody: ""), BarRewrite(bar: 1, thumb: ""))
        #expect(twice?.contains("bar 1") == true)
    }

    @Test func oneBadBarRefusesTheWholeCall() throws {
        let good = BarRewrite(bar: 1, melody: "1/4 e7; 1/4 e2; 1/4 e3; 1/4 e5")
        #expect(try BarText.rewrite([good], in: plain, track: 0).song != plain)
        let message = refusal(plain, good, BarRewrite(bar: 2, melody: "1/4 e0"))
        #expect(message?.contains("bar 2") == true)
    }

    @Test func onlyTheGuitarTracksTheAppShowsAreRewritten() throws {
        let song = try load("Fixtures/generated/structure.gp5")
        #expect(refusal(song, BarRewrite(bar: 1, melody: "1/1 e0"), track: 1) != nil)
        #expect(refusal(song, BarRewrite(bar: 1, melody: "1/1 e0"), track: 7) != nil)
    }

    /// The text doesn't show a tempo change, so it can't be taken away by mistake.
    @Test func aBeatWithATempoChangeStays() throws {
        let song = try load("Fixtures/generated/techniques.gp5")
        let old = beats(song, bar: 10)
        let index = try #require(old.firstIndex { $0.mixTableChange != nil })
        let place = index + 1
        let message = refusal(song, BarRewrite(bar: 10, melody: ""))
        #expect(message?.contains("bar 10 melody") == true)
        #expect(message?.contains("beat \(place)") == true)
        let rests = Array(repeating: "1/4 rest", count: 4).joined(separator: "; ")
        let result = try rewritten(song, bar: 10, melody: rests)
        #expect(beats(result, bar: 10)[index].mixTableChange == old[index].mixTableChange)
    }

    // MARK: What stays

    @Test func rewritingOneBarLeavesTheRestAlone() throws {
        let song = try load("gp5-examples/soft-spot.gp5")
        let text = try #require(rewrites(from: bar(2, song)).first?.melody)
        let changed = text.replacing("e2=F#4", with: "e3")
        try #require(changed != text)
        let result = try rewritten(song, bar: 2, melody: changed)
        var expected = song
        expected.tracks[0].measures[1].voices[0].beats[3].notes[0].value?.fret = 3
        #expect(result == expected)
        #expect(try isKept(result))
    }

    @Test func otherTracksStayEqual() throws {
        let song = try load("Fixtures/generated/structure.gp5")
        let result = try rewritten(song, melody: "1/1 e3 {letRing}", thumb: "1/2 E0; 1/2 E2")
        #expect(beats(result).count == 1 && beats(result, voice: 1).count == 2)
        #expect(result.tracks[1] == song.tracks[1])
        #expect(result.measureHeaders == song.measureHeaders && result.header == song.header)
        #expect(Array(result.tracks[0].measures[1...]) == Array(song.tracks[0].measures[1...]))
        #expect(try isKept(result))
    }

    /// Everything stored on the first beat but its fret, its length and a mark.
    @Test func beatsThatStayKeepWhatTheTextDoesNotShow() throws {
        var full = beat(0, note(1, 3), note(2, 3))
        full.chord = Chord(named: "Em7")
        full.text = "softly"
        full.unknownFlag = true
        full.displayFlags = 0x0802
        full.breakSecondary = 1
        full.effects = BeatEffects(pickStroke: 1)
        full.mixTableChange = try load("Fixtures/generated/techniques.gp5").tracks[0].measures
            .flatMap(\.voices).flatMap(\.beats).compactMap(\.mixTableChange).first
        try #require(full.mixTableChange != nil)
        full.notes[0].dynamic = 2
        full.notes[0].fingering = Fingering(left: 3, right: 2)
        full.notes[0].durationPercent = 0.5
        full.notes[0].flags2 = 0x02
        full.notes[0].effects = NoteEffects(tremoloPicking: 2, trill: Trill(fret: 5, period: 1))
        let song = song([([full] + melody(5, 7, 8), [])])

        // Its chord name and text are left out.
        let result = try rewritten(
            song, melody: "1/8 e4[vibrato] B3; 1/8 e5; 1/4 e5; 1/4 e7; 1/4 e8")
        var expected = full
        expected.duration = 1
        expected.notes[0].value?.fret = 4
        expected.notes[0].effects?.flags2 = 0x40
        #expect(beats(result)[0] == expected)
        #expect(Array(beats(result)[2...]) == Array(beats(song)[1...]))
        #expect(try isKept(result))
        // Written differently, they change.
        let renamed = try rewritten(
            song,
            melody: "1/4 e3 B3 {chord G/B, text \"loud, now\"}; 1/4 e5; 1/4 e7; 1/4 e8")
        #expect(beats(renamed)[0].chordName == "G/B")
        #expect(beats(renamed)[0].text == "loud, now")
        #expect(beats(renamed)[0].mixTableChange == full.mixTableChange)
        // Empty, they go.
        let bare = try rewritten(
            song, melody: "1/4 e3 B3 {chord \"\", text \"\"}; 1/4 e5; 1/4 e7; 1/4 e8")
        #expect(beats(bare)[0].chord == nil && beats(bare)[0].text == nil)
    }

    @Test func wordsStayUnderTheirNotes() throws {
        let song = song(
            [(melody(0, 2, 3, 5), []), (melody(3, 2, 0, 0), [])], words: "a b c d e f g h")
        // One note more in bar 1: it has no word, and none after it moves.
        let more = try BarText.rewrite(
            [BarRewrite(bar: 1, melody: "1/8 e0; 1/8 e1; 1/4 e2; 1/4 e3; 1/4 e5")], in: song,
            track: 0)
        #expect(words(more.song) == ["a", "_", "b", "c", "d", "e", "f", "g", "h"])
        #expect(more.lost.isEmpty)
        // Two notes fewer: their words go with them, and that is said.
        let fewer = try BarText.rewrite(
            [BarRewrite(bar: 1, melody: "1/2 e0; 1/4 rest; 1/4 e5")], in: song, track: 0)
        #expect(words(fewer.song) == ["a", "d", "e", "f", "g", "h"])
        #expect(fewer.lost.count == 2)
        #expect(fewer.lost.first?.contains("bar 1 melody beat 2") == true)
        #expect(fewer.lost.first?.contains("“b”") == true)
        #expect(try isKept(fewer.song))
    }

    private func words(_ song: Song) -> [String] {
        let words = song.lyricWords(track: 0)
        return song.lyricNotes(track: 0).map { note in
            words.first { $0.note == note }?.text ?? "_"
        }
    }

    @Test func aChordNameOrTextThatGoesWithItsBeatIsReported() throws {
        var bars = melody(0, 2, 3, 5)
        bars[1].chord = Chord(named: "Em7")
        bars[2].text = "slower"
        let result = try BarText.rewrite(
            [BarRewrite(bar: 1, melody: "1/1 e0")], in: song([(bars, [])]), track: 0)
        #expect(result.lost.count == 2)
        #expect(result.lost.first?.contains("beat 2") == true)
        #expect(result.lost.first?.contains("Em7") == true)
        #expect(result.lost.last?.contains("slower") == true)
    }

    @Test func onlyWhatIsReallyGoneIsReported() throws {
        var bars = melody(0, 2, 3, 5)
        bars[0].chord = Chord(named: "Em7")
        bars[1].chord = Chord(named: "Em7")
        let song = song([(bars, [beat(-2, note(6, 0))])])
        // One of two names that are the same.
        let one = try BarText.rewrite(
            [BarRewrite(bar: 1, melody: "1/2 e0; 1/2 e3")], in: song, track: 0)
        #expect(one.lost == ["bar 1 melody beat 2: the chord name “Em7” went with its beat"])
        // Moved to the other voice.
        let moved = try BarText.rewrite(
            [
                BarRewrite(
                    bar: 1, melody: "1/2 e0; 1/2 e3", thumb: "1/4 E0; 1/2. D2 {chord Em7}")
            ], in: song, track: 0)
        #expect(moved.lost.isEmpty)
    }

    /// Every bar of the real songs, changed three ways. Some are refused (the next bar holds the
    /// note that would go); the others change that voice of that bar, and nothing else.
    @Test(arguments: RepoFiles.realExamples)
    func whateverIsRewrittenTheRestStaysEqual(_ path: String) throws {
        let song = try load(path)
        var done = 0
        for number in 1...song.measureHeaders.count {
            let old = try #require(rewrites(from: bar(number, song)).first)
            let higher = old.melody?.replacing(#/ e(\d+)/#) { " e\((Int($0.1) ?? 0) + 1)" }
            let rests = Array(
                repeating: "1/4 rest", count: Int(song.timeSignature(ofBar: number - 1).numerator))
            for (voice, text) in [(0, higher), (0, rests.joined(separator: ";")), (1, "")] {
                let new = BarRewrite(
                    bar: number, melody: voice == 0 ? text : nil, thumb: voice == 1 ? text : nil)
                guard let result = try? BarText.rewrite([new], in: song, track: 0) else { continue }
                done += result.song == song ? 0 : 1
                #expect(BarCheck(song: result.song, track: 0) == BarCheck(song: song, track: 0))
                #expect(try isKept(result.song), "bar \(number)")
                var back = result.song
                back.tracks[0].measures[number - 1].voices[voice] =
                    song.tracks[0].measures[number - 1].voices[voice]
                #expect(back == song, "bar \(number)")
            }
        }
        #expect(done > 2 * song.measureHeaders.count, "\(done)")
    }

    // MARK: What changes

    @Test func marksAreSetAndTakenOff() throws {
        var bars = melody(3, 5, 7, 8)
        bars[0].notes[0].effects = NoteEffects(flags1: 0x02)
        bars[0].text = "(T)"
        bars[1].effects = BeatEffects(stroke: Stroke(down: 0, up: 2))
        bars[2].notes[0].effects = NoteEffects(bend: Bend(quarterTones: 6))
        bars[3].notes[0].effects = NoteEffects(bend: Bend(quarterTones: 6))
        let song = song([(bars, [])])
        let result = try rewritten(
            song,
            melody: "1/4 e3[legatoSlide,accent] {knock}; 1/4 e5 {rolledUp, letRing}; 1/4 e7; "
                + "1/4 e8[bendRelease] {wideVibrato}")
        #expect(
            bar(1, result).contains(
                "@1 1/4 e3[legatoSlide,accent]=G4 {knock}; "
                    + "@2 1/4 e5=A4 {letRing, rolledUp}; @3 1/4 e7=B4; "
                    + "@4 1/4 e8[bendRelease]=C5 {wideVibrato}"))
        #expect(beats(result)[2].notes[0].effects == nil)
        // The bend keeps its size.
        #expect(beats(result)[3].notes[0].effects?.bend?.shape?.quarterTones == 6)
        #expect(try isKept(result))
    }

    @Test func notesAreHeldAndPlayedAgain() throws {
        let song = plain
        let held = try rewritten(song, thumb: "1/4 A3; 1/4 A3[tie]; 1/2 E3")
        #expect(beats(held, voice: 1)[1].notes[0].value == NoteValue(kind: 2, fret: 3))
        // Held over the bar line, both bars in one call.
        let over = try BarText.rewrite(
            [
                BarRewrite(bar: 1, melody: "1/4 e0; 1/4 e2; 1/4 e3; 1/4 e7"),
                BarRewrite(bar: 2, melody: "1/4 e7[tie]; 1/4 e3; 1/4 e2; 1/4 e0"),
            ], in: song, track: 0
        ).song
        #expect(bar(2, over).contains("@1 1/4 e7[tie]=B4"))
        let again = try rewritten(song, bar: 2, melody: "1/4 e5; 1/4 e3; 1/4 e2; 1/4 e0")
        #expect(beats(again, bar: 2)[0].notes[0].value == NoteValue(kind: 1, fret: 5))
        #expect(try isKept(over) && isKept(again))
    }

    @Test func notesBecomeRestsAndRestsNotes() throws {
        var bars = [beat(0, note(1, 3)), beat(0), beat(-1, note(1, 5))]
        bars[0].notes[0].effects = NoteEffects(flags1: 0x08)
        bars[0].effects = BeatEffects(stroke: Stroke(down: 0, up: 2))
        let result = try rewritten(song([(bars, [])]), melody: "1/4 rest; 1/4 e2 B1; 1/2 e5")
        #expect(beats(result)[0] == Beat(status: 2, duration: 0))
        #expect(beats(result)[1].status == nil)
        #expect(beats(result)[1].notes.map(\.string) == [1, 2])
        // As loud as the notes around them.
        #expect(beats(result)[1].notes.map(\.dynamic) == [5, 5])
    }

    @Test func aVoiceIsFilledOrEmptied() throws {
        let filled = try rewritten(.blank(), melody: "1/1 e0", thumb: "1/2 E0; 1/4. A2; 1/8 A0;")
        #expect(bar(1, filled).contains("thumb: @1 1/2 E0=E2; @3 1/4. A2=B2; @4.5 1/8 A0=A2"))
        #expect(try isKept(filled))
        let emptied = try rewritten(filled, thumb: " ")
        #expect(beats(emptied, voice: 1).isEmpty)
        #expect(beats(emptied) == beats(filled))
        // An empty beat Guitar Pro wrote there may carry something.
        var empty = Beat(status: 0)
        empty.text = "Fade"
        let kept = try rewritten(song([([empty], [])]), melody: "1/2 e0; 1/2 e3")
        #expect(beats(kept).count == 2)
        #expect(beats(kept)[0].text == "Fade")
        #expect(beats(kept)[0].status == nil)
    }

    @Test func tripletsAddUp() throws {
        let result = try rewritten(
            plain,
            melody: "1/8t3 e0; 1/8t3 e2; 1/8t3 e3; 1/16t7 e0; 1/16t7 e0; 1/16t7 e0; "
                + "1/16t7 e0; 1/16t7 e0; 1/16t7 e0; 1/16t7 e0; 1/4 e2; 1/4 e5")
        #expect(bar(1, result).contains("@1.333 1/8t3 e2=F#4; @1.667 1/8t3 e3=G4; @2 1/16t7"))
        #expect(bar(1, result).contains("@3 1/4 e2=F#4; @4 1/4 e5=A4"))
    }

    /// A bar that didn't add up in the file can still be worked on; it needn't be repaired.
    @Test func aBarThatNeverAddedUpMayStayAsLongAsItWas() throws {
        let song = song([(melody(0, 2, 3), [])])
        let result = try rewritten(song, melody: "1/4 e0; 1/4 e2; 1/4 e5")
        #expect(beats(result)[2].notes[0].value?.fret == 5)
        _ = try rewritten(song, melody: "1/4 e0; 1/4 e2; 1/2 e5")
        #expect(refusal(song, BarRewrite(bar: 1, melody: "1/4 e0; 1/4 e2")) != nil)
    }

    /// Punctuation of the format inside a text or a name.
    @Test func anyTextComesBack() throws {
        for words in [
            "a \"b\"; {c}, [d] = \\ @2", "two\r\nlines", " spaced ", "chord X", "“quoted” é",
            "(T) (T)", "C7", "C7(b9,#11)",
        ] {
            var bars = melody(0, 2, 3, 5)
            bars[0].text = words
            bars[1].chord = Chord(named: words)
            var song = song([(bars, [])])
            song.measureHeaders[0].marker = Marker(
                title: words, color: Color(red: 0, green: 0, blue: 0))
            let text = bar(1, song)
            #expect(text.split(whereSeparator: \.isNewline).count == 2, "\(words)")
            let same = try BarText.rewrite(rewrites(from: text), in: song, track: 0)
            #expect(same.song == song, "\(words)")
            #expect(same.lost.isEmpty)
        }
        let result = try rewritten(
            plain,
            melody: "1/4 e0 {thump, chord \"C7(b9,#11)\", text \"say \\\"oh\\\"; go\"}; "
                + "1/4 e2; 1/4 e3; 1/4 e5")
        #expect(beats(result)[0].chordName == "C7(b9,#11)")
        #expect(beats(result)[0].text == "(T) say \"oh\"; go")
    }
}
