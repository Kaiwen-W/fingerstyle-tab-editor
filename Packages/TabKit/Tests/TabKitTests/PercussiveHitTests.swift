import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Knock, golpe and nail snare (S8.3: words in the file, several on a beat, three looks), beside
/// the wrist thump, whose own tests are in `ThumpTests`.
@Suite struct PercussiveHitTests {
    private static let new: [GuitarHit] = [.knock, .golpe, .nailSnare]

    private func note(_ fret: Int8, string: Int = 2) -> Note {
        Note(string: string, value: NoteValue(kind: 1, fret: fret), dynamic: 6)
    }

    private func song(_ bars: ([Beat], [Beat])...) -> Song {
        var song = Song.blank()
        song.measureHeaders = bars.map { _ in song.measureHeaders[0] }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    private var melody: [Beat] { [3, 5, 7, 5].map { Beat(notes: [note($0)]) } }

    private func at(_ tick: Int, voice: Int = 0, beat: Int?) -> TabCursor {
        TabCursor(bar: 0, tick: tick, string: 2, voice: voice, beat: beat)
    }

    private func texts(_ song: Song, voice: Int = 0) -> [String?] {
        song.tracks[0].measures[0].voices[voice].beats.map(\.text)
    }

    /// `song` with these texts on its melody's beats.
    private func worded(_ texts: String?..., beats: [Beat]? = nil) -> Song {
        var song = song((beats ?? melody, []))
        for (index, text) in texts.enumerated() {
            song.tracks[0].measures[0].voices[0].beats[index].text = text
        }
        return song
    }

    private func editor(_ song: Song) -> NoteEditor { NoteEditor(song: song, track: 0) }
    private func isKept(_ song: Song) throws -> Bool { try GP5.read(GP5.write(song)) == song }

    // MARK: On and off

    @Test func eachGoesOnAndOffAndIsUndoable() throws {
        let cases: [(GuitarHit, String, String)] = [
            (.thump, "(T)", "Wrist Thump"), (.knock, "(knock)", "Knock"),
            (.golpe, "(golpe)", "Golpe"), (.nailSnare, "(nail)", "Nail Snare"),
        ]
        for (hit, code, name) in cases {
            let original = song((melody, []))
            var editor = editor(original)
            #expect(editor.toggleHit(hit, at: at(960, beat: 1)).changed)
            #expect(texts(editor.song) == [nil, code, nil, nil])
            #expect(editor.hits(at: at(960, beat: 1)) == [hit])
            #expect(editor.hits(at: at(0, beat: 0)).isEmpty)
            #expect(editor.undoName == name)
            #expect(try isKept(editor.song))
            #expect(editor.toggleHit(hit, at: at(960, beat: 1)).changed)
            #expect(editor.song == original)
            _ = editor.undo()
            #expect(texts(editor.song)[1] == code)
            _ = editor.undo()
            #expect(editor.song == original)
        }
    }

    @Test func aBeatCanHaveSeveralAlwaysInTheSameOrder() throws {
        var editor = editor(worded(nil, "slow"))
        let place = at(960, beat: 1)
        for hit in [GuitarHit.nailSnare, .thump, .golpe, .knock] {
            #expect(editor.toggleHit(hit, at: place).changed)
        }
        #expect(texts(editor.song)[1] == "(T) (knock) (golpe) (nail) slow")
        #expect(editor.hits(at: place) == GuitarHit.allCases)
        #expect(try isKept(editor.song))
        _ = editor.toggleHit(.knock, at: place)
        #expect(texts(editor.song)[1] == "(T) (golpe) (nail) slow")
        // The wrist thump's own key leaves the others.
        _ = editor.toggleThump(at: place)
        #expect(texts(editor.song)[1] == "(golpe) (nail) slow")
        _ = editor.toggleHit(.golpe, at: place)
        _ = editor.toggleHit(.nailSnare, at: place)
        #expect(texts(editor.song)[1] == "slow")
    }

    @Test func onlyExactCodesAtTheStartCount() {
        let cases: [(String, [GuitarHit])] = [
            ("(knock)", [.knock]), ("(golpe)let ring", [.golpe]),
            ("(nail)(T)", [.thump, .nailSnare]),
            ("(nail) (knock) x", [.knock, .nailSnare]), ("(T) (T)", [.thump]),
            ("(T) x (knock)", [.thump]), ("(Knock)", []), ("knock", []), (" (knock)", []),
            ("(nails)", []), ("(thumb)", []), ("(G)", []), ("(KN)", []), ("", []),
        ]
        for (text, hits) in cases { #expect(Beat(text: text).hits == hits, "\(text)") }
        #expect(Beat().hits.isEmpty)
    }

    /// What is beside the codes is never changed, whatever it is.
    @Test func otherTextIsKept() throws {
        for text in ["Em7", "(T)(T) x", " led by a space", "(knocking) on", "x (nail)", "(G)"] {
            let original = worded(nil, text)
            for hit in Self.new {
                var editor = editor(original)
                _ = editor.toggleHit(hit, at: at(960, beat: 1))
                #expect(editor.hits(at: at(960, beat: 1)).contains(hit))
                #expect(try isKept(editor.song))
                _ = editor.toggleHit(hit, at: at(960, beat: 1))
                let left = texts(editor.song)[1]?.replacingOccurrences(
                    of: "(T) (T)", with: "(T)(T)")
                #expect(left == text, "\(text)")
            }
        }
    }

    @Test func aTextTooLongForTheFileIsRefused() {
        let cases: [(GuitarHit, Int, String)] = [
            (.knock, 8, "a knock"), (.golpe, 8, "a golpe"), (.nailSnare, 7, "a nail snare"),
        ]
        for (hit, size, name) in cases {
            var fits = editor(worded(String(repeating: "é", count: 255 - size)))
            #expect(fits.toggleHit(hit, at: at(0, beat: 0)).changed)
            let long = worded(String(repeating: "é", count: 256 - size))
            var editor = editor(long)
            let outcome = editor.toggleHit(hit, at: at(0, beat: 0))
            #expect(!outcome.changed && editor.song == long)
            #expect(outcome.message == "The text on this beat is too long to add \(name) to.")
        }
    }

    @Test func aRestCanHaveOneAndAFreePlaceGetsARest() throws {
        var editor = editor(song((Array(melody.prefix(3)), [])))
        let outcome = editor.toggleHit(.golpe, at: at(2880, beat: nil))
        #expect(outcome.changed && outcome.cursor == at(2880, beat: 3))
        #expect(
            editor.song.tracks[0].measures[0].voices[0].beats.last
                == Beat(status: 2, text: "(golpe)"))
        _ = editor.toggleHit(.thump, at: at(2880, beat: 3))
        #expect(texts(editor.song).last == "(T) (golpe)")
    }

    /// One of each for a moment, whichever voice holds it.
    @Test func bothVoicesShareAMoment() {
        var both = song((melody, melody))
        both.tracks[0].measures[0].voices[0].beats[0].text = "(T)"
        both.tracks[0].measures[0].voices[1].beats[0].text = "(knock) (nail)"
        var editor = editor(both)
        #expect(editor.hits(at: at(0, beat: 0)) == [.thump, .knock, .nailSnare])
        // From the melody, the thumb's goes off.
        _ = editor.toggleHit(.knock, at: at(0, beat: 0))
        #expect(texts(editor.song)[0] == "(T)" && texts(editor.song, voice: 1)[0] == "(nail)")
    }

    @Test func aSelectionGetsOneOnEveryBeatInOneStep() {
        let original = worded("(T)", nil, "(knock) hey", nil)
        var editor = editor(original)
        let all = TabSelection(anchor: at(0, beat: 0), head: at(2880, beat: 3))
        #expect(editor.toggleHit(.knock, at: at(2880, beat: 3), in: all).changed)
        #expect(texts(editor.song) == ["(T) (knock)", "(knock)", "(knock) hey", "(knock)"])
        #expect(editor.undoName == "Knocks")
        _ = editor.toggleHit(.knock, at: at(2880, beat: 3), in: all)
        #expect(texts(editor.song) == ["(T)", nil, "hey", nil])
        _ = editor.undo()
        _ = editor.undo()
        #expect(editor.song == original && editor.undoName == nil)
    }

    // MARK: Words elsewhere

    @Test func theyAreNamedInTheStatusBarAndWhenDeleted() {
        var editor = editor(worded("(T) (knock) (nail) slow"))
        #expect(
            CursorMap(song: editor.song, track: 0).status(at(0, beat: 0)).hasSuffix(
                " · Wrist thump · Knock · Nail snare"))
        #expect(
            editor.deleteBeat(at: at(0, beat: 0)).message
                == "Deleted with this beat: the wrist thump, the knock, the nail snare, "
                + "the text “slow”. ⌘Z brings it back.")
    }

    @Test func aChordNameAfterThemIsStillAChord() {
        #expect(Beat(text: "(knock) Em7").shownChord?.name == "Em7")
        #expect(Beat(text: "(T) (golpe) (nail) Em7").shownChord?.name == "Em7")
        #expect(Beat(text: "(golpe)").shownChord == nil)
    }

    // MARK: Drawing

    private func layout(
        _ song: Song, _ look: HitLook = .letters, width: CGFloat = 760,
        rhythm: RhythmStyle? = .aboveAndBelow
    ) -> TabLayout {
        var style = TabStyle.standard
        style.hitLook = look
        return TabLayout(song: song, track: 0, width: width, style: style, rhythm: rhythm)
    }

    @Test func eachLookDrawsItsOwnSigns() throws {
        let song = worded("(T)", "(knock)", "(golpe)", "(nail)")
        let words: [HitLook: [String?]] = [
            .shapes: [nil, nil, nil, nil], .letters: ["W", "K", "G", "N"],
            .words: ["Thump", "Knock", "Golpe", "Nail"],
        ]
        for look in HitLook.allCases {
            let line = try #require(layout(song, look).lines.first)
            let hits = line.techniques.hits
            #expect(hits.map(\.kind) == GuitarHit.allCases)
            #expect(hits.map(\.text) == words[look], "\(look)")
            #expect(Set(hits.map(\.center.y)).count == 1)
            let bar = try #require(line.bars.first)
            for (index, hit) in hits.enumerated() {
                #expect(abs(hit.center.x - bar.x(atTick: index * 960)) < 0.01)
            }
        }
        // As a shape, the wrist thump is the ring it has been since S4.1.
        #expect(TabStyle.standard.hitLook == .shapes)
        let ring = try #require(layout(song, .shapes).lines[0].techniques.thumps.first)
        #expect(ring.radius == LayoutBuilder.thumpRadius && ring.frame.width == ring.frame.height)
    }

    /// Several stand above each other, the wrist thump nearest the strings; the row grows by as
    /// many as the fullest beat has. Single ones stay level with the lowest.
    @Test func severalAreStacked() throws {
        for look in HitLook.allCases {
            let one = layout(worded("(T)", "(knock)"), look).lines[0]
            let line = layout(worded("(T) (golpe) (nail)", "(knock)"), look).lines[0]
            let hits = line.techniques.hits
            #expect(hits.map(\.kind) == [.thump, .golpe, .nailSnare, .knock])
            try #require(hits.count == 4)
            #expect(Set(hits.prefix(3).map(\.center.x)).count == 1)
            #expect(hits[0].center.y == hits[3].center.y)
            #expect(hits[1].frame.maxY < hits[0].frame.minY)
            #expect(hits[2].frame.maxY < hits[1].frame.minY)
            let row = try #require(line.techniques.row)
            #expect(hits[2].frame.minY >= row.lowerBound)
            #expect(line.height > one.height + 20)
        }
    }

    /// Every hit on every beat of every fixture and song, in every look and rhythm style.
    @Test(arguments: RepoFiles.allFixtures)
    func signsNeverTouchAnythingElse(_ path: String) throws {
        var song = try GP5.read(Array(RepoFiles.data(path)))
        let codes = ["(knock)", "(T) (nail)", "(golpe)", "(T) (knock) (golpe) (nail)"]
        for bar in song.tracks[0].measures.indices {
            for voice in song.tracks[0].measures[bar].voices.indices {
                for beat in song.tracks[0].measures[bar].voices[voice].beats.indices {
                    song.tracks[0].measures[bar].voices[voice].beats[beat].text = codes[beat % 4]
                }
            }
        }
        for look in HitLook.allCases {
            for rhythm in RhythmStyle.allCases {
                for line in layout(song, look, width: 500, rhythm: rhythm).lines {
                    let marks = line.techniques
                    let signs = marks.hits.map(\.frame)
                    guard !signs.isEmpty else { continue }
                    let row = try #require(marks.row)
                    let others =
                        marks.texts.map { $0.box ?? $0.frame } + marks.chords.map(\.frame)
                        + marks.ranges.map(\.frame)
                    var problems = 0
                    for (index, sign) in signs.enumerated() {
                        if sign.minY < row.lowerBound - 0.01 || sign.maxY > row.upperBound {
                            problems += 1
                        }
                        problems += others.filter { $0.intersects(sign) }.count
                        problems += signs[..<index].filter { $0.intersects(sign) }.count
                    }
                    let bar = (line.bars.first?.index ?? 0) + 1
                    #expect(problems == 0, "\(look), \(rhythm), line from bar \(bar)")
                }
            }
        }
    }

    @Test(arguments: HitLook.allCases, [false, true])
    func snapshot(look: HitLook, dark: Bool) throws {
        var beats = [0, 3, 1, 3, 0, 2, 3, 0].map { Beat(duration: 1, notes: [note($0)]) }
        let codes = ["(T)", nil, "(nail)", "(knock)", "(T) (golpe)", nil, "(T) (nail)", "(knock)"]
        for (index, code) in codes.enumerated() { beats[index].text = code }
        beats[3].notes[0].isAccent = true
        let bass = [6, 4, 5, 4].map { Beat(notes: [note(2, string: $0)]) }
        let layout = layout(song((beats, bass)), look, width: 480)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<layout.lines.count, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: "hits-\(look.rawValue)" + (dark ? "-dark" : ""))
    }

    // MARK: Playback

    @Test func eachIsPlayedOnceForAMoment() throws {
        var both = song((melody, melody))
        both.tracks[0].measures[0].voices[0].beats[0].text = "(T) (knock)"
        both.tracks[0].measures[0].voices[1].beats[0].text = "(knock)"
        both.tracks[0].measures[0].voices[0].beats[2].text = "(golpe) (nail)"
        let performance = PlaybackPerformance(song: both, track: 0)
        #expect(performance.hits.map(\.kind) == [.thump, .knock, .golpe, .nailSnare])
        try #require(performance.hits.count == 4)
        #expect(performance.hits[0].start == 0 && performance.hits[1].start == 0)
        #expect(performance.hits[2].start == performance.events.seconds(at: 2))
        // Nothing that rings is stopped, unlike a slap.
        #expect(
            performance.sounds == PlaybackPerformance(song: song((melody, melody)), track: 0).sounds
        )
        let list = PlaybackPerformance.text(both, track: 0)
        for word in ["thump", "knock", "golpe", "nail snare"] { #expect(list.contains(word)) }
    }

    @Test func eachHasItsOwnRecordings() {
        func tone(_ pitch: Double) -> GuitarRecordings.Recording {
            GuitarMixerTests.tone(pitch, seconds: 0.2)
        }
        let recordings = GuitarRecordings(
            sampleRate: 44_100, notes: [GuitarMixerTests.tone(52)],
            hits: [
                .thump: [tone(30)], .slap: [tone(90)], .knock: [tone(50)], .golpe: [tone(60)],
                .nailSnare: [tone(70), tone(70)],
            ])
        for (kind, pitch) in [
            (PlaybackPerformance.Hit.Kind.thump, 30.0), (.slap, 90), (.knock, 50), (.golpe, 60),
            (.nailSnare, 70),
        ] {
            let mixer = GuitarMixer(recordings, sampleRate: 48_000)
            mixer.play(
                PlaybackPerformance(
                    sounds: [], hits: [.init(kind: kind, bar: 0, velocity: 95, start: 0)]), from: 0)
            var (left, right) = (
                [Float](repeating: 0, count: 7200), [Float](repeating: 0, count: 7200)
            )
            mixer.render(left: &left, right: &right, frames: 7200, clock: 0)
            let heard = zip(left.dropFirst(480), left.dropFirst(481)).filter { $0 < 0 && $1 >= 0 }
            let frequency = Double(heard.count) / (Double(7200 - 480) / 48_000)
            let expected = 440 * pow(2, (pitch - 69) / 12)
            #expect(abs(frequency - expected) < 10, "\(kind)")
        }
    }

    // MARK: Files

    /// Both real songs with every hit, for PyGuitarPro and MuseScore to read.
    @Test(arguments: RepoFiles.realExamples)
    func aCopyForOtherReaders(_ path: String) throws {
        let folder = RepoFiles.url("out/s83")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var editor = editor(try GP5.read(Array(RepoFiles.data(path))))
        let map = CursorMap(song: editor.song, track: 0)
        for bar in 0..<8 {
            let place = map.moved(map.start, .firstMoment(ofBar: bar))
            #expect(editor.toggleHit(GuitarHit.allCases[bar % 4], at: place).changed)
            if bar > 3 { #expect(editor.toggleHit(.nailSnare, at: place).changed) }
        }
        #expect(try isKept(editor.song))
        try Data(GP5.write(editor.song)).write(
            to: folder.appendingPathComponent("written-" + (path as NSString).lastPathComponent))
    }
}
