import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Playing techniques on the staff (S6.3, look A with 1a 2a): slurs, slides, diamond heads,
/// grace notes, accents, staccato and fingering.
@Suite struct NotationTechniqueTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private let noPunctuation = "gp5-examples/no-punctuation.gp5"
    private let techniques = "Fixtures/generated/techniques.gp5"
    /// Between two staff lines, in points.
    private let space: CGFloat = 7

    private func file(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    /// A 4/4 song in C, standard tuning: each bar's voice 1 and voice 2.
    private func song(_ bars: [([Beat], [Beat])]) throws -> Song {
        var song = try file("Fixtures/generated/new-song.gp5")
        let header = song.measureHeaders[0]
        song.measureHeaders = bars.indices.map { index in
            var next = header
            if index > 0 {
                next.numerator = nil
                next.denominator = nil
            }
            return next
        }
        song.tracks[0].measures = bars.map {
            Measure(voices: [Voice(beats: $0.0), Voice(beats: $0.1)], lineBreak: 0)
        }
        return song
    }

    private func note(
        _ string: Int, _ fret: Int8, _ effects: NoteEffects? = nil, accent: Bool = false,
        heavy: Bool = false, left: Int8 = -1, right: Int8 = -1
    ) -> Note {
        Note(
            string: string, isHeavyAccent: heavy, isAccent: accent,
            value: NoteValue(kind: 1, fret: fret), dynamic: 6,
            fingering: left < 0 && right < 0 ? nil : Fingering(left: left, right: right),
            effects: effects)
    }

    /// Lengths as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver.
    private func beat(_ duration: Int8, _ notes: Note...) -> Beat {
        Beat(duration: duration, notes: notes)
    }

    private func rest(_ duration: Int8) -> Beat { Beat(status: 2, duration: duration) }

    private let hammer = NoteEffects(flags1: 0x02)
    private let staccato = NoteEffects(flags2: 0x01)
    private let slide = NoteEffects(slide: 0x02)

    private func grace(_ fret: UInt8, join: UInt8 = 0, onBeat: Bool = false) -> NoteEffects {
        NoteEffects(
            grace: Grace(
                fret: fret, dynamic: 6, transition: join, duration: 2, flags: onBeat ? 2 : 0))
    }

    private func layout(_ song: Song, width: CGFloat = 760, tabFingering: Bool = false)
        -> TabLayout
    {
        var style = TabStyle.standard
        style.showNotation = true
        style.showTabFingering = tabFingering
        return TabLayout(song: song, track: 0, width: width, style: style)
    }

    private func staff(_ bars: [([Beat], [Beat])]) throws -> TabLayout.Staff {
        try #require(layout(try song(bars)).lines.first?.staff)
    }

    private func head(_ staff: TabLayout.Staff, _ beat: StaffRhythm.Beat?, _ string: Int) throws
        -> CGRect
    {
        try #require(
            staff.heads.first {
                $0.bar == beat?.bar && $0.tick == beat?.tick && $0.voice == beat?.voice
                    && $0.string == string
            }?.frame)
    }

    // MARK: Harmonics

    @Test func harmonicsHaveDiamondHeads() throws {
        let natural = NoteEffects(harmonic: .natural)
        let staff = try staff([
            (
                [
                    beat(0, note(3, 12, natural)), beat(0, note(3, 5)),
                    beat(-1, note(2, 7, natural)),
                ], []
            ),
            ([beat(-2, note(3, 12, natural))], []),
        ])
        #expect(
            staff.heads.map(\.glyph) == [.blackDiamond, .blackHead, .halfDiamond, .wholeDiamond])
        #expect(staff.rhythm.stems.count == 3)
    }

    /// Every kind is written at the pitch heard, as playback plays it (4a).
    @Test func harmonicsAreWrittenAsHeard() throws {
        let kinds: [(Harmonic, Int8)] = [
            (.natural, 12), (.natural, 7), (.natural, 5),
            (.artificial(fretsAbove: 12, playedPitch: 57), 2),
            (.artificial(fretsAbove: 7, playedPitch: 57), 2),
            (.artificial(fretsAbove: 5, playedPitch: 57), 2),
            (.tapped(fret: 14), 2), (.pinch, 2), (.semi, 2),
        ]
        // On the G string (55), an octave higher than it sounds, as guitar music is written.
        let expected = [67, 74, 79, 69, 76, 81, 69, 69, 57].map { $0 + 12 }
        for ((kind, fret), midi) in zip(kinds, expected) {
            let song = try song([
                ([beat(-2, note(3, fret, NoteEffects(harmonic: kind)))], [])
            ])
            let pitch = try #require(
                StaffNotes(song: song, track: 0).bars[0].first?.notes.first?.pitch)
            let sound =
                (pitch.octave + 1) * 12
                + WrittenPitch.semitones[pitch.letter] + pitch.alteration
            #expect(sound == midi, "\(kind) at \(fret)")
        }
    }

    // MARK: Slurs

    /// One slur over a whole run, on the side away from a lone voice's stems.
    @Test func aRunHasOneSlur() throws {
        let staff = try staff([
            (
                [
                    beat(0, note(1, 0, hammer)), beat(0, note(1, 3, hammer)), beat(0, note(1, 0)),
                    beat(0, note(1, 0)),
                ], []
            ),
            ([beat(-1, note(4, 0, hammer)), beat(-1, note(4, 2))], []),
        ])
        let slurs = staff.techniques.slurs
        try #require(slurs.count == 2)
        #expect(slurs.map { [$0.from?.tick, $0.to?.tick] } == [[0, 1920], [0, 1920]])
        #expect(slurs.map(\.isAbove) == [true, false])
        for slur in slurs {
            try #require(slur.points.count == 4)
            let from = try head(staff, slur.from, slur.isAbove ? 1 : 4)
            let to = try head(staff, slur.to, slur.isAbove ? 1 : 4)
            #expect(slur.points[0].x > from.minX && slur.points[0].x < from.maxX)
            #expect(slur.points[3].x > to.minX && slur.points[3].x < to.maxX)
            #expect(slur.isAbove ? slur.points[1].y < from.minY : slur.points[1].y > from.maxY)
        }
    }

    @Test func slursOfTwoVoicesKeepToTheirSides() throws {
        let staff = try staff([
            (
                [beat(-1, note(1, 0, hammer)), beat(-1, note(1, 3))],
                [beat(-1, note(5, 0, hammer)), beat(-1, note(5, 2))]
            )
        ])
        let slurs = staff.techniques.slurs.sorted { ($0.from?.voice ?? 0) < ($1.from?.voice ?? 0) }
        #expect(slurs.map(\.isAbove) == [true, false])
    }

    /// As many runs and slides as the file has, counted on their own here; over a line break
    /// they have a part on each line.
    @Test func everyRunAndSlideOfTheSongs() throws {
        for path in [softSpot, noPunctuation] {
            let song = try file(path)
            var runs: Set<[Int]> = []
            var slides = 0
            for voice in 0...1 {
                var open: [Int: (start: Int, isHammer: Bool, isSlide: Bool)] = [:]
                var moment = 0
                for measure in song.tracks[0].measures where voice < measure.voices.count {
                    for beat in measure.voices[voice].beats where beat.status != 0 {
                        moment += 1
                        for note in beat.notes {
                            var start = moment
                            let isHeld = note.value?.isTie == true
                            let isHammer = note.effects?.isHammer == true
                            if let from = open.removeValue(forKey: note.string), !isHeld {
                                if from.isSlide { slides += 1 }
                                if from.isHammer && isHammer { start = from.start }
                                if from.isHammer && !isHammer {
                                    runs.insert([voice, from.start, moment])
                                }
                            }
                            let isSlide = (note.effects?.slide ?? 0) & 3 != 0
                            if !isHeld && (isHammer || isSlide) {
                                open[note.string] = (start, isHammer, isSlide)
                            }
                        }
                    }
                }
            }
            for width in [500, 760] as [CGFloat] {
                let staffs = layout(song, width: width).lines.compactMap(\.staff)
                let slurs = staffs.flatMap(\.techniques.slurs)
                let between = staffs.flatMap(\.techniques.slides).filter { $0.kind == .between }
                #expect(slurs.filter { $0.from != nil }.count == runs.count, "\(path)")
                #expect(slurs.filter { $0.to != nil }.count == runs.count, "\(path)")
                #expect(between.filter { $0.from != nil }.count == slides, "\(path)")
                #expect(between.filter { $0.to != nil }.count == slides, "\(path)")
            }
            #expect(runs.count == (path == softSpot ? 24 : 81))
            #expect(slides == (path == softSpot ? 5 : 10))
        }
    }

    // MARK: Slides

    /// A line from head to head without touching them, rising or falling with the frets.
    @Test func slidesSlopeWithTheNotes() throws {
        let staff = try staff([
            (
                [
                    beat(0, note(3, 2, slide)), beat(0, note(3, 7)), beat(0, note(3, 7, slide)),
                    beat(0, note(3, 5)),
                ], []
            )
        ])
        let slides = staff.techniques.slides
        try #require(slides.count == 2)
        #expect(slides[0].end.y < slides[0].start.y - 0.5 * space)
        #expect(slides[1].end.y > slides[1].start.y + 0.5 * space)
        for slide in slides {
            #expect(slide.start.x > (try head(staff, slide.from, 3)).maxX)
            #expect(slide.end.x < (try head(staff, slide.to, 3)).minX)
            #expect(slide.end.x - slide.start.x > space)
        }
    }

    @Test func slidesInAndOutAreShortLines() throws {
        let kinds: [(UInt8, StaffTechniques.Slide.Kind)] = [
            (0x10, .intoFromBelow), (0x20, .intoFromAbove), (0x04, .outDown), (0x08, .outUp),
        ]
        let beats = kinds.map { beat(0, note(3, 5, NoteEffects(slide: $0.0))) }
        let staff = try staff([(beats, [])])
        let slides = staff.techniques.slides.sorted { $0.start.x < $1.start.x }
        #expect(slides.map(\.kind) == kinds.map(\.1))
        try #require(slides.count == 4)
        // Upwards on the page is a smaller y.
        #expect(slides.map { $0.end.y < $0.start.y } == [true, false, false, true])
        for (slide, own) in zip(slides, staff.heads) {
            let isInto = slide.to != nil
            #expect(isInto ? slide.end.x < own.frame.minX : slide.start.x > own.frame.maxX)
            #expect(slide.end.x - slide.start.x < 2 * space)
        }
    }

    // MARK: Grace notes

    @Test func graceNotesAreSmallAndBeforeTheirNote() throws {
        let staff = try staff([
            (
                [
                    beat(0, note(1, 3, grace(0, join: 3))),
                    beat(0, note(1, 3, grace(1, onBeat: true))),
                    beat(0, note(1, 3, grace(2, join: 1))), beat(0, note(1, 3)),
                ], []
            )
        ])
        let graces = staff.techniques.graces
        try #require(graces.count == 3)
        // E5, F5, F♯5: written E5 is the top space.
        #expect(graces.map(\.place) == [7, 8, 8])
        #expect(graces.map(\.sign) == [nil, nil, .sharp])
        #expect(
            graces.map(\.glyph) == [
                .grace(isSlashed: true), .grace(isSlashed: false), .grace(isSlashed: true),
            ])
        // A curve for a hammer-on, a line for a slide.
        #expect(graces.map(\.join.count) == [4, 0, 2])
        for grace in graces {
            let own = try head(staff, grace.beat, 1)
            #expect(grace.frame.maxX < own.minX && grace.frame.maxX > own.minX - 3 * space)
        }
        #expect(graces[2].signFrame.maxX < graces[2].frame.minX)
    }

    // MARK: Accents and staccato

    @Test func articulationsStandAtTheHead() throws {
        let one = try staff([
            (
                [
                    beat(0, note(1, 0, staccato)), beat(0, note(1, 0, accent: true)),
                    beat(0, note(1, 0, heavy: true)), beat(0, note(4, 2, staccato)),
                ], []
            )
        ])
        #expect(
            one.techniques.articulations.sorted { $0.frame.minX < $1.frame.minX }.map(\.glyph) == [
                .staccato(isAbove: true), .accent(isAbove: true), .heavyAccent(isAbove: true),
                .staccato(isAbove: false),
            ])
        for mark in one.techniques.articulations {
            let own = try head(one, mark.beat, mark.beat.tick == 2880 ? 4 : 1)
            #expect(abs(mark.frame.midX - own.midX) < 0.5)
            #expect(!mark.frame.intersects(own))
        }
        // With two voices, on each voice's outer side.
        let two = try staff([
            ([beat(-2, note(1, 0, accent: true))], [beat(-2, note(5, 0, accent: true))])
        ])
        #expect(
            Set(two.techniques.articulations.map { "\($0.beat.voice) \($0.glyph)" })
                == ["0 accent(isAbove: true)", "1 accent(isAbove: false)"])
    }

    // MARK: Fingering

    /// Always there, whatever the tab shows (S2.7).
    @Test func fingeringIsAlwaysOnTheStaff() throws {
        let song = try file(techniques)
        let hidden = layout(song)
        let shown = layout(song, tabFingering: true)
        for layout in [hidden, shown] {
            #expect(
                layout.lines.compactMap(\.staff).flatMap(\.techniques.fingers).map(\.text).sorted()
                    == ["1", "m"])
        }
        #expect(hidden.lines.flatMap(\.techniques.fingers).isEmpty)
        #expect(shown.lines.flatMap(\.techniques.fingers).count == 2)
    }

    /// Numbers left of their own heads; letters above voice 1 and below voice 2 (2a).
    @Test func fingersStandWhereTheyBelong() throws {
        let staff = try staff([
            (
                [
                    beat(
                        -1, note(1, 0, right: 3), note(2, 1, left: 1, right: 2)),
                    beat(-1, note(1, 3, left: 4)),
                ],
                [beat(-1, note(5, 3, left: 3, right: 0)), rest(-1)]
            )
        ])
        let fingers = staff.techniques.fingers
        #expect(Set(fingers.map(\.text)) == ["1", "3", "4", "a", "m", "p"])
        for finger in fingers {
            let own = try head(staff, finger.beat, finger.string)
            if finger.isPicking {
                let isAbove = finger.beat.voice == 0
                #expect(isAbove ? finger.frame.maxY < own.minY : finger.frame.minY > own.maxY)
                #expect(abs(finger.frame.midX - own.midX) < space)
            } else {
                #expect(finger.frame.maxX < own.minX && finger.frame.maxX > own.minX - 2 * space)
                #expect(abs(finger.frame.midY - own.midY) < 0.5)
            }
        }
        // p i m a in the strings' order: a above m.
        let a = try #require(fingers.first { $0.text == "a" })
        let m = try #require(fingers.first { $0.text == "m" })
        #expect(a.frame.maxY <= m.frame.minY)
    }

    // MARK: Together

    /// Look A: the tab keeps every mark it has now.
    @Test func theTabKeepsItsMarks() throws {
        for path in [softSpot, noPunctuation, techniques] {
            let song = try file(path)
            let with = layout(song).lines.map(\.techniques)
            let without = TabLayout(song: song, track: 0, width: 760).lines.map(\.techniques)
            #expect(
                with.flatMap(\.texts).map(\.text).sorted()
                    == without.flatMap(\.texts).map(\.text).sorted())
            #expect(with.flatMap(\.vibratos).count == without.flatMap(\.vibratos).count)
            #expect(with.flatMap(\.strums).count == without.flatMap(\.strums).count)
            #expect(with.flatMap(\.bends).count == without.flatMap(\.bends).count)
        }
    }

    /// Points along a slur, every fortieth of it.
    private func samples(_ points: [CGPoint]) -> [CGPoint] {
        (0...40).map { step in
            let t = CGFloat(step) / 40
            if points.count == 2 {
                return CGPoint(
                    x: points[0].x + (points[1].x - points[0].x) * t,
                    y: points[0].y + (points[1].y - points[0].y) * t)
            }
            let u = 1 - t
            let shares = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
            return zip(points, shares).reduce(.zero) {
                CGPoint(x: $0.x + $1.0.x * $1.1, y: $0.y + $1.0.y * $1.1)
            }
        }
    }

    /// No mark covers a head, sign, stem, flag, rest, dot or beam, or another of these marks, and
    /// all of them fit the staff's room.
    @Test(arguments: [500, 760, 1000])
    func marksKeepClear(width: Int) throws {
        for path in [softSpot, noPunctuation, techniques] {
            var count = 0
            for line in layout(try file(path), width: CGFloat(width)).lines {
                let staff = try #require(line.staff)
                let marks = staff.techniques
                let rhythm = staff.rhythm
                var old: [CGRect] = staff.heads.map(\.frame) + staff.signs.map(\.frame)
                old += staff.keySigns.map(\.frame) + [staff.clef]
                old += rhythm.stems.map(\.frame)
                old += (rhythm.flags + rhythm.rests + rhythm.dots).map(\.frame)
                for beam in rhythm.beams {
                    for step in 0..<20 {
                        let t = (CGFloat(step) + 0.5) / 20
                        let y = beam.start.y + (beam.end.y - beam.start.y) * t
                        let x = beam.start.x + (beam.end.x - beam.start.x) * t
                        old.append(
                            CGRect(
                                x: x, y: min(y, y + beam.depth), width: 0.1,
                                height: abs(beam.depth)))
                    }
                }
                var new: [(String, [CGRect])] = []
                func dots(_ points: [CGPoint]) -> [CGRect] {
                    samples(points).map {
                        CGRect(x: $0.x - 0.3, y: $0.y - 0.3, width: 0.6, height: 0.6)
                    }
                }
                new += marks.slurs.map { ("slur", dots($0.points)) }
                new += marks.slides.map { ("slide", dots([$0.start, $0.end])) }
                new += marks.graces.map {
                    ("grace", [$0.frame] + ($0.sign == nil ? [] : [$0.signFrame]))
                }
                new += marks.articulations.map { ("articulation", [$0.frame]) }
                new += marks.fingers.map { ("finger", [$0.frame]) }
                count += new.count
                for (index, (name, frames)) in new.enumerated() {
                    let place = "\(path) \(width) bar \((line.bars.first?.index ?? 0) + 1)+ \(name)"
                    for frame in frames {
                        #expect(!old.contains { $0.intersects(frame) }, "\(place)")
                        #expect(
                            frame.minY >= staff.frame.minY && frame.maxY <= staff.frame.maxY,
                            "\(place)")
                    }
                    for other in new[(index + 1)...] {
                        #expect(
                            !frames.contains { a in other.1.contains { $0.intersects(a) } },
                            "\(place) × \(other.0)")
                    }
                }
            }
            #expect(count > 10)
        }
    }

    // MARK: Pictures

    private func check(_ layout: TabLayout, lines: Range<Int>, named name: String) throws {
        let dark = name.hasSuffix("dark")
        let image = try #require(
            TabImage.render(
                layout, lines: lines, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    @Test(arguments: ["notation-techniques", "notation-techniques-dark"])
    func songSnapshot(name: String) throws {
        let layout = layout(try file(noPunctuation))
        let first = try #require(layout.lineIndex(ofBar: 20))
        try check(layout, lines: first..<(first + 3), named: name)
    }

    /// Made up: every mark, with one voice and with two.
    @Test func exampleSnapshot() throws {
        let artificial = NoteEffects(harmonic: .artificial(fretsAbove: 12, playedPitch: 57))
        let example = try song([
            (
                [
                    beat(1, note(3, 0, hammer)), beat(1, note(3, 2, hammer)), beat(1, note(3, 0)),
                    beat(1, note(2, 1, staccato)), beat(0, note(2, 3, slide)),
                    beat(0, note(2, 7, accent: true)),
                ], []
            ),
            (
                [
                    beat(0, note(1, 3, grace(1, join: 3))), beat(0, note(1, 0, grace(2, join: 1))),
                    beat(0, note(2, 5, NoteEffects(slide: 0x10))),
                    beat(0, note(2, 5, NoteEffects(slide: 0x04), heavy: true)),
                ], []
            ),
            (
                [
                    beat(0, note(3, 12, NoteEffects(harmonic: .natural))),
                    beat(0, note(3, 2, artificial)),
                    beat(
                        -1, note(1, 0, right: 3), note(2, 1, left: 1, right: 2),
                        note(4, 2, left: 2, right: 1), note(5, 3, left: 3, right: 0)),
                ], []
            ),
            (
                [
                    beat(1, note(2, 1, hammer, left: 1, right: 1)), beat(1, note(2, 3, left: 3)),
                    beat(0, note(1, 0, accent: true, right: 2)), beat(-1, note(1, 3, left: 4)),
                ],
                [beat(-1, note(5, 3, hammer, left: 3, right: 0)), beat(-1, note(5, 5, left: 4))]
            ),
        ])
        let layout = layout(example)
        try check(layout, lines: 0..<layout.lines.count, named: "notation-techniques-example")
    }
}
