import CoreGraphics
import Foundation
import TabKit
import Testing

@testable import TabRender

/// Bar-level marks (S2.5, option A, the printed-music look): time signatures in the tab; tempo,
/// Segno/Coda, Fine/D.S., key changes and triplet feel above the bar numbers; tuning and capo
/// above the first line; ending brackets; repeat signs, double and final bars.
@Suite struct BarMarkLayoutTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private let noPunctuation = "gp5-examples/no-punctuation.gp5"
    private let structure = "Fixtures/generated/structure.gp5"
    private let style = TabStyle.standard

    private func song(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    private func layout(
        _ song: Song, width: CGFloat = 760, rhythm: RhythmStyle? = nil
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

    private func texts(
        _ line: TabLayout.Line, _ kind: TabLayout.Marks.Text.Kind
    ) -> [TabLayout.Marks.Text] {
        line.marks.texts.filter { $0.kind == kind }
    }

    // MARK: Time signatures

    @Test func timeSignaturesWhereTheSignatureChanges() throws {
        let song = try song(noPunctuation)
        let layout = layout(song)
        let marks = layout.lines.flatMap(\.marks.timeSignatures)
        let changes = song.measureHeaders.indices.filter {
            $0 == 0 || song.timeSignature(ofBar: $0) != song.timeSignature(ofBar: $0 - 1)
        }
        // 4/4 at bar 1, 2/4 at bar 7, back to 4/4 at bar 8, and so on.
        #expect(Array(changes.prefix(3)) == [0, 6, 7])
        #expect(marks.map(\.bar) == changes)
        let seventh = try #require(marks.first { $0.bar == 6 })
        #expect(seventh.numerator == 2 && seventh.denominator == 4)
        for mark in marks {
            let (line, bar) = try self.bar(layout, mark.bar)
            let place = "bar \(mark.bar + 1)"
            #expect(abs(mark.upper.midX - mark.lower.midX) < 0.001, "\(place)")
            #expect(mark.upper.maxY <= mark.lower.minY, "\(place)")
            #expect(mark.upper.minY >= line.staffTop - 0.001, "\(place)")
            #expect(mark.lower.maxY <= line.staffBottom + 0.001, "\(place)")
            #expect(mark.upper.minX > bar.left && mark.upper.maxX < bar.right, "\(place)")
            // Before the bar's first number, and the strings stop around them.
            let firstNumber = bar.notes.map(\.frame.minX).min() ?? bar.right
            #expect(max(mark.upper.maxX, mark.lower.maxX) < firstNumber, "\(place)")
            let numbers = mark.upper.union(mark.lower)
            for (string, y) in line.stringYs.enumerated() where y > numbers.minY && y < numbers.maxY
            {
                for segment in line.stringSegments[string] {
                    let crosses =
                        segment.lowerBound < numbers.maxX && segment.upperBound > numbers.minX
                    #expect(!crosses, "\(place), string \(string + 1)")
                }
            }
        }
        // Soft Spot stays in 4/4: only bar 1 has one.
        let soft = self.layout(try self.song(softSpot)).lines.flatMap(\.marks.timeSignatures)
        #expect(soft.map(\.bar) == [0])
        #expect(soft.first?.numerator == 4 && soft.first?.denominator == 4)
    }

    // MARK: Tempo

    @Test func tempoAboveTheFirstBarAndAtEachChange() throws {
        let layout = layout(try song(softSpot))
        let first = try #require(layout.lines.first)
        let name = try #require(texts(first, .tempoName).first)
        let value = try #require(texts(first, .tempoValue).first)
        let note = try #require(first.marks.symbols.first { $0.kind == .quarterNote })
        #expect(name.text == "Relaxed" && name.bar == 0)
        #expect(value.text == "= 106" && value.bar == 0)
        // "Relaxed ♩ = 106" from the start of bar 1, above the bar numbers.
        #expect(name.frame.minX >= first.staffLeft)
        #expect(name.frame.maxX < note.frame.minX && note.frame.maxX < value.frame.minX)
        let numbersTop = first.labels.filter { $0.kind == .barNumber }.map(\.frame.minY).min()
        #expect(max(name.frame.maxY, note.frame.maxY, value.frame.maxY) < (numbersTop ?? 0))
        // Bars 88 and 89 slow down ("rit.", 99 then 83), at the beat where each change is: the
        // first beat of the bar.
        for (index, bpm) in [(87, 99), (88, 83)] {
            let (line, bar) = try self.bar(layout, index)
            let word = try #require(texts(line, .tempoWord).first { $0.bar == index })
            let tempo = try #require(texts(line, .tempoValue).first { $0.bar == index })
            #expect(word.text == "rit.")
            #expect(tempo.text == "= \(bpm)")
            let beat = try #require(bar.notes.map(\.frame.midX).min())
            #expect(abs(word.frame.minX - beat) < 6, "bar \(index + 1)")
            #expect(word.frame.maxX < tempo.frame.minX)
        }
        let all = layout.lines.flatMap { texts($0, .tempoValue) }
        #expect(all.map(\.bar) == [0, 87, 88])

        let np = self.layout(try song(noPunctuation)).lines[0]
        #expect(texts(np, .tempoName).map(\.text) == ["Flowing"])
        #expect(texts(np, .tempoValue).map(\.text) == ["= 100"])
    }

    @Test func aHiddenTempoIsNotDrawn() throws {
        var song = try song(softSpot)
        song.header.hideTempo = true
        for bar in song.tracks[0].measures.indices {
            for voice in song.tracks[0].measures[bar].voices.indices {
                for beat in song.tracks[0].measures[bar].voices[voice].beats.indices {
                    song.tracks[0].measures[bar].voices[voice].beats[beat].mixTableChange?
                        .hideTempo = true
                }
            }
        }
        let marks = layout(song).lines.map(\.marks)
        #expect(!marks.flatMap(\.texts).contains { [.tempoName, .tempoValue].contains($0.kind) })
        #expect(!marks.flatMap(\.symbols).contains { $0.kind == .quarterNote })
    }

    // MARK: Tuning and capo

    @Test func tuningAndCapoAboveTheFirstLineOnly() throws {
        let soft = layout(try song(softSpot))
        let first = soft.lines[0]
        #expect(texts(first, .tuning).map(\.text) == ["Capo 4"])
        #expect(soft.lines.dropFirst().allSatisfy { texts($0, .tuning).isEmpty })
        let capo = try #require(texts(first, .tuning).first)
        let tempo = try #require(texts(first, .tempoName).first)
        #expect(capo.frame.minX == first.staffLeft)
        #expect(capo.frame.maxY < tempo.frame.minY)

        // Drop D: only the string that differs from standard tuning is named.
        let dropD = layout(try song(structure)).lines[0]
        #expect(texts(dropD, .tuning).map(\.text) == ["⑥ = D", "Capo 2"])

        // Standard tuning and no capo: nothing to say, and no row for it.
        var plain = try song(softSpot)
        plain.tracks[0].capo = 0
        let noCapo = layout(plain).lines[0]
        #expect(texts(noCapo, .tuning).isEmpty)
        #expect(noCapo.staffTop == first.staffTop - style.startRowHeight)
    }

    // MARK: Repeats, endings, directions

    @Test func repeatsEndingsAndDirections() throws {
        // structure.gp5: bar 2 opens a repeat (Segno), bar 3 closes it (×3, 1st ending), bar 4
        // is the 2nd ending (Fine), bar 5 is 3/4 in D major with triplet feel, bar 6 is 4/4 in
        // C major (D.S. al Fine) and ends the song.
        let layout = layout(try song(structure))
        #expect(layout.lines.count == 1)
        let line = try #require(layout.lines.first)
        let bars = line.bars
        try #require(bars.count == 6)
        let marks = line.marks
        let lines = marks.barLines.sorted { $0.x < $1.x }
        let dotYs = [
            (line.stringYs[1] + line.stringYs[2]) / 2, (line.stringYs[3] + line.stringYs[4]) / 2,
        ]

        // Bar 2: a thick line on its bar line, a thin line, then two dots.
        let open = bars[1]
        let opening = lines.filter { $0.x > open.left - 0.5 && $0.x < open.left + 8 }
        #expect(opening.map(\.kind) == [.thick, .thin])
        #expect(abs((opening.first?.x ?? 0) - style.thickLineWidth / 2 - open.left) < 0.001)
        let openDots = marks.repeatDots.filter { $0.x > open.left && $0.x < open.left + 14 }
        #expect(openDots.map(\.y).sorted() == dotYs)
        #expect(openDots.allSatisfy { $0.x > (opening.last?.x ?? .infinity) })

        // Bar 3: two dots, a thin line, a thick line on its bar line; played 3 times.
        let close = bars[2]
        let closing = lines.filter { $0.x > close.right - 8 && $0.x < close.right + 0.5 }
        #expect(closing.map(\.kind) == [.thin, .thick])
        #expect(abs((closing.last?.x ?? 0) + style.thickLineWidth / 2 - close.right) < 0.001)
        let closeDots = marks.repeatDots.filter { $0.x < close.right && $0.x > close.right - 14 }
        #expect(closeDots.map(\.y).sorted() == dotYs)
        #expect(closeDots.allSatisfy { $0.x < (closing.first?.x ?? -.infinity) })
        let times = try #require(marks.texts.first { $0.kind == .repeatCount })
        #expect(times.text == "×3" && times.bar == 2)
        #expect(times.frame.minX > close.left && times.frame.maxX <= close.right)
        #expect(times.frame.maxY < line.staffTop)

        // 1st ending over bar 3, closed on both sides; 2nd over bar 4, open on the right.
        #expect(marks.endings.count == 2)
        let endings = marks.endings.sorted { $0.left < $1.left }
        #expect(endings.map(\.hookLeft) == [true, true])
        #expect(endings.map(\.hookRight) == [true, false])
        #expect(endings[0].left >= close.left && endings[0].right <= close.right)
        #expect(endings[1].left >= bars[3].left && endings[1].right <= bars[3].right)
        #expect(texts(line, .ending).map(\.text) == ["1.", "2."])
        #expect(texts(line, .ending).map(\.bar) == [2, 3])

        // Segno at the start of bar 2, Fine at the end of bar 4, D.S. al Fine at the end of bar 6.
        let segno = try #require(marks.symbols.first { $0.kind == .segno })
        #expect(segno.bar == 1)
        #expect(segno.frame.minX >= open.left && segno.frame.maxX < open.left + 30)
        #expect(texts(line, .direction).map(\.text) == ["Fine", "D.S. al Fine"])
        #expect(texts(line, .direction).map(\.bar) == [3, 5])
        for direction in texts(line, .direction) {
            let right = bars[direction.bar].right
            #expect(direction.frame.maxX < right && direction.frame.maxX > right - 8)
        }

        // Key changes: bars 5 and 6. The song's own key (C major) is not written in the tab.
        #expect(texts(line, .key).map(\.text) == ["Key: D major", "Key: C major"])
        #expect(texts(line, .key).map(\.bar) == [4, 5])

        // Triplet feel starts in bar 5 and stops in bar 6.
        #expect(marks.symbols.filter { $0.kind == .swingEighths }.map(\.bar) == [4])
        #expect(marks.symbols.filter { $0.kind == .straight }.map(\.bar) == [5])

        // The song ends with a final bar: a thin line, then a thick one on the last bar line.
        let last = bars[5]
        let ending = lines.filter { $0.x > last.right - 8 }
        #expect(ending.map(\.kind) == [.thin, .thick])
        #expect(abs((ending.last?.x ?? 0) + style.thickLineWidth / 2 - last.right) < 0.001)

        // The rows, top to bottom: marks, endings, bar numbers, strings.
        let marksBottom =
            marks.texts.filter { $0.kind != .ending && $0.kind != .repeatCount }
            .map(\.frame.maxY).max() ?? 0
        let numbersTop = line.labels.filter { $0.kind == .barNumber }.map(\.frame.minY).min() ?? 0
        for bracket in endings {
            #expect(bracket.y > marksBottom && bracket.y < numbersTop)
        }
    }

    @Test func otherSignsOnAnEditedCopy() throws {
        var song = try song(structure)
        song.measureHeaders[3].hasDoubleBar = true  // a double bar at the end of bar 4
        song.measureHeaders[2].repeatClose = 2  // a plain repeat: played twice, no "×2"
        // Directions hold 1-based bar numbers: Coda at bar 6, To Coda at bar 3, D.C. al Coda at
        // bar 5; nothing else.
        song.header.directions = Array(repeating: -1, count: 19)
        song.header.directions[0] = 6
        song.header.directions[17] = 3
        song.header.directions[6] = 5
        let line = try #require(layout(song).lines.first)
        let bar4 = line.bars[3]
        let doubled = line.marks.barLines.filter { $0.x > bar4.right - 8 && $0.x < bar4.right }
        #expect(doubled.map(\.kind) == [.thin])
        #expect(!line.marks.texts.contains { $0.kind == .repeatCount })
        #expect(line.marks.symbols.filter { $0.kind == .coda }.map(\.bar) == [5])
        #expect(!line.marks.symbols.contains { $0.kind == .segno })
        let directions = texts(line, .direction)
        #expect(directions.map(\.text) == ["To Coda", "D.C. al Coda"])
        #expect(directions.map(\.bar) == [2, 4])
    }

    // MARK: Rows and room

    @Test func extraRowsOnlyOnLinesThatNeedThem() throws {
        let soft = layout(try song(softSpot))
        // Line 1: capo, then the tempo, then the bar numbers. Both lines also have the row for
        // techniques (S2.6: a slide and a hammer-on in bar 2, vibrato in bar 5).
        let first = soft.lines[0]
        // S2.7 adds chord names and let ring to both lines.
        let techniqueRow = style.techniqueRowHeight + style.chordRowHeight + style.rangeRowHeight
        #expect(first.techniques.row != nil && soft.lines[1].techniques.row != nil)
        #expect(
            first.staffTop - first.top
                == style.startRowHeight + style.marksRowHeight + style.labelRowHeight
                + techniqueRow)
        // Line 2 (bars 5–8) has no marks: laid out as before S2.5, apart from that row.
        let second = soft.lines[1]
        #expect(second.marks == TabLayout.Marks())
        #expect(second.staffTop - second.top == style.labelRowHeight + techniqueRow)
        #expect(
            second.height
                == style.labelRowHeight + techniqueRow + 5 * style.stringSpacing
                + style.rhythmSpace)
        // The structure fixture's line also has endings.
        let line = layout(try song(structure)).lines[0]
        #expect(
            line.staffTop - line.top
                == style.startRowHeight + style.marksRowHeight + style.endingsRowHeight
                + style.labelRowHeight)
    }

    @Test(arguments: [250, 400, 760, 1100] as [CGFloat])
    func marksStayClearOfEachOtherAndTheLabels(width: CGFloat) throws {
        var total = 0
        for path in RepoFiles.allFixtures {
            let song = try song(path)
            for rhythm in [nil, RhythmStyle.aboveAndBelow] {
                for (number, line) in layout(song, width: width, rhythm: rhythm).lines.enumerated()
                {
                    let place =
                        "\(path) width \(width) \(String(describing: rhythm)) line \(number + 1)"
                    let marks = line.marks
                    let above = marks.texts.map(\.frame) + marks.symbols.map(\.frame)
                    total += above.count + marks.timeSignatures.count
                    let labels = line.labels.filter { $0.kind != .stringName }.map {
                        $0.box ?? $0.frame
                    }
                    let boxes = above + labels
                    for box in above {
                        #expect(
                            box.minY >= line.top - 0.001 && box.maxY < line.staffTop, "\(place)")
                    }
                    for (index, box) in boxes.enumerated() {
                        for other in boxes[(index + 1)...] {
                            #expect(!box.intersects(other), "\(place): \(box) \(other)")
                        }
                    }
                    for bracket in marks.endings {
                        #expect(bracket.left < bracket.right, "\(place)")
                        #expect(bracket.y > line.top && bracket.y < line.staffTop, "\(place)")
                    }
                    // Rhythm drawn above the strings stays below every mark and label.
                    let rhythmTop =
                        (line.rhythm.stems.map(\.frame) + line.rhythm.beams.map(\.frame))
                        .map(\.minY).min() ?? .infinity
                    #expect((boxes.map(\.maxY).max() ?? 0) < rhythmTop, "\(place)")
                    let numbers = line.bars.flatMap(\.notes).map(\.frame)
                    for signature in marks.timeSignatures {
                        for number in numbers {
                            #expect(!signature.upper.intersects(number), "\(place)")
                            #expect(!signature.lower.intersects(number), "\(place)")
                        }
                    }
                    #expect(line.staffRight <= width + 0.001, "\(place)")
                }
            }
        }
        #expect(total > 50)
    }

    // MARK: Pictures

    @Test(arguments: ["marks-structure", "marks-structure-dark"])
    func structureSnapshot(name: String) throws {
        let dark = name.hasSuffix("dark")
        let layout = layout(try song(structure), rhythm: .aboveAndBelow)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<1, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    /// No Punctuation's opening: 4/4, then 2/4 in bar 7 and 4/4 again in bar 8.
    @Test func timeSignatureSnapshot() throws {
        let layout = layout(try song(noPunctuation), rhythm: .aboveAndBelow)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<3, colors: .light, background: TabColors.lightBackground))
        try Snapshot.check(image, named: "marks-time")
    }

    /// Soft Spot's ending: two tempo changes and the final bar.
    @Test func tempoSnapshot() throws {
        let layout = layout(try song(softSpot), rhythm: .aboveAndBelow)
        let count = layout.lines.count
        let image = try #require(
            TabImage.render(
                layout, lines: (count - 2)..<count, colors: .light,
                background: TabColors.lightBackground))
        try Snapshot.check(image, named: "marks-tempo")
    }
}
