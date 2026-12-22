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

    @Test func pairedSlidesMeetAtTheStringBesideTheNote() throws {
        let (line, bar) = try bar(layout(try song(techniques)), 4)
        let stringY = line.stringYs[2]
        let outgoing = line.techniques.slides.filter { $0.kind == .outOf }
        let incoming = line.techniques.slides.filter { $0.kind == .into }
        let notes = numbers(bar, string: 3)
        try #require(outgoing.count == 2 && incoming.count == 2 && notes.count == 4)

        let outTip = CGPoint(x: notes[1].frame.maxX + 2, y: stringY)
        let inTip = CGPoint(x: notes[2].frame.minX - 2, y: stringY)
        #expect(outgoing.allSatisfy { $0.from == outTip && $0.to.x > outTip.x })
        #expect(incoming.allSatisfy { $0.to == inTip && $0.from.x < inTip.x })
        #expect(Set(outgoing.map(\.to.y)) == [stringY - 3, stringY + 3])
        #expect(Set(incoming.map(\.from.y)) == [stringY - 3, stringY + 3])
    }

    @Test(arguments: [false, true])
    func singleSlidesKeepTheirSlant(_ upward: Bool) throws {
        var input = try song(techniques)
        input.tracks[0].measures[4].voices[0].beats[1].notes[0].effects?.slide =
            upward ? 0x08 : 0x04
        input.tracks[0].measures[4].voices[0].beats[2].notes[0].effects?.slide =
            upward ? 0x10 : 0x20
        let (line, _) = try bar(layout(input), 4)
        let stringY = line.stringYs[2]
        let direction: CGFloat = upward ? -1 : 1
        let outgoing = line.techniques.slides.filter { $0.kind == .outOf }
        let incoming = line.techniques.slides.filter { $0.kind == .into }
        try #require(outgoing.count == 1 && incoming.count == 1)
        #expect(outgoing[0].from.y == stringY - direction * 1.5)
        #expect(outgoing[0].to.y == stringY + direction * 3)
        #expect(incoming[0].from.y == stringY - direction * 3)
        #expect(incoming[0].to.y == stringY + direction * 1.5)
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

    @Test(arguments: ["5", "12", "(5)"])
    func naturalHarmonicBracketsAreCompactAndCentred(_ body: String) throws {
        let rendered: TabLayout
        let note: TabLayout.NoteMark
        if body == "12" {
            rendered = layout(try song(noPunctuation), rhythm: nil)
            note = try #require(try bar(rendered, 0).bar.notes.first { $0.text == "<12>" })
        } else {
            var input = try song(techniques)
            input.tracks[0].measures[4].voices[0].beats[3].notes[0].isGhost = body == "(5)"
            rendered = layout(input, rhythm: nil)
            note = try #require(numbers(try bar(rendered, 4).bar, string: 3).last)
        }
        let frame = note.frame
        let fretFont = TabFonts(style: style).fret
        #expect(note.text == "<\(body)>")
        #expect(abs(frame.width - TabFonts.width(note.text, font: fretFont)) < 0.001)

        // Inspect the ink in each bracket separately at eight pixels per point.
        let scale: CGFloat = 8
        let crop = frame.insetBy(dx: 0, dy: -1)
        let width = Int(ceil(crop.width * scale))
        let height = Int(ceil(crop.height * scale))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -crop.minX, y: -crop.minY)
        TabDrawing.draw(rendered, in: context, colors: .light, rect: crop)

        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let halfBody = TabFonts.width(body, font: fretFont) / 2
        var left = CGRect.null
        var right = CGRect.null
        for y in 0..<height {
            for x in 0..<width where bytes[y * context.bytesPerRow + x] < 128 {
                let pixel = CGRect(
                    x: crop.minX + CGFloat(x) / scale, y: crop.minY + CGFloat(y) / scale,
                    width: 1 / scale, height: 1 / scale)
                if pixel.maxX <= frame.midX - halfBody { left = left.union(pixel) }
                if pixel.minX >= frame.midX + halfBody { right = right.union(pixel) }
            }
        }
        for bracket in [left, right] {
            #expect((4.9...5.22).contains(bracket.width), "\(body) bracket depth: \(bracket.width)")
            #expect(
                (5.3...6.3).contains(bracket.height), "\(body) bracket height: \(bracket.height)")
            #expect(
                abs(bracket.midY - frame.midY) <= 0.2, "\(body) bracket centre: \(bracket.midY)")
        }
        #expect(abs(frame.midX - left.minX - (right.maxX - frame.midX)) <= 0.2)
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
        #expect(names.map(\.text) == ["AH", "T.H. 12"])
        for (name, note) in zip(names, g) {
            #expect(abs(name.frame.midX - note.frame.midX) < 0.001)
            #expect(isInRow(name.frame, line))
        }
        try #require(names.count == 2)
        #expect(abs(names[0].frame.midY - names[1].frame.midY) < 0.001)
        let row = try #require(line.techniques.row)
        #expect(row.upperBound - row.lowerBound == style.techniqueRowHeight)
        #expect(bar.notes.filter { $0.kind == .touchFret }.map(\.text) == ["<17>"])
        #expect(line.techniques.ranges.allSatisfy { $0.text != "AH" })
    }

    private func artificialNote(
        string: Int, fret: Int8, semitone: UInt8, accidental: Int8 = 0, octave: UInt8 = 1
    ) -> Note {
        Note(
            string: string, value: NoteValue(kind: 1, fret: fret),
            effects: NoteEffects(
                harmonic: .artificial(semitone: semitone, accidental: accidental, octave: octave)))
    }

    private func harmonicPassage(_ beats: [Beat]) throws -> Song {
        var input = try song(techniques)
        input.measureHeaders = Array(input.measureHeaders.prefix(1))
        input.tracks[0].measures = [Measure(voices: [Voice(beats: beats), Voice(beats: [])])]
        return input
    }

    @Test(arguments: [190.0, 250.0, 550.0])
    func artificialHarmonicsKeepBothFretsClearAtDifferentWidths(width: CGFloat) throws {
        // The reference's six-note passage, ending with 2<14> then 0<12> on the G string.
        let notes = [
            artificialNote(string: 2, fret: 3, semitone: 2),
            artificialNote(string: 2, fret: 3, semitone: 2),
            artificialNote(string: 2, fret: 0, semitone: 11),
            artificialNote(string: 2, fret: 0, semitone: 11),
            artificialNote(string: 3, fret: 2, semitone: 9),
            artificialNote(string: 3, fret: 0, semitone: 7),
        ]
        let bass = Beat(duration: 1, notes: [Note(string: 6, value: NoteValue(kind: 1, fret: 0))])
        let input = try harmonicPassage([bass] + notes.map { Beat(duration: 1, notes: [$0]) })
        let (line, bar) = try bar(layout(input, width: width), 0)
        let fretted = numbers(bar, string: 2) + numbers(bar, string: 3)
        let touches = bar.notes.filter { $0.kind == .touchFret }.sorted {
            $0.frame.minX < $1.frame.minX
        }
        #expect(fretted.map(\.text) == ["3", "3", "0", "0", "2", "0"])
        #expect(touches.map(\.text) == ["<15>", "<15>", "<12>", "<12>", "<14>", "<12>"])
        for (fret, touch) in zip(fretted, touches) {
            #expect(touch.string == fret.string)
            #expect(touch.frame.height < fret.frame.height)
            #expect(abs(touch.frame.midY - fret.frame.midY) < 0.001)
            #expect(touch.frame.minX > fret.frame.maxX)
            #expect(touch.frame.maxX < bar.right)
            #expect(
                !line.stringSegments[touch.string - 1].contains { $0.contains(touch.frame.midX) })
        }
        for (touch, next) in zip(touches, fretted.dropFirst()) {
            #expect(next.frame.minX - touch.frame.maxX >= style.numberGap * 2 - 0.001)
        }
        let range = try #require(line.techniques.ranges.first { $0.text == "AH" })
        #expect(line.techniques.ranges.filter { $0.text == "AH" }.count == 1)
        #expect(texts(line, .harmonic).isEmpty)
        #expect(isInRow(range.frame, line))
        #expect(abs(range.from - (try #require(fretted.first)).frame.midX) < 0.001)
        let last = try #require(fretted.last)
        #expect(range.to >= last.frame.midX && range.to <= last.frame.maxX + 3)
        #expect(range.hookOffset != 0)
    }

    @Test func artificialHarmonicRangesStopAtOrdinaryBeats() throws {
        let harmonic = artificialNote(string: 3, fret: 2, semitone: 9)
        var plain = harmonic
        plain.effects = nil
        let notes = [harmonic, harmonic, plain, harmonic]
        let (line, bar) = try bar(layout(try harmonicPassage(notes.map { Beat(notes: [$0]) })), 0)
        let frets = numbers(bar, string: 3)
        let range = try #require(line.techniques.ranges.first { $0.text == "AH" })
        #expect(line.techniques.ranges.filter { $0.text == "AH" }.count == 1)
        #expect(abs(range.from - frets[0].frame.midX) < 0.001)
        #expect(range.to >= frets[1].frame.midX && range.to < frets[2].frame.minX)
        let label = try #require(texts(line, .harmonic).first)
        #expect(texts(line, .harmonic).map(\.text) == ["AH"])
        #expect(abs(label.frame.midX - frets[3].frame.midX) < 0.001)
    }

    @Test func artificialHarmonicTouchFretFollowsStoredPitchAndOctave() throws {
        let notes = [
            // G string + fret 2 = A. E in the next octave sounds by touching 7 frets higher.
            artificialNote(string: 3, fret: 2, semitone: 5, accidental: -1),
            // A two octaves higher sounds by touching 5 frets above the played note.
            artificialNote(string: 3, fret: 2, semitone: 9, octave: 2),
        ]
        let input = try harmonicPassage(notes.map { Beat(notes: [$0]) })
        let bar = try bar(layout(input), 0).bar
        #expect(bar.notes.filter { $0.text.hasPrefix("<") }.map(\.text) == ["<9>", "<7>"])
    }

    @Test func artificialHarmonicsStayClearOfRhythmCirclesAndTechniqueLabels() throws {
        var harmonic = artificialNote(string: 3, fret: 2, semitone: 9)
        harmonic.isAccent = true
        let input = try harmonicPassage(
            Array(repeating: Beat(duration: -1, notes: [harmonic]), count: 2))
        let (line, bar) = try bar(layout(input, rhythm: .onNumbers), 0)
        let touches = bar.notes.filter { $0.kind == .touchFret }
        let circles = line.rhythm.circles
        try #require(touches.count == 2 && circles.count == 2)
        for (touch, circle) in zip(touches, circles) {
            #expect(touch.frame.minX >= circle.frame.maxX + 0.5)
        }
        let range = try #require(line.techniques.ranges.first { $0.text == "AH" })
        let accents = line.techniques.articulations
        try #require(accents.count == 2)
        #expect(accents.allSatisfy { $0.center.y - 3 > range.frame.midY + range.hookOffset })
    }

    @Test func artificialHarmonicRangeSharesTheRowWhenOtherMarksAreClear() throws {
        let harmonic = artificialNote(string: 3, fret: 2, semitone: 9)
        var accent = harmonic
        accent.effects = nil
        accent.isAccent = true
        let input = try harmonicPassage(
            [accent, accent, harmonic, harmonic].map { Beat(notes: [$0]) })
        let (line, _) = try bar(layout(input), 0)
        let range = try #require(line.techniques.ranges.first { $0.text == "AH" })
        let row = try #require(line.techniques.row)
        #expect(isInRow(range.frame, line))
        #expect(row.upperBound - row.lowerBound == style.techniqueRowHeight)
        #expect(line.techniques.articulations.count == 2)
    }

    @Test func artificialHarmonicLabelStaysClearOfVibratoOnTheSameNote() throws {
        var harmonic = artificialNote(string: 3, fret: 2, semitone: 9)
        harmonic.effects?.flags2 |= 0x40
        let input = try harmonicPassage([Beat(notes: [harmonic])])
        let (line, _) = try bar(layout(input), 0)
        let label = try #require(texts(line, .harmonic).first)
        let vibrato = try #require(line.techniques.vibratos.first)
        #expect(label.text == "AH")
        #expect(isInRow(label.frame, line))
        #expect(label.frame.maxY < vibrato.y - 2.5)
    }

    // MARK: Several techniques on one note

    /// What a technique draws in the row, from left to right, by name.
    private func inkInRow(
        _ line: TabLayout.Line, in bar: TabLayout.Bar
    ) -> [(name: String, ink: ClosedRange<CGFloat>)] {
        let marks = line.techniques
        let texts = marks.texts.map { ($0.text, $0.frame.minX...$0.frame.maxX) }
        let waves = marks.vibratos.map { ("vibrato", $0.from...$0.to) }
        let hits = marks.articulations.filter { $0.kind != .staccato }
            .map { ("\($0.kind)", ($0.center.x - 3.2)...($0.center.x + 3.2)) }
        return (texts + waves + hits).filter { $0.1.lowerBound < bar.right }
            .map { (name: $0.0, ink: $0.1) }
    }

    /// The panel can put any of these on one note (S3.7): none may be written over another, at
    /// any note length or width, and a mark stays before the next note's.
    @Test(arguments: ["hammer", "pull", "slide", "vibrato", "accent", "heavy accent"])
    func aBendsAmountStaysClearOfOtherMarks(other: String) throws {
        for (quarterTones, isPreBend) in [(2, false), (4, false), (6, false), (4, true)] {
            for (duration, width) in [(Int8(0), 760.0), (1, 760), (2, 760), (2, 190)] {
                var note = Note(string: 3, value: NoteValue(kind: 1, fret: 7))
                let value = Int32(quarterTones * 25)
                var effects = NoteEffects()
                effects.bend = Bend(
                    type: 1, value: value,
                    points: [(0, isPreBend ? value : 0), (60, value)].map {
                        BendPoint(position: $0.0, value: $0.1, vibrato: false)
                    })
                switch other {
                case "hammer", "pull": effects.flags1 |= 0x02
                case "slide": effects.slide = 0x01
                case "vibrato": effects.flags2 |= 0x40
                case "accent": note.isAccent = true
                default: note.isHeavyAccent = true
                }
                note.effects = effects
                var next = Note(
                    string: 3, value: NoteValue(kind: 1, fret: other == "pull" ? 5 : 9))
                next.isAccent = true
                let beats = [note, next].map { Beat(duration: duration, notes: [$0]) }
                let (line, bar) = try bar(
                    layout(try harmonicPassage(beats), width: width), 0)
                let ink = inkInRow(line, in: bar).sorted { $0.ink.lowerBound < $1.ink.lowerBound }
                #expect(ink.count == 3, "\(ink)")
                for (left, right) in zip(ink, ink.dropFirst()) {
                    #expect(
                        left.ink.upperBound < right.ink.lowerBound,
                        "\(quarterTones) \(isPreBend) 1/\(duration): \(left) over \(right)")
                }
            }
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
                // Soft Spot also loses its separate let-ring row where present.
                let ring = a.techniques.ranges.isEmpty ? 0 : style.rangeRowHeight
                let extra = (a.techniques.row == nil ? 0 : style.techniqueRowHeight) + ring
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

    // MARK: Right hand and chords (S2.7)

    private func withFingering(_ song: Song) -> TabLayout {
        var shown = style
        shown.showTabFingering = true
        return TabLayout(song: song, track: 0, width: 760, style: shown, rhythm: .aboveAndBelow)
    }

    @Test func tabFingerInkUsesTheChosenGrey() {
        #expect(TabColors.light.fingering == TabColors.srgb(0x737373))
        #expect(TabColors.dark.fingering == TabColors.srgb(0x939393))
    }

    /// Removing just one marking from the generated file must change the actual picture.
    @Test(arguments: [
        "let ring", "palm mute", "fingers", "strum", "rasgueado", "tap", "slap", "pop", "chord",
    ])
    func rightHandMarkChangesThePicture(_ name: String) throws {
        let original = try song(techniques)
        var copy = original
        var bars = copy.tracks[0].measures
        switch name {
        case "let ring": bars[0].voices[0].beats[1].notes[0].effects = nil
        case "palm mute": bars[0].voices[0].beats[3].notes[0].effects = nil
        case "fingers": bars[2].voices[0].beats[2].notes[0].fingering = nil
        case "strum": bars[6].voices[0].beats[1].effects = nil
        case "rasgueado": bars[6].voices[0].beats[3].effects = nil
        case "tap": bars[7].voices[0].beats[1].effects = nil
        case "slap": bars[7].voices[0].beats[2].effects = nil
        case "pop": bars[7].voices[0].beats[3].effects = nil
        default: bars[8].voices[0].beats[3].chord = nil
        }
        copy.tracks[0].measures = bars
        func picture(_ input: Song) throws -> CGImage {
            try #require(
                TabImage.render(
                    withFingering(input), colors: .light, background: TabColors.lightBackground))
        }
        let change = try Snapshot.compare(picture(copy), to: picture(original))
        #expect(change != .matches, "Missing \(name)")
    }

    @Test func hiddenFingeringLeavesNoLabelsOrExtraSpacing() throws {
        let input = try song(techniques)
        var without = input
        without.tracks[0].measures[2].voices[0].beats[2].notes[0].fingering = nil
        for width: CGFloat in [250, 760] {
            let hidden = layout(input, width: width)
            #expect(hidden.lines.flatMap { $0.techniques.fingers }.isEmpty)
            let identical = hidden.lines == layout(without, width: width).lines
            #expect(identical)
        }
    }

    @Test func fingersFlankFretsAndBreakTheString() throws {
        var input = try song(techniques)
        for n in 0..<4 {
            input.tracks[0].measures[0].voices[0].beats[n].notes[0].fingering =
                Fingering(left: Int8(n + 1), right: Int8(n))
        }
        let (line, first) = try bar(withFingering(input), 0)
        let notes = numbers(first, string: 3)
        let marks = line.techniques.fingers.filter { $0.frame.midX < first.right }
        try #require(notes.count == 4 && marks.count == 8)
        #expect(marks.map(\.text) == ["1", "p", "2", "i", "3", "m", "4", "a"])
        for (i, mark) in marks.enumerated() {
            let fret = notes[i / 2].frame
            #expect(mark.frame.height < fret.height)
            #expect(mark.picking == (i % 2 == 1))
            #expect(mark.picking ? mark.frame.minX > fret.maxX : mark.frame.maxX < fret.minX)
            #expect(mark.frame.midY == fret.midY)
            for segment in line.stringSegments[2] {
                #expect(!segment.overlaps(mark.frame.minX...mark.frame.maxX))
            }
        }
    }

    @Test func aSlideLeavesRoomForBothHands() throws {
        var input = try song(techniques)
        var beats = input.tracks[0].measures[0].voices[0].beats
        beats[0].notes[0].effects = NoteEffects(slide: 1)
        beats[0].notes[0].fingering = Fingering(left: -1, right: 0)
        beats[1].notes[0].fingering = Fingering(left: 3, right: -1)
        input.tracks[0].measures[0].voices[0].beats = beats
        let marks = try bar(withFingering(input), 0).line.techniques
        let slide = try #require(marks.slides.first { $0.kind == .between })
        try #require(marks.fingers.count >= 2)
        #expect(slide.from.x > marks.fingers[0].frame.maxX)
        #expect(slide.to.x < marks.fingers[1].frame.minX)
        #expect(slide.to.x > slide.from.x)
    }

    @Test func rangesShareBeatsAndStopAtGaps() throws {
        var input = try song(techniques)
        for i in 0..<4 {
            var effects = NoteEffects()
            if i != 2 { effects.flags1 = 0x08 }
            if i > 0 { effects.flags2 = 0x02 }
            input.tracks[0].measures[0].voices[0].beats[i].notes[0].effects = effects
        }
        let (line, first) = try bar(layout(input), 0)
        let xs = numbers(first, string: 3).map { $0.frame.midX }
        let ringing = line.techniques.ranges.filter { $0.text == "let ring" }
        let muted = try #require(line.techniques.ranges.first { $0.text == "P.M." })
        try #require(xs.count == 4 && ringing.count == 2)
        #expect(ringing[0].from == xs[0] && ringing[0].to == xs[1])
        #expect(ringing[1].from == xs[3] && ringing[1].to == xs[3])
        #expect(muted.from == xs[1] && muted.to == xs[3])
        #expect(muted.frame.minY > ringing[0].frame.maxY)
        #expect(
            line.rhythm.stems.filter { $0.voice == 1 }.allSatisfy { $0.top > ringing[0].frame.maxY }
        )
        #expect(muted.hookOffset < 0 && ringing[0].hookOffset > 0)
        #expect(muted.frame.minY > line.staffBottom)
        #expect(line.rhythm.stems.allSatisfy { $0.bottom < muted.frame.minY })
        #expect(muted.frame.maxY < line.top + line.height)
    }

    @Test func strumsFollowThePlayedStringsAndHitsNameTheirBeat() throws {
        let result = layout(try song(techniques))
        let (line, measure) = try bar(result, 6)
        let arrows = line.techniques.strums
        try #require(arrows.count == 2)
        #expect(arrows.allSatisfy { $0.rolled })
        // A downstroke goes from the bass strings towards the treble, upwards on the page.
        #expect(arrows[0].from.y == line.stringYs[2] && arrows[0].to.y == line.stringYs[0])
        #expect(arrows[1].from.y == line.stringYs[0] && arrows[1].to.y == line.stringYs[2])
        let frets = numbers(measure, string: 1)
        try #require(frets.count == 2)
        for (arrow, fret) in zip(arrows, frets) {
            #expect(arrow.from.x < fret.frame.minX && arrow.from.x > measure.left)
        }
        let brushes = layout(try song(softSpot)).lines.flatMap { $0.techniques.strums }
        #expect(brushes.count == 11 && brushes.allSatisfy { !$0.rolled && $0.from.y < $0.to.y })
        #expect(texts(line, .rasgueado).map(\.text) == ["Rasg."])
        let (hitLine, hitBar) = try bar(result, 7)
        let hits = texts(hitLine, .hit)
        #expect(hits.map(\.text) == ["Tap", "Slap", "Pop"])
        let played = numbers(hitBar, string: 3).dropFirst()
        try #require(played.count == 3)
        for (hit, note) in zip(hits, played) {
            #expect(abs(hit.frame.midX - note.frame.midX) < 0.001)
            #expect(isInRow(hit.frame, hitLine))
        }
    }

    @Test func namesAndDiagramsFollowTheirChord() throws {
        let original = try song(softSpot)
        let soft = layout(original)
        let names = soft.lines.flatMap { $0.techniques.chords }
        #expect(names.count == 110 && names.allSatisfy { $0.diagram == nil })
        #expect(names.prefix(5).map(\.name) == ["G", "Gadd9", "Bm/F#", "Em9", "Em7"])
        let first = try #require(soft.lines.first)
        let beat = try #require(first.bars.first?.notes.first)
        let name = try #require(names.first)
        #expect(abs(name.frame.midX - beat.frame.midX) < 0.001)
        #expect(first.techniques.ranges.allSatisfy { $0.frame.minY > name.frame.maxY })
        let generated = layout(try song(techniques))
        let (line, measure) = try bar(generated, 8)
        let chord = try #require(line.techniques.chords.first)
        let grid = try #require(chord.diagram)
        #expect(chord.name == "C")
        #expect(grid.frets == [-1, 3, 2, 0, 1, 0])
        #expect(grid.firstFret == 1)
        let last = try #require(numbers(measure, string: 3).last)
        #expect(abs(grid.frame.midX - last.frame.midX) < 0.001)
        #expect(grid.frame.minY > chord.frame.maxY)
        #expect(grid.frame.maxY < line.staffTop)
        // Its names are stored as text, and drawn the same way (S4.3, 1a).
        let text = layout(try song(noPunctuation)).lines.flatMap { $0.techniques.chords }
        #expect(text.count == 157 && text.allSatisfy { $0.diagram == nil })
        #expect(text.prefix(4).map(\.name) == ["Cmaj7", "Cmaj7", "D7sus4", "Gmaj7"])
    }

    @Test func aBarreCannotFretAnOpenString() throws {
        var input = try song(techniques)
        func grid(_ input: Song) throws -> TabLayout.Techniques.Diagram {
            let line = try bar(layout(input), 8).line
            return try #require(line.techniques.chords.first?.diagram)
        }
        // The generated C carries an inconsistent barre over the open high E.
        let open = try grid(input)
        #expect(open.barres.isEmpty)
        var beat = input.tracks[0].measures[8].voices[0].beats[3]
        guard case .new(var chord) = beat.chord?.format else {
            Issue.record("Missing new-format chord")
            return
        }
        chord.frets[0] = 1
        beat.chord?.format = .new(chord)
        input.tracks[0].measures[8].voices[0].beats[3] = beat
        let closed = try grid(input)
        let barre = try #require(closed.barres.first)
        #expect(barre.contains(CGPoint(x: closed.frame.maxX, y: closed.frame.minY + 3)))
    }

    @Test func upperMarksStayClearAtDifferentWidths() throws {
        for path in RepoFiles.allFixtures {
            let input = try song(path)
            for width: CGFloat in [250, 400, 760, 1100] {
                for line in layout(input, width: width).lines {
                    let t = line.techniques
                    let frames =
                        t.chords.map(\.frame) + t.chords.compactMap { $0.diagram?.frame }
                        + t.ranges.map(\.frame)
                    for (i, frame) in frames.enumerated() {
                        #expect(
                            frame.minX >= line.staffLeft - 0.001
                                && frame.maxX <= line.staffRight + 0.001)
                        if t.ranges.contains(where: { $0.text == "P.M." && $0.frame == frame }) {
                            #expect(
                                frame.minY > line.staffBottom && frame.maxY < line.top + line.height
                            )
                        } else {
                            #expect(frame.minY >= line.top && frame.maxY < line.staffTop)
                        }
                        for other in frames.dropFirst(i + 1) {
                            #expect(
                                !frame.intersects(other),
                                "\(path) width \(width) bar \(line.bars.first?.index ?? -1), \(frame) and \(other)"
                            )
                        }
                    }
                }
            }
        }
    }

    /// Show both hands and the two overlapping ranges on an in-memory copy.
    @Test(arguments: [false, true])
    func rightHandSnapshot(boxed: Bool) throws {
        var input = try song(techniques)
        let bass = Note(
            string: 6, value: NoteValue(kind: 1, fret: 3), fingering: Fingering(left: 3, right: 0))
        var beats = [Beat]()
        for i in 0..<4 {
            var high = Note(string: 1, value: NoteValue(kind: 1, fret: 0))
            high.effects = NoteEffects(flags1: 0x08)
            var low = bass
            if i > 0 { low.effects = NoteEffects(flags2: 0x02) }
            beats.append(Beat(notes: [high, low]))
        }
        input.tracks[0].measures[0].voices[0].beats = beats
        input.tracks[0].measures[1] = input.tracks[0].measures[7]
        input.tracks[0].measures[2] = input.tracks[0].measures[6]
        input.tracks[0].measures[2].voices[0].beats[1].effects?.stroke = Stroke(down: 0, up: 2)
        input.tracks[0].measures = Array(input.tracks[0].measures.prefix(3))
        var style = style
        style.boxedHits = boxed
        style.showTabFingering = true
        let layout = TabLayout(
            song: input, track: 0, width: 490, style: style, rhythm: .aboveAndBelow)
        let hits = layout.lines.flatMap { texts($0, .hit) }
        #expect(hits.map(\.text) == (boxed ? ["T", "S", "P"] : ["Tap", "Slap", "Pop"]))
        for hit in hits {
            #expect((hit.box != nil) == boxed)
            if let box = hit.box { #expect(box.contains(hit.frame)) }
        }
        let picture = try #require(
            TabImage.render(layout, colors: .light, background: TabColors.lightBackground))
        try Snapshot.check(picture, named: boxed ? "right-hand-boxed" : "right-hand")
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
