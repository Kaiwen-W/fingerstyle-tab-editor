import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Rhythm on the staff (S6.2, look A with 1a 2a 3a): stems, slanted beams, flags, every rest of
/// both voices, dots, tuplets and ties.
@Suite struct NotationRhythmTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private let noPunctuation = "gp5-examples/no-punctuation.gp5"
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

    /// Lengths as stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver, 2 semiquaver.
    private func beat(
        _ duration: Int8, _ frets: [(string: Int, fret: Int8)], held: Bool = false,
        dotted: Bool = false, tuplet: Int32? = nil
    ) -> Beat {
        Beat(
            isDotted: dotted, duration: duration, tuplet: tuplet,
            notes: frets.map {
                Note(
                    string: $0.string, value: NoteValue(kind: held ? 2 : 1, fret: $0.fret),
                    dynamic: 6)
            })
    }

    private func beat(
        _ duration: Int8, _ string: Int, _ fret: Int8, held: Bool = false, dotted: Bool = false,
        tuplet: Int32? = nil
    ) -> Beat {
        beat(duration, [(string, fret)], held: held, dotted: dotted, tuplet: tuplet)
    }

    private func rest(_ duration: Int8, dotted: Bool = false, tuplet: Int32? = nil) -> Beat {
        Beat(isDotted: dotted, status: 2, duration: duration, tuplet: tuplet)
    }

    private func layout(_ song: Song, width: CGFloat = 760, rhythm: RhythmStyle? = nil)
        -> TabLayout
    {
        var style = TabStyle.standard
        style.showNotation = true
        return TabLayout(song: song, track: 0, width: width, style: style, rhythm: rhythm)
    }

    private func staff(_ bars: [([Beat], [Beat])]) throws -> TabLayout.Staff {
        try #require(layout(try song(bars)).lines.first?.staff)
    }

    private func rhythm(_ bars: [([Beat], [Beat])]) throws -> StaffRhythm {
        try staff(bars).rhythm
    }

    private func heads(_ staff: TabLayout.Staff, _ beat: StaffRhythm.Beat)
        -> [TabLayout.Staff.Head]
    {
        staff.heads.filter {
            $0.bar == beat.bar && $0.tick == beat.tick && $0.voice == beat.voice
        }
    }

    // MARK: Stems

    @Test func twoVoicesPointAwayFromEachOther() throws {
        let marks = try rhythm([
            ([beat(-1, 1, 0), beat(-1, 5, 0)], [beat(-1, 6, 0), beat(-1, 1, 5)])
        ])
        try #require(marks.stems.count == 4)
        #expect(marks.stems.allSatisfy { $0.isUp == ($0.beat.voice == 0) })
    }

    /// One voice alone: up below the middle line, down on it and above; a chord by the note
    /// furthest from it.
    @Test func aLoneVoicePointsTowardsTheMiddle() throws {
        let marks = try rhythm([
            (
                [
                    beat(0, 3, 0), beat(0, 2, 0), beat(0, 1, 0), beat(0, [(1, 0), (6, 0)]),
                ], []
            )
        ])
        #expect(marks.stems.map(\.isUp) == [true, false, false, true])
    }

    @Test func aBeamedGroupSharesOneDirection() throws {
        // D4 alone would point up, E5 and G5 down; G5 is further from the middle than D4? No:
        // D4 is 5 places below, G5 5 above, so the group points down like a note on the line.
        let marks = try rhythm([
            ([beat(1, 4, 0), beat(1, 1, 3), beat(1, 1, 0), beat(1, 1, 0), rest(-1)], [])
        ])
        try #require(marks.stems.count == 4)
        #expect(Set(marks.stems.map(\.isUp)) == [false])
    }

    @Test func semibrevesHaveNoStem() throws {
        let marks = try rhythm([([beat(-2, 2, 0)], [beat(-1, 5, 0), beat(-1, 5, 2)])])
        #expect(marks.stems.map(\.beat.voice) == [1, 1])
    }

    /// Every stem starts at a head's side and is long enough, in both songs.
    @Test func stemsJoinTheirHeads() throws {
        for path in [softSpot, noPunctuation] {
            var count = 0
            for line in layout(try file(path)).lines {
                let staff = try #require(line.staff)
                for stem in staff.rhythm.stems {
                    let place = "\(path) bar \(stem.beat.bar + 1) tick \(stem.beat.tick)"
                    let own = heads(staff, stem.beat).map(\.frame)
                    try #require(!own.isEmpty, "\(place)")
                    let top = own.map(\.midY).min() ?? 0
                    let bottom = own.map(\.midY).max() ?? 0
                    if stem.isUp {
                        #expect(own.contains { abs($0.maxX - stem.frame.maxX) < 0.5 }, "\(place)")
                        #expect(top - stem.frame.minY > 3.2 * space, "\(place)")
                        #expect(abs(stem.frame.maxY - bottom) < space / 2, "\(place)")
                    } else {
                        #expect(own.contains { abs($0.minX - stem.frame.minX) < 0.5 }, "\(place)")
                        #expect(stem.frame.maxY - bottom > 3.2 * space, "\(place)")
                        #expect(abs(stem.frame.minY - top) < space / 2, "\(place)")
                    }
                    // Notes far from the staff: at least to the middle line.
                    let middle = staff.lineYs[2]
                    #expect(
                        stem.isUp ? stem.frame.minY < middle + 0.5 : stem.frame.maxY > middle - 0.5)
                    count += 1
                }
            }
            #expect(count > 1000)
        }
    }

    // MARK: Beams and flags

    @Test func quaversOfABeatAreBeamedAndALoneOneHasAFlag() throws {
        let marks = try rhythm([
            (
                [
                    beat(1, 1, 0), beat(1, 1, 1), beat(1, 1, 3), rest(1), beat(0, 1, 0),
                    beat(2, 1, 0), rest(2), rest(1),
                ], [rest(-2)]
            )
        ])
        #expect(marks.beams.map { [$0.first.tick, $0.last.tick, $0.level] } == [[0, 480, 1]])
        #expect(marks.flags.map(\.glyph) == [.flagUp(1), .flagUp(2)])
        #expect(marks.flags.map(\.beat.tick) == [960, 2880])
    }

    @Test func semiquaversGetASecondBeamAndALoneOneAShortOne() throws {
        // Quaver, two semiquavers; then dotted quaver and semiquaver.
        let marks = try rhythm([
            (
                [
                    beat(1, 1, 0), beat(2, 1, 0), beat(2, 1, 0),
                    beat(1, 1, 0, dotted: true), beat(2, 1, 0), rest(-1),
                ], [rest(-2)]
            )
        ])
        let first = marks.beams.filter { $0.level == 1 }
        let second = marks.beams.filter { $0.level == 2 }
        #expect(first.map { [$0.first.tick, $0.last.tick] } == [[0, 720], [960, 1680]])
        #expect(second.map { [$0.first.tick, $0.last.tick] } == [[480, 720], [1680, 1680]])
        let short = try #require(second.last)
        #expect(abs(short.end.x - short.start.x - 1.16 * space) < 0.5)
        #expect(abs(short.end.x - (first.last?.end.x ?? 0)) < 0.5)
    }

    /// Beams lean the way the notes go, never by more than a space, and lie level for a repeated
    /// note or when a middle note stands nearest the beam.
    @Test func beamsLeanWithTheNotes() throws {
        func slant(_ frets: [Int8], voice: Int = 0) throws -> CGFloat {
            let quavers = frets.map { beat(1, 1, $0) }
            let bars = voice == 0 ? [(quavers, [rest(-2)])] : [([rest(-2)], quavers)]
            let beam = try #require(try rhythm(bars).beams.first)
            return beam.start.y - beam.end.y
        }
        #expect(try slant([0, 3]) > 1)
        #expect(try slant([3, 0]) < -1)
        #expect(try slant([0, 3], voice: 1) > 1)
        #expect(abs(try slant([3, 3])) < 0.001)
        #expect(try slant([0, 12]) <= space + 0.001)
        for path in [softSpot, noPunctuation] {
            for beam in layout(try file(path)).lines.flatMap({ $0.staff?.rhythm.beams ?? [] }) {
                #expect(abs(beam.start.y - beam.end.y) <= space * 1.05)
            }
        }
    }

    /// The staff groups notes exactly as the tab's own rhythm does.
    @Test func groupsAreTheTabsOwn() throws {
        for path in [softSpot, noPunctuation] {
            let song = try file(path)
            let tab = TabLayout(song: song, track: 0, width: 760, rhythm: .aboveAndBelow)
            func moment(_ line: TabLayout.Line, _ x: CGFloat) -> String {
                for bar in line.bars where x > bar.left && x < bar.right {
                    if let near = bar.moments.first(where: { abs($0.x - x) < 1 }) {
                        return "\(bar.index):\(near.tick)"
                    }
                }
                return "?"
            }
            var theirs: [String] = []
            for line in tab.lines {
                for voice in [1, 2] {
                    let beams = line.rhythm.beams.filter { $0.voice == voice }
                    let outer =
                        voice == 1
                        ? beams.map(\.frame.minY).min() : beams.map(\.frame.minY).max()
                    theirs += beams.filter { $0.frame.minY == outer }.map {
                        "\(voice) \(moment(line, $0.frame.minX + 0.5)) \(moment(line, $0.frame.maxX - 0.5))"
                    }
                    theirs += line.rhythm.flags.filter { $0.voice == voice }.map {
                        "\(voice) \(moment(line, $0.x)) flag"
                    }
                }
            }
            let marks = layout(song).lines.compactMap(\.staff?.rhythm)
            let ours =
                marks.flatMap(\.beams).filter { $0.level == 1 }.map {
                    "\($0.first.voice + 1) \($0.first.bar):\($0.first.tick) \($0.last.bar):\($0.last.tick)"
                }
                + marks.flatMap(\.flags).map {
                    "\($0.beat.voice + 1) \($0.beat.bar):\($0.beat.tick) flag"
                }
            #expect(ours.count > 300)
            #expect(ours.sorted() == theirs.sorted(), "\(path)")
        }
    }

    // MARK: Rests

    /// All of them (1a): as many as the file has, each where its beat is.
    @Test func everyRestOfBothVoices() throws {
        for (path, expected) in [(softSpot, 82), (noPunctuation, 47)] {
            var count = 0
            for line in layout(try file(path)).lines {
                let staff = try #require(line.staff)
                for rest in staff.rhythm.rests {
                    let bar = try #require(line.bars.first { $0.index == rest.beat.bar })
                    let x = try #require(bar.moments.first { $0.tick == rest.beat.tick }?.x)
                    #expect(abs(rest.frame.midX - x) < 0.001)
                    count += 1
                }
            }
            #expect(count == expected, "\(path)")
        }
    }

    @Test func restsHaveTheirLength() throws {
        let marks = try rhythm([
            ([rest(-2)], []), ([rest(-1), rest(0), rest(1), rest(2), rest(3), rest(3)], []),
        ])
        #expect(
            marks.rests.map(\.glyph) == [
                .rest(-2), .rest(-1), .rest(0), .rest(1), .rest(2), .rest(3), .rest(3),
            ])
    }

    /// Alone in the middle; with a second voice, voice 1's above voice 2's and never touching.
    @Test func restsOfTwoVoicesKeepApart() throws {
        let alone = try staff([([rest(0), beat(0, 1, 0), rest(-1)], [])])
        let first = try #require(alone.rhythm.rests.first)
        #expect(abs(first.frame.midY - alone.lineYs[2]) < 1)
        let both = try rhythm([
            ([rest(0), rest(1), rest(1), rest(-1)], [rest(0), rest(0), rest(-1)])
        ])
        for upper in both.rests where upper.beat.voice == 0 {
            for lower in both.rests
            where lower.beat.voice == 1 && lower.beat.tick == upper.beat.tick {
                #expect(lower.frame.minY - upper.frame.maxY >= 0.4 * space)
            }
        }
        // The two rests that used to touch: Soft Spot bar 15.
        let rests = layout(try file(softSpot)).lines.flatMap { $0.staff?.rhythm.rests ?? [] }
            .filter { $0.beat.bar == 14 }
        #expect(rests.count > 2)
        for (index, one) in rests.enumerated() {
            for other in rests[(index + 1)...] { #expect(!one.frame.intersects(other.frame)) }
        }
    }

    /// A block rest pushed off the staff by the other voice gets a short line to hang from.
    @Test func blockRestsOutsideTheStaffHaveAShortLine() throws {
        let inside = try rhythm([([rest(-1), beat(-1, 1, 0)], [])])
        #expect(inside.restLines.isEmpty)
        // Voice 2 plays high above voice 1's rest.
        let outside = try staff([([rest(-1), beat(-1, 1, 0)], [beat(-1, 1, 8), beat(-1, 5, 0)])])
        let rest = try #require(outside.rhythm.rests.first)
        try #require(rest.frame.maxY < outside.lineYs[0])
        let line = try #require(outside.rhythm.restLines.first)
        #expect(line.minX < rest.frame.minX && line.maxX > rest.frame.maxX)
        #expect(abs(line.midY - rest.frame.maxY) < 0.6)
    }

    // MARK: Dots

    @Test func dotsStandInASpaceAfterTheHead() throws {
        // E5 is in a space, B4 on the middle line: its dot goes up (voice 1) or down (voice 2).
        for (voice, string, offset) in [(0, 1, 0.0), (0, 2, -0.5), (1, 2, 0.5)] {
            let own = [beat(0, string, 0, dotted: true), beat(1, string, 0), rest(-1)]
            let staff = try staff([voice == 0 ? (own, [rest(-2)]) : ([rest(-2)], own)])
            try #require(staff.rhythm.dots.count == 1)
            let dot = staff.rhythm.dots[0].frame
            let head = try #require(heads(staff, staff.rhythm.dots[0].beat).first?.frame)
            #expect(dot.minX > head.maxX && dot.minX < head.maxX + space)
            #expect(abs(dot.midY - head.midY - CGFloat(offset) * space) < 0.001)
        }
        let rested = try rhythm([([rest(0, dotted: true), beat(1, 1, 0), rest(-1)], [])])
        #expect(rested.dots.count == 1)
        #expect(
            (rested.dots.first?.frame.minX ?? 0) > (rested.rests.first?.frame.maxX ?? .infinity))
    }

    // MARK: Tuplets

    /// Just the number over a beam; a bracket where there is none (2a).
    @Test func onlyUnbeamedTupletsHaveABracket() throws {
        let marks = try rhythm([
            (
                [
                    beat(1, 1, 0, tuplet: 3), beat(1, 1, 1, tuplet: 3), beat(1, 1, 3, tuplet: 3),
                    beat(1, 1, 0, tuplet: 3), rest(1, tuplet: 3), beat(1, 1, 0, tuplet: 3),
                    beat(0, 1, 0, tuplet: 3), beat(0, 1, 1, tuplet: 3), beat(0, 1, 3, tuplet: 3),
                ], [rest(-2)]
            )
        ])
        try #require(marks.tuplets.count == 3)
        #expect(marks.tuplets.map(\.number) == [3, 3, 3])
        #expect(marks.tuplets.map(\.bracket.isEmpty) == [true, false, false])
        #expect(marks.tuplets.map(\.beat.tick) == [0, 960, 1920])
        for tuplet in marks.tuplets {
            let stems = marks.stems.filter {
                $0.beat.tick >= tuplet.beat.tick && $0.beat.tick < tuplet.beat.tick + 640
            }
            for stem in stems { #expect(!stem.frame.intersects(tuplet.frame)) }
            for beam in marks.beams {
                #expect(
                    tuplet.frame.maxY < max(beam.start.y, beam.end.y)
                        || tuplet.frame.minX > beam.end.x)
            }
        }
    }

    // MARK: Ties

    /// Every held note is tied to the note it continues, once; twice over a line break.
    @Test func everyHeldNoteIsTied() throws {
        for path in [softSpot, noPunctuation] {
            let song = try file(path)
            let held = StaffNotes(song: song, track: 0).bars.joined().flatMap(\.notes)
                .filter(\.isHeld).count
            let lines = layout(song).lines
            var whole = 0
            var halves = (0, 0)
            for line in lines {
                let staff = try #require(line.staff)
                for tie in staff.rhythm.ties {
                    #expect(tie.end.x - tie.start.x >= 1.1 * space, "\(path) \(tie)")
                    #expect(tie.start.y == tie.end.y)
                    if tie.from != nil && tie.to != nil { whole += 1 }
                    if tie.to == nil {
                        halves.0 += 1
                        #expect(tie.end.x <= line.staffRight)
                    }
                    if tie.from == nil {
                        halves.1 += 1
                        #expect(tie.start.x > staff.clef.maxX)
                    }
                    for end in [tie.from, tie.to].compactMap({ $0 }) {
                        #expect(heads(staff, end).contains { $0.string == tie.string })
                    }
                }
            }
            #expect(halves.0 == halves.1)
            #expect(whole + halves.0 == held, "\(path)")
            #expect(held > 50)
        }
    }

    @Test func aTieOverALineBreakHasBothHalves() throws {
        let bar = ([beat(-1, 1, 0), beat(-1, 1, 3)], [Beat]())
        let next = ([beat(-1, 1, 0, held: true), beat(-1, 1, 0)], [Beat]())
        let lines = layout(try song([bar, next]), width: 130).lines
        try #require(lines.count == 2)
        let one = try #require(lines[0].staff?.rhythm.ties)
        let two = try #require(lines[1].staff?.rhythm.ties)
        #expect(one.map(\.from?.tick) == [1920] && one.first?.to == nil)
        #expect(two.map(\.to?.tick) == [0] && two.first?.from == nil)
    }

    @Test func tiesCurveAwayFromTheOtherVoiceAndSplitInChords() throws {
        let marks = try rhythm([
            (
                [beat(-1, 1, 0), beat(-1, 1, 0, held: true)],
                [beat(-1, 5, 0), beat(-1, 5, 0, held: true)]
            ),
            ([beat(-1, [(1, 0), (5, 3)]), beat(-1, [(1, 0), (5, 3)], held: true)], []),
        ])
        #expect(marks.ties.filter { $0.from?.bar == 0 }.map { $0.bend < 0 } == [true, false])
        let chord = marks.ties.filter { $0.from?.bar == 1 }.sorted { $0.start.y < $1.start.y }
        #expect(chord.map { $0.bend < 0 } == [true, false])
    }

    // MARK: Together

    /// The staff shows the rhythm, so the tab has no marks of its own (3a).
    @Test func theTabHasNoRhythmWhileTheStaffIsShown() throws {
        let song = try file(softSpot)
        for style in RhythmStyle.allCases {
            let both = layout(song, rhythm: style)
            #expect(both.lines.allSatisfy { $0.rhythm == TabLayout.Rhythm() })
            #expect(both == layout(song))
            #expect(
                TabLayout(song: song, track: 0, width: 760, rhythm: style).lines
                    .contains { $0.rhythm != TabLayout.Rhythm() })
        }
    }

    /// Nothing covers a mark of another moment, no beam cuts a head, and it all fits its room.
    @Test(arguments: [500, 760, 1000])
    func marksKeepClear(width: Int) throws {
        for path in [softSpot, noPunctuation] {
            for line in layout(try file(path), width: CGFloat(width)).lines {
                let staff = try #require(line.staff)
                let marks = staff.rhythm
                #expect(line.staffRight <= CGFloat(width) + 0.001)
                typealias Box = (beat: StaffRhythm.Beat, what: String, frame: CGRect)
                let heads: [Box] = staff.heads.map {
                    (.init(bar: $0.bar, tick: $0.tick, voice: $0.voice), "head", $0.frame)
                }
                let symbols: [Box] =
                    marks.flags.map { ($0.beat, "flag", $0.frame) }
                    + marks.rests.map { ($0.beat, "rest", $0.frame) }
                    + marks.dots.map { ($0.beat, "dot", $0.frame) }
                let stems: [Box] = marks.stems.map { ($0.beat, "stem", $0.frame) }
                for one in symbols {
                    let box = one.frame.insetBy(dx: 0.3, dy: 0.3)
                    let place = "\(path) bar \(one.beat.bar + 1) tick \(one.beat.tick) \(one.what)"
                    for other in heads + symbols + stems
                    where (other.beat.bar, other.beat.tick) != (one.beat.bar, one.beat.tick) {
                        #expect(!box.intersects(other.frame), "\(place) × \(other.what)")
                    }
                    for sign in staff.signs {
                        #expect(!box.intersects(sign.frame), "\(place) × sign")
                    }
                    if one.what == "rest" {
                        for head in heads {
                            #expect(!box.intersects(head.frame), "\(place) × head")
                        }
                    }
                }
                for stem in stems {
                    for head in heads
                    where (head.beat.bar, head.beat.tick) != (stem.beat.bar, stem.beat.tick) {
                        #expect(!stem.frame.insetBy(dx: 0.1, dy: 0.1).intersects(head.frame))
                    }
                }
                for beam in marks.beams {
                    for (_, _, head) in heads
                    where head.maxX > beam.start.x + 0.5 && head.minX < beam.end.x - 0.5 {
                        let share = (head.midX - beam.start.x) / (beam.end.x - beam.start.x)
                        let edge =
                            beam.start.y + (beam.end.y - beam.start.y) * min(max(share, 0), 1)
                        let (top, bottom) = (
                            min(edge, edge + beam.depth), max(edge, edge + beam.depth)
                        )
                        #expect(
                            bottom < head.minY || top > head.maxY,
                            "\(path) bar \(beam.first.bar + 1) beam × head")
                    }
                }
                let all =
                    (symbols + stems).map(\.frame)
                    + marks.beams.flatMap(\.corners).map {
                        CGRect(origin: $0, size: .zero)
                    }
                for frame in all {
                    #expect(frame.minY >= staff.frame.minY && frame.maxY <= staff.frame.maxY)
                }
            }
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

    @Test(arguments: ["notation-rhythm", "notation-rhythm-dark"])
    func songSnapshot(name: String) throws {
        try check(layout(try file(softSpot)), lines: 0..<4, named: name)
    }

    /// Made up: one voice alone, tuplets, dots, semiquavers, ties and rests.
    @Test func exampleSnapshot() throws {
        let example = try song([
            (
                [
                    beat(1, 4, 2, tuplet: 3), beat(1, 3, 0, tuplet: 3), beat(1, 3, 2, tuplet: 3),
                    beat(1, 1, 3, tuplet: 3), rest(1, tuplet: 3), beat(1, 1, 0, tuplet: 3),
                    beat(0, 1, 0, tuplet: 3), beat(0, 2, 1, tuplet: 3), beat(0, 2, 0, tuplet: 3),
                ], []
            ),
            (
                [
                    beat(1, 2, 0, dotted: true), beat(2, 1, 0), beat(2, 1, 3), beat(2, 1, 1),
                    beat(2, 1, 0), beat(2, 2, 3), beat(-1, 1, 0),
                ], []
            ),
            (
                [
                    beat(0, [(1, 0), (2, 1)], held: false), beat(0, [(1, 0), (2, 1)], held: true),
                    rest(-1, dotted: false),
                ],
                [beat(-1, 5, 3, dotted: true), beat(1, 5, 3, held: true), rest(1)]
            ),
            (
                [rest(1), beat(3, 1, 0), beat(3, 1, 1), beat(2, 1, 3), beat(0, 1, 0), rest(-1)],
                [beat(-2, 6, 0)]
            ),
        ])
        let layout = layout(example)
        try check(layout, lines: 0..<layout.lines.count, named: "notation-rhythm-example")
    }
}
