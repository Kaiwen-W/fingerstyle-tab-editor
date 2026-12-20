import CoreGraphics
import Foundation
import Testing

@testable import TabKit
@testable import TabRender

/// Playing techniques (S2.6, option A of the mockups, as in the user's reference): arcs with H and
/// P over hammer-ons and pull-offs, slide lines with "sl.", vibrato, bends, accents, staccato and
/// harmonic names in a row above the tab; X, (5), <12> and grace notes in the numbers.
@Suite struct TechniqueLayoutTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private let noPunctuation = "gp5-examples/no-punctuation.gp5"
    /// One technique per quarter note on the G string's 5th fret, four per bar (see
    /// `tools/pygp/pygp.py`, `technique_beats`).
    private let techniques = "Fixtures/generated/techniques.gp5"
    private let style = TabStyle.standard

    private func song(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    private func layout(
        _ song: Song, width: CGFloat = 760, rhythm: RhythmStyle? = .aboveAndBelow
    ) -> TabLayout {
        TabLayout(song: song, track: 0, width: width, rhythm: rhythm)
    }

    /// Bar `index` (0-based) and its line.
    private func bar(
        _ layout: TabLayout, _ index: Int
    ) throws -> (line: TabLayout.Line, bar: TabLayout.Bar) {
        let line = layout.lines[try #require(layout.lineIndex(ofBar: index))]
        return (line, try #require(line.bars.first { $0.index == index }))
    }

    /// The fret numbers on `string` in a bar, left to right.
    private func numbers(_ bar: TabLayout.Bar, string: Int) -> [TabLayout.NoteMark] {
        bar.notes.filter { $0.string == string && $0.kind == .fret }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    private func texts(
        _ line: TabLayout.Line, _ kind: TabLayout.Techniques.Text.Kind
    ) -> [TabLayout.Techniques.Text] {
        line.techniques.texts.filter { $0.kind == kind }.sorted { $0.frame.minX < $1.frame.minX }
    }

    private func isInRow(_ frame: CGRect, _ line: TabLayout.Line) -> Bool {
        guard let row = line.techniques.row else { return false }
        return frame.minY >= row.lowerBound - 0.001 && frame.maxY <= row.upperBound + 0.001
    }

    private func midpoint(_ a: TabLayout.NoteMark, _ b: TabLayout.NoteMark) -> CGFloat {
        (a.frame.midX + b.frame.midX) / 2
    }

    // MARK: Hammer-ons and pull-offs

    @Test func hammerOnsAndPullOffsGetOneArcPerRun() throws {
        // No Punctuation bar 7, top string: 3, 2 and 0 joined by two pull-offs, then 2.
        let layout = layout(try song(noPunctuation))
        let (line, bar) = try bar(layout, 6)
        let e = numbers(bar, string: 1)
        try #require(e.map(\.text) == ["3", "2", "0", "2"])
        let arcs = line.techniques.arcs.filter {
            $0.string == 1 && $0.from.x > bar.left && $0.from.x < bar.right
        }
        #expect(arcs.count == 1)
        let arc = try #require(arcs.first)
        #expect(arc.from.x > e[0].frame.minX && arc.from.x < e[0].frame.maxX)
        #expect(arc.to.x > e[2].frame.minX && arc.to.x < e[2].frame.maxX)
        #expect(arc.from.y < e[0].frame.minY && arc.to.y < e[2].frame.minY)
        #expect(arc.lift > 0)
        // P over each pull-off, in the row, between its two notes.
        let letters = texts(line, .pull).filter {
            $0.frame.midX > bar.left && $0.frame.midX < bar.right
        }
        #expect(letters.map(\.text) == ["P", "P"])
        for (letter, x) in zip(letters, [midpoint(e[0], e[1]), midpoint(e[1], e[2])]) {
            #expect(abs(letter.frame.midX - x) < 0.5)
            #expect(isInRow(letter.frame, line))
        }

        // Soft Spot bar 2, B string: 2 hammered on to 3 gets an arc and an H.
        let soft = self.layout(try song(softSpot))
        let (softLine, softBar) = try self.bar(soft, 1)
        let b = numbers(softBar, string: 2)
        try #require(b.map(\.text) == ["2", "3", "0"])
        let hammer = try #require(
            softLine.techniques.arcs.first {
                $0.string == 2 && $0.from.x > b[0].frame.minX && $0.from.x < b[0].frame.maxX
            })
        #expect(hammer.to.x > b[1].frame.minX && hammer.to.x < b[1].frame.maxX)
        let letter = try #require(
            texts(softLine, .hammer).first { abs($0.frame.midX - midpoint(b[0], b[1])) < 0.5 })
        #expect(letter.text == "H")
        #expect(isInRow(letter.frame, softLine))
    }

    // MARK: Slides

    @Test func slidesAreLinesBetweenTheNumbersWithSl() throws {
        // No Punctuation bar 3, B string: 3, then 5 sliding down to 3, then a pull-off to 0.
        let layout = layout(try song(noPunctuation))
        let (line, bar) = try bar(layout, 2)
        let b = numbers(bar, string: 2)
        try #require(b.map(\.text) == ["3", "5", "3", "0"])
        let down = try #require(
            line.techniques.slides.first {
                $0.kind == .between && $0.string == 2 && $0.from.x > b[1].frame.midX
                    && $0.from.x < b[2].frame.midX
            })
        #expect(down.from.x >= b[1].frame.maxX && down.to.x <= b[2].frame.minX)
        #expect(down.to.y > down.from.y)  // a lower fret: the line falls
        let sl = try #require(
            texts(line, .slide).first { abs($0.frame.midX - midpoint(b[1], b[2])) < 0.5 })
        #expect(sl.text == "sl.")
        #expect(isInRow(sl.frame, line))

        // Soft Spot bar 2, top string: 3 slides up to 5; the line rises.
        let soft = self.layout(try song(softSpot))
        let (softLine, softBar) = try self.bar(soft, 1)
        let e = numbers(softBar, string: 1)
        try #require(Array(e.map(\.text).prefix(2)) == ["3", "5"])
        let up = try #require(
            softLine.techniques.slides.first { $0.kind == .between && $0.string == 1 })
        #expect(up.from.x >= e[0].frame.maxX && up.to.x <= e[1].frame.minX)
        #expect(up.to.y < up.from.y)
    }

    @Test func slidingIntoAndOutOfANote() throws {
        // Techniques file bar 5: legato slide, slide out (down and up), slide in (from below and
        // from above), natural harmonic.
        let layout = layout(try song(techniques))
        let (line, bar) = try bar(layout, 4)
        let g = numbers(bar, string: 3)
        try #require(g.count == 4)
        let out = line.techniques.slides.filter {
            $0.kind == .outOf && $0.from.x >= g[1].frame.maxX && $0.to.x < g[2].frame.minX
        }
        #expect(out.count == 2)
        #expect(Set(out.map { $0.to.y > $0.from.y }) == [true, false])
        let into = line.techniques.slides.filter {
            $0.kind == .into && $0.from.x > g[1].frame.maxX && $0.to.x <= g[2].frame.minX
        }
        #expect(into.count == 2)
        #expect(Set(into.map { $0.to.y > $0.from.y }) == [true, false])
        for slide in out + into { #expect(slide.string == 3) }
    }

    // MARK: Vibrato and bends

    @Test func vibratoIsAWavyLineInTheRow() throws {
        // Soft Spot bar 3: the top string's 2 is a half note with vibrato.
        let layout = layout(try song(softSpot))
        let (line, bar) = try bar(layout, 2)
        let note = try #require(numbers(bar, string: 1).first)
        let wave = try #require(
            line.techniques.vibratos.first {
                $0.from < note.frame.maxX && $0.to > note.frame.maxX
            })
        #expect(!wave.isWide)
        // It lasts as long as the note: half the bar.
        #expect(wave.to > note.frame.midX + (bar.right - bar.left) * 0.3)
        #expect(wave.to <= bar.right)
        let row = try #require(line.techniques.row)
        #expect(row.contains(wave.y - 2) && row.contains(wave.y + 2))

        // Wide (beat) vibrato: techniques file, bar 9, second beat.
        let tech = self.layout(try song(techniques))
        let (techLine, techBar) = try self.bar(tech, 8)
        let second = numbers(techBar, string: 3)[1]
        let wide = try #require(
            techLine.techniques.vibratos.first { abs($0.from - second.frame.midX) < 8 })
        #expect(wide.isWide)
    }

    @Test func bendLabels() {
        let labels = [1, 2, 3, 4, 6, 8].map { LayoutBuilder.bendLabel(quarterTones: $0) }
        #expect(labels == ["¼", "½", "¾", "full", "1½", "2"])
    }

    @Test func bendsAreArrowsUpToTheirAmount() throws {
        // Techniques file bar 4, first beat: bent up two semitones and held.
        var song = try song(techniques)
        let layout = layout(song)
        let (line, bar) = try bar(layout, 3)
        let note = numbers(bar, string: 3)[0]
        try #require(line.techniques.bends.count == 1)
        let bend = line.techniques.bends[0]
        #expect(bend.string == 3)
        #expect(bend.start.x >= note.frame.maxX && bend.start.x < note.frame.maxX + 3)
        #expect(abs(bend.start.y - note.frame.midY) < note.frame.height)
        let row = try #require(line.techniques.row)
        #expect(row.contains(bend.tip.y))
        #expect(bend.tip.x > bend.start.x)
        #expect(bend.release == nil)
        let label = try #require(texts(line, .bend).first)
        #expect(label.text == "full")
        #expect(abs(label.frame.midX - bend.tip.x) < 0.5 && label.frame.maxY < bend.tip.y)
        #expect(isInRow(label.frame, line))

        // Bent up and released: a second arrow comes back down towards the string.
        func bent(_ points: [(Int32, Int32)]) throws -> TabLayout.Techniques.Bend {
            song.tracks[0].measures[3].voices[0].beats[0].notes[0].effects?.bend?.points =
                points.map { BendPoint(position: $0.0, value: $0.1, vibrato: false) }
            let line = self.layout(song).lines[try #require(self.layout(song).lineIndex(ofBar: 3))]
            return try #require(line.techniques.bends.first)
        }
        let released = try bent([(0, 0), (20, 50), (40, 50), (60, 0)])
        let back = try #require(released.release)
        #expect(back.x > released.tip.x)
        #expect(abs(back.y - note.frame.minY) < 5)
        // Bent half a step before it's played: the arrow goes straight up.
        let before = try bent([(0, 25), (60, 25)])
        #expect(abs(before.tip.x - before.start.x) < 0.001)
        #expect(before.release == nil)
    }

    // MARK: Notes

    @Test func deadGhostAndNaturalHarmonicNotesAreWrittenInTheNumber() throws {
        let tech = layout(try song(techniques))
        #expect(numbers(try bar(tech, 2).bar, string: 3).first?.text == "X")
        #expect(numbers(try bar(tech, 1).bar, string: 3).last?.text == "(5)")
        #expect(numbers(try bar(tech, 4).bar, string: 3).last?.text == "<5>")
        // No Punctuation opens with natural harmonics at the 12th fret.
        let first = try bar(layout(try song(noPunctuation)), 0).bar
        #expect(first.notes.filter { $0.text == "<12>" }.count == 3)
    }

    @Test func graceNotesSitJustBeforeTheirNote() throws {
        // Techniques file bar 4, second beat: a grace note at the 3rd fret, hammered on.
        let layout = layout(try song(techniques))
        let (line, bar) = try bar(layout, 3)
        let g = numbers(bar, string: 3)
        let main = g[1]
        let grace = try #require(bar.notes.first { $0.kind == .grace })
        #expect(grace.text == "3" && grace.string == 3)
        #expect(grace.frame.maxX < main.frame.minX && grace.frame.maxX > main.frame.minX - 6)
        #expect(grace.frame.height < main.frame.height)
        #expect(abs(grace.frame.midY - main.frame.midY) < 0.001)
        #expect(grace.frame.minX - g[0].frame.maxX >= style.numberGap)
        let arc = try #require(
            line.techniques.arcs.first {
                $0.from.x > grace.frame.minX && $0.from.x < grace.frame.maxX
            })
        #expect(arc.to.x > main.frame.minX && arc.to.x < main.frame.maxX)
    }

    // MARK: Above the beat

    @Test func accentsAndStaccatoSitAboveTheirBeat() throws {
        let layout = layout(try song(techniques))
        // Bar 2: vibrato, heavy accent, accent, ghost note.
        let (line, bar) = try bar(layout, 1)
        let g = numbers(bar, string: 3)
        let row = try #require(line.techniques.row)
        let heavy = try #require(line.techniques.articulations.first { $0.kind == .heavyAccent })
        let accent = try #require(line.techniques.articulations.first { $0.kind == .accent })
        #expect(abs(heavy.center.x - g[1].frame.midX) < 0.001)
        #expect(abs(accent.center.x - g[2].frame.midX) < 0.001)
        #expect(row.contains(heavy.center.y) && row.contains(accent.center.y))
        // Bar 1: hammer-on, let ring, staccato, palm mute.
        let (first, firstBar) = try self.bar(layout, 0)
        let staccato = try #require(
            first.techniques.articulations.first { $0.kind == .staccato })
        #expect(abs(staccato.center.x - numbers(firstBar, string: 3)[2].frame.midX) < 0.001)
        #expect(first.techniques.row?.contains(staccato.center.y) == true)
    }

    @Test func artificialAndTappedHarmonicsAreNamed() throws {
        // Bar 6: artificial, tapped (at the 12th fret), pinch, semi. Pinch and semi harmonics
        // aren't shown (plan: kept in the file only).
        let layout = layout(try song(techniques))
        let (line, bar) = try bar(layout, 5)
        let g = numbers(bar, string: 3)
        #expect(g.map(\.text) == ["5", "5", "5", "5"])
        let names = texts(line, .harmonic)
        #expect(names.map(\.text) == ["A.H.", "T.H. 12"])
        for (name, note) in zip(names, g) {
            #expect(abs(name.frame.midX - note.frame.midX) < 0.001)
            #expect(isInRow(name.frame, line))
        }
    }

    // MARK: The row

    @Test func theRowIsAddedOnlyToLinesThatUseIt() throws {
        let song = try song(softSpot)
        // The same song with every technique taken out.
        var plain = song
        for m in plain.tracks[0].measures.indices {
            for v in plain.tracks[0].measures[m].voices.indices {
                for b in plain.tracks[0].measures[m].voices[v].beats.indices {
                    plain.tracks[0].measures[m].voices[v].beats[b].effects = nil
                    for n in plain.tracks[0].measures[m].voices[v].beats[b].notes.indices {
                        plain.tracks[0].measures[m].voices[v].beats[b].notes[n].effects = nil
                    }
                }
            }
        }
        for rhythm in [nil, .underTab, .aboveAndBelow, .onNumbers] as [RhythmStyle?] {
            let with = layout(song, rhythm: rhythm)
            let without = layout(plain, rhythm: rhythm)
            let place = "\(rhythm.map(\.rawValue) ?? "no rhythm")"
            #expect(
                with.lines.map { $0.bars.map(\.index) }
                    == without.lines.map { $0.bars.map(\.index) }, "\(place)")
            #expect(without.lines.allSatisfy { $0.techniques.row == nil }, "\(place)")
            // The Intro (bars 1–4) has a slide and a hammer-on in bar 2.
            #expect(with.lines.first?.techniques.row != nil, "\(place)")
            for (a, b) in zip(with.lines, without.lines) {
                let extra: CGFloat = a.techniques.row == nil ? 0 : style.techniqueRowHeight
                #expect(a.height == b.height + extra, "\(place)")
                #expect(a.staffTop - a.top == b.staffTop - b.top + extra, "\(place)")
                if let row = a.techniques.row {
                    #expect(row.upperBound - row.lowerBound == style.techniqueRowHeight)
                }
            }
        }
        // Style B: the row is right above the strings, and voice 1's rhythm moves up over it.
        let split = layout(song).lines[0]
        let row = try #require(split.techniques.row)
        #expect(row.upperBound == split.staffTop)
        #expect(
            split.rhythm.stems.filter { $0.voice == 1 }.allSatisfy { $0.bottom < row.lowerBound })
        // Style C: stems start at the numbers, so the row goes above the rhythm.
        let numbers = layout(song, rhythm: .onNumbers).lines[0]
        let high = try #require(numbers.techniques.row)
        #expect(
            numbers.rhythm.beams.filter { $0.voice == 1 }.allSatisfy {
                $0.frame.minY > high.upperBound
            })
    }

    @Test(arguments: [nil, RhythmStyle.underTab, .aboveAndBelow, .onNumbers])
    func theRowStaysClearOfTheRhythmAndTheLabels(rhythm: RhythmStyle?) throws {
        var rows = 0
        for path in RepoFiles.allFixtures {
            let song = try song(path)
            for width in [250, 400, 760, 1100] as [CGFloat] {
                for (number, line) in layout(song, width: width, rhythm: rhythm).lines.enumerated()
                {
                    let place = "\(path), width \(width), line \(number + 1)"
                    let t = line.techniques
                    for arc in t.arcs {
                        #expect(
                            arc.from.x >= line.staffLeft && arc.to.x <= line.staffRight, "\(place)")
                    }
                    for slide in t.slides {
                        let xs = [slide.from.x, slide.to.x]
                        #expect(
                            xs.allSatisfy { $0 >= line.staffLeft && $0 <= line.staffRight },
                            "\(place)")
                    }
                    guard let row = t.row else {
                        #expect(
                            t.texts.isEmpty && t.vibratos.isEmpty && t.articulations.isEmpty,
                            "\(place)")
                        continue
                    }
                    rows += 1
                    // Below the bar numbers and section names, above the strings.
                    for label in line.labels where label.kind != .stringName {
                        #expect(label.frame.maxY <= row.lowerBound + 0.001, "\(place)")
                    }
                    #expect(row.upperBound <= line.staffTop + 0.001, "\(place)")
                    // No rhythm mark reaches into it.
                    let r = line.rhythm
                    let marks =
                        r.stems.map(\.frame) + r.beams.map(\.frame)
                        + r.rests.map {
                            CGRect(x: $0.center.x, y: $0.center.y - 7.5, width: 0, height: 15)
                        }
                        + r.tuplets.map {
                            CGRect(x: $0.center.x, y: $0.center.y - 4, width: 0, height: 8)
                        }
                        + r.flags.map {
                            CGRect(x: $0.x, y: $0.stemUp ? $0.y : $0.y - 15, width: 0, height: 15)
                        }
                    for mark in marks {
                        #expect(
                            mark.maxY <= row.lowerBound + 0.001
                                || mark.minY >= row.upperBound - 0.001,
                            "\(place)")
                    }
                    // What's written in the row stays in it and apart.
                    for text in t.texts { #expect(isInRow(text.frame, line), "\(place)") }
                    for wave in t.vibratos { #expect(row.contains(wave.y), "\(place)") }
                    for mark in t.articulations { #expect(row.contains(mark.center.y), "\(place)") }
                    for (index, text) in t.texts.enumerated() {
                        for other in t.texts[(index + 1)...] {
                            #expect(
                                !text.frame.intersects(other.frame),
                                "\(place): \(text.text) \(other.text)")
                        }
                    }
                }
            }
        }
        #expect(rows > 20)
    }

    // MARK: Pictures

    @Test func theGP500TwinLaysOutTheSame() throws {
        let a = layout(try song(techniques))
        let b = layout(try song("Fixtures/generated/techniques-500.gp5"))
        #expect(a.lines == b.lines)
    }

    /// Every technique in the generated file, with rhythm in the app's default style.
    @Test(arguments: ["techniques", "techniques-dark"])
    func snapshot(name: String) throws {
        let dark = name.hasSuffix("dark")
        let layout = layout(try song(techniques))
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<layout.lines.count, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }
}
