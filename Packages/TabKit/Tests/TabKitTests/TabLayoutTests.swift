import CoreGraphics
import Foundation
import TabKit
import Testing

@testable import TabRender

/// Where the tab's lines, bars, numbers and labels go (option B from the S2.2 mockups).
@Suite struct TabLayoutTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private static let widths: [CGFloat] = [250, 400, 760, 1100]

    private func song(_ path: String) throws -> Song {
        try GP5.read(Array(RepoFiles.data(path)))
    }

    private func layout(_ path: String, width: CGFloat = 760) throws -> TabLayout {
        TabLayout(song: try song(path), track: 0, width: width)
    }

    // MARK: Lines

    @Test func everyBarAppearsOnceInOrder() throws {
        let layout = try layout(softSpot)
        #expect(layout.lines.flatMap(\.bars).map(\.index) == Array(0..<89))
    }

    @Test(arguments: widths)
    func linesStayWithinTheWidth(width: CGFloat) throws {
        for fixture in RepoFiles.allFixtures {
            let layout = try layout(fixture, width: width)
            #expect(!layout.lines.isEmpty, "\(fixture)")
            for (number, line) in layout.lines.enumerated() {
                let place = "\(fixture), width \(width), line \(number + 1)"
                // Only a single bar too dense for the width may stick out.
                if line.bars.count > 1 {
                    #expect(line.staffRight <= width + 0.001, "\(place)")
                }
                #expect(line.staffLeft == TabStyle.standard.stringNamesWidth, "\(place)")
                #expect(line.bars.first?.left == line.staffLeft, "\(place)")
                #expect(line.bars.last?.right == line.staffRight, "\(place)")
                for (bar, next) in zip(line.bars, line.bars.dropFirst()) {
                    #expect(bar.right == next.left, "\(place)")
                    #expect(bar.left < bar.right, "\(place)")
                }
            }
        }
    }

    @Test func eachSectionStartsANewLineAndIsSplitEvenly() throws {
        let song = try song(softSpot)
        let layout = TabLayout(song: song, track: 0, width: 760)
        let lineStarts = Set(layout.lines.compactMap { $0.bars.first?.index })
        for (index, bar) in song.measureHeaders.enumerated() where bar.marker != nil {
            #expect(lineStarts.contains(index), "section at bar \(index + 1)")
        }
        // Soft Spot's 8-bar sections fit 4 bars per line in the window: 4 + 4. The last
        // section ("Let fade") is one bar.
        #expect(layout.lines.dropLast().allSatisfy { $0.bars.count == 4 })
        #expect(layout.lines.last?.bars.map(\.index) == [88])
    }

    @Test func aSongWithoutSectionsIsSplitEvenly() throws {
        let layout = try layout("Fixtures/generated/techniques.gp5", width: 500)
        let counts = layout.lines.map(\.bars.count)
        #expect(counts.count > 1)
        #expect(counts.reduce(0, +) == 11)
        #expect((counts.max() ?? 0) - (counts.min() ?? 0) <= 1)
    }

    @Test func linesStackDownThePage() throws {
        let layout = try layout(softSpot)
        let style = TabStyle.standard
        #expect(layout.lines.first?.top == 0)
        for (line, next) in zip(layout.lines, layout.lines.dropFirst()) {
            #expect(next.top == line.top + line.height)
        }
        // The first line has the capo and the tempo above its bar numbers (S2.5), and the row for
        // techniques above its strings (S2.6: a slide and a hammer-on in bar 2); a line without
        // them keeps this layout's height (BarMarkLayoutTests, TechniqueLayoutTests).
        let first = try #require(layout.lines.first)
        #expect(first.techniques.row != nil)
        let above =
            style.startRowHeight + style.marksRowHeight + style.labelRowHeight
            + style.techniqueRowHeight + style.chordRowHeight + style.rangeRowHeight
        #expect(first.staffTop == above)
        #expect(first.stringYs.count == 6)
        #expect(first.height == above + 5 * style.stringSpacing + style.rhythmSpace)
        #expect(layout.height == (layout.lines.last.map { $0.top + $0.height } ?? -1))
    }

    // MARK: Notes

    @Test func fretNumbersSitOnTheirStringAtTheirBeat() throws {
        let layout = try layout(softSpot)
        for line in layout.lines {
            for bar in line.bars {
                for note in bar.notes {
                    #expect(abs(note.frame.midY - line.stringYs[note.string - 1]) < 0.001)
                    #expect(note.frame.minX > bar.left && note.frame.maxX < bar.right)
                }
            }
        }
        // Bar 1 starts with 12 on the B string and 10 on the A string, played together.
        let bar = try #require(layout.lines.first?.bars.first)
        let firstBeat = bar.notes.sorted { $0.frame.midX < $1.frame.midX }.prefix(2)
        #expect(Set(firstBeat.map { "\($0.string):\($0.text)" }) == ["2:12", "5:10"])
        #expect(firstBeat.first?.frame.midX == firstBeat.last?.frame.midX)
    }

    @Test func beatsRunLeftToRightWithRoomByLength() throws {
        // Bar 1, D string: 9, 0, 0, 0 on the 2nd, 3rd, 5th and 8th eighth-note steps. The 0 on the
        // 3rd step lasts a quarter note (nothing else starts until the 5th), so the gap after it is
        // wider than the gap after the 9, an eighth note.
        let layout = try layout(softSpot)
        let bar = try #require(layout.lines.first?.bars.first)
        let dString = bar.notes.filter { $0.string == 4 }.sorted { $0.frame.midX < $1.frame.midX }
        #expect(dString.map(\.text) == ["9", "0", "0", "0"])
        try #require(dString.count == 4)
        let x = dString.map(\.frame.midX)
        #expect(x[0] < x[1] && x[1] < x[2] && x[2] < x[3])
        #expect(x[2] - x[1] > x[1] - x[0])
    }

    @Test func heldNotesAreHidden() throws {
        let song = try song(softSpot)
        let layout = TabLayout(song: song, track: 0, width: 760)
        let bar = try #require(layout.lines.first?.bars.first)
        // The A string's 10 is held through the next two beats: drawn once.
        #expect(bar.notes.filter { $0.string == 5 }.map(\.text) == ["10"])
        let played = song.tracks[0].measures[0].voices.flatMap(\.beats).flatMap(\.notes)
            .filter { $0.value?.isTie != true }
        #expect(bar.notes.count == played.count)
    }

    /// A capital X, as in the user's reference (S2.6; a small x before).
    @Test func deadNotesAreDrawnAsX() throws {
        let path = "Fixtures/generated/techniques.gp5"
        let dead = try song(path).tracks[0].measures.flatMap(\.voices).flatMap(\.beats)
            .flatMap(\.notes).filter { $0.value?.isDead == true }
        let drawn = try layout(path).lines.flatMap(\.bars).flatMap(\.notes).filter {
            $0.text == "X"
        }
        #expect(!dead.isEmpty)
        #expect(drawn.count == dead.count)
    }

    @Test(arguments: widths)
    func numbersNeverOverlapAndStringsStopAroundThem(width: CGFloat) throws {
        for fixture in RepoFiles.allFixtures {
            let lines = try layout(fixture, width: width).lines
            #expect(!lines.isEmpty, "\(fixture)")
            for (number, line) in lines.enumerated() {
                let place = "\(fixture), width \(width), line \(number + 1)"
                let notes = line.bars.flatMap(\.notes)
                for string in 1...line.stringYs.count {
                    let boxes = notes.filter { $0.string == string }.map(\.frame)
                        .sorted { $0.minX < $1.minX }
                    for (box, next) in zip(boxes, boxes.dropFirst()) {
                        #expect(box.maxX <= next.minX, "\(place), string \(string)")
                    }
                    let segments = line.stringSegments[string - 1]
                    #expect(segments.first?.lowerBound == line.staffLeft, "\(place)")
                    #expect(segments.last?.upperBound == line.staffRight, "\(place)")
                    for box in boxes {
                        for segment in segments {
                            let crosses =
                                segment.lowerBound < box.maxX && segment.upperBound > box.minX
                            #expect(!crosses, "\(place), string \(string)")
                        }
                    }
                }
            }
        }
    }

    // MARK: Labels

    @Test func everyBarIsNumberedAndSectionsAreNamed() throws {
        let line = try #require(try layout(softSpot).lines.first)
        let numbers = line.labels.filter { $0.kind == .barNumber }
        #expect(numbers.map(\.text) == ["1", "2", "3", "4"])
        #expect(numbers.first?.frame.minX == line.staffLeft)
        let section = try #require(line.labels.first { $0.kind == .sectionName })
        #expect(section.text == "Intro")
        // In bold without a box (S2.5a), after the bar number, on the same baseline.
        #expect(section.box == nil)
        let number = try #require(numbers.first)
        #expect(section.frame.minX > number.frame.maxX + 4)
        #expect(abs(section.frame.maxY - number.frame.maxY) < 0.001)
    }

    @Test func stringNamesStartEachLine() throws {
        let standard = try #require(try layout(softSpot).lines.first)
        let names = standard.labels.filter { $0.kind == .stringName }
        #expect(names.map(\.text) == ["e", "B", "G", "D", "A", "E"])
        for (name, y) in zip(names, standard.stringYs) {
            #expect(abs(name.frame.midY - y) < 0.001)
            #expect(name.frame.maxX < standard.staffLeft)
        }
        let dropD = try #require(try layout("Fixtures/generated/structure.gp5").lines.first)
        #expect(
            dropD.labels.filter { $0.kind == .stringName }.map(\.text)
                == ["e", "B", "G", "D", "A", "D"])
    }

    @Test(arguments: widths)
    func labelsStayAboveTheStringsAndApart(width: CGFloat) throws {
        for fixture in RepoFiles.realExamples + ["Fixtures/generated/structure.gp5"] {
            let lines = try layout(fixture, width: width).lines
            #expect(!lines.isEmpty, "\(fixture)")
            for (number, line) in lines.enumerated() {
                let place = "\(fixture), width \(width), line \(number + 1)"
                let boxes = line.labels.filter { $0.kind != .stringName }.map { $0.box ?? $0.frame }
                for box in boxes {
                    #expect(box.minY >= line.top && box.maxY < line.staffTop, "\(place)")
                }
                for (index, box) in boxes.enumerated() {
                    for other in boxes[(index + 1)...] {
                        #expect(!box.intersects(other), "\(place)")
                    }
                }
            }
        }
    }

    // MARK: Finding bars

    @Test func findsBarsAndLines() throws {
        let layout = try layout(softSpot)
        #expect(layout.lineIndex(ofBar: 0) == 0)
        let chorus = try #require(layout.lineIndex(ofBar: 24))
        let line = layout.lines[chorus]
        #expect(line.bars.first?.index == 24)
        #expect(layout.lineIndex(atY: line.top + 1) == chorus)
        #expect(layout.lineIndex(atY: -50) == 0)
        #expect(layout.lineIndex(atY: layout.height + 50) == layout.lines.count - 1)
        let frame = try #require(layout.barFrame(24))
        #expect(frame.minX == line.bars[0].left && frame.maxX == line.bars[0].right)
        #expect(frame.minY == line.top && frame.maxY >= line.staffBottom)
        #expect(layout.lineIndex(ofBar: 500) == nil)
        #expect(layout.barFrame(500) == nil)
    }

    // MARK: Pictures

    @Test func imagesAreTheLayoutsSizeAtTwicePixels() throws {
        let layout = try layout(softSpot)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<4, colors: .light, background: TabColors.lightBackground))
        let height = layout.lines[0..<4].map(\.height).reduce(0, +)
        #expect(image.width == Int((760 + 32) * 2))
        #expect(image.height == Int(((height + 32) * 2).rounded(.up)))
        let png = try #require(TabImage.png(image))
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    /// Intro and Verse 1 of Soft Spot, as the app draws them at 100%.
    @Test(arguments: ["basic", "basic-dark"])
    func snapshot(name: String) throws {
        let dark = name.hasSuffix("dark")
        let layout = try layout(softSpot)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<4, colors: dark ? .dark : .light,
                background: dark ? TabColors.darkBackground : TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }
}
