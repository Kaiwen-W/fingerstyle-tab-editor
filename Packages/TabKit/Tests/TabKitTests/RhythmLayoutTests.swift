import CoreGraphics
import Foundation
import TabKit
import Testing

@testable import TabRender

/// Rhythm with the tab in its three styles (S2.3): A one line under the tab, B voice 1 above and
/// voice 2 below, C stems on the numbers.
@Suite struct RhythmLayoutTests {
    private let softSpot = "gp5-examples/soft-spot.gp5"
    private let noPunctuation = "gp5-examples/no-punctuation.gp5"
    private let style = TabStyle.standard

    private func layout(
        _ path: String, _ rhythm: RhythmStyle, width: CGFloat = 760
    ) throws -> TabLayout {
        TabLayout(
            song: try GP5.read(Array(RepoFiles.data(path))), track: 0, width: width, rhythm: rhythm)
    }

    /// Bar `index` (0-based) and its line.
    private func bar(
        _ layout: TabLayout, _ index: Int
    ) throws -> (line: TabLayout.Line, bar: TabLayout.Bar) {
        let line = layout.lines[try #require(layout.lineIndex(ofBar: index))]
        return (line, try #require(line.bars.first { $0.index == index }))
    }

    private func inBar<T>(_ items: [T], _ bar: TabLayout.Bar, x: (T) -> CGFloat) -> [T] {
        items.filter { x($0) > bar.left && x($0) < bar.right }
    }

    private func columns(_ bar: TabLayout.Bar) -> [CGFloat] {
        Array(Set(bar.notes.map { ($0.frame.midX * 1000).rounded() / 1000 })).sorted()
    }

    // MARK: A — one line under the tab

    @Test func underTabHasOneStemPerPluckedMoment() throws {
        let layout = try layout(softSpot, .underTab)
        // Bar 1: something is plucked on 7 of the 8 eighth-note steps (the 4th is held).
        let (line, bar1) = try bar(layout, 0)
        let stems = inBar(line.rhythm.stems, bar1) { $0.x }
        #expect(stems.count == 7)
        #expect(stems.map { ($0.x * 1000).rounded() / 1000 }.sorted() == columns(bar1))
        #expect(stems.allSatisfy { $0.top > line.staffBottom && $0.voice == 0 })
        // Bar 5: only held notes sound on the 3rd step, so it gets no stem.
        let (line5, bar5) = try bar(layout, 4)
        let stems5 = inBar(line5.rhythm.stems, bar5) { $0.x }
        #expect(stems5.count == 7)
        #expect(stems5.map { ($0.x * 1000).rounded() / 1000 }.sorted() == columns(bar5))
        #expect(layout.lines.allSatisfy { $0.rhythm.ties.isEmpty })
    }

    // MARK: B — voice 1 above, voice 2 below

    @Test func aboveAndBelowSplitsTheVoices() throws {
        let layout = try layout(softSpot, .aboveAndBelow)
        let (line, bar1) = try bar(layout, 0)
        let stems = inBar(line.rhythm.stems, bar1) { $0.x }
        // Voice 1: half note, eighth rest, eighth, quarter → 3 stems and 1 rest, above the tab.
        let upper = stems.filter { $0.voice == 1 }
        #expect(upper.count == 3)
        #expect(upper.allSatisfy { $0.bottom < line.staffTop })
        let rests = inBar(line.rhythm.rests, bar1) { $0.center.x }
        #expect(rests.map(\.duration) == [1])
        #expect(rests.allSatisfy { $0.voice == 1 && $0.center.y < line.staffTop })
        // The half note's stem is half as long.
        let half = try #require(upper.min { $0.x < $1.x })
        let quarter = try #require(upper.max { $0.x < $1.x })
        #expect(abs((half.bottom - half.top) * 2 - (quarter.bottom - quarter.top)) < 0.01)
        // Voice 2: seven beats (six eighths and a quarter), all below the tab.
        let lower = stems.filter { $0.voice == 2 }
        #expect(lower.count == 7)
        #expect(lower.allSatisfy { $0.top > line.staffBottom })
    }

    @Test func beamsFollowTheFilesGrouping() throws {
        // Soft Spot beams eighth notes in pairs (one pair per beat).
        let layout = try layout(softSpot, .aboveAndBelow)
        let (line, bar1) = try bar(layout, 0)
        let beams = inBar(line.rhythm.beams, bar1) { $0.frame.midX }
        let flags = inBar(line.rhythm.flags, bar1) { $0.x }
        // Voice 2: eighth pairs on beats 1, 3 and 4 (beat 2 is a quarter note).
        #expect(beams.filter { $0.voice == 2 }.count == 3)
        // Voice 1: the lone eighth (after the rest) gets a flag, stem up.
        #expect(beams.filter { $0.voice == 1 }.isEmpty)
        #expect(flags.map { "\($0.voice):\($0.count):\($0.stemUp)" } == ["1:1:true"])
    }

    @Test func sixteenthsGetASecondBeam() throws {
        let layout = try layout(softSpot, .aboveAndBelow)
        // Bar 9, voice 1, beat 3: an eighth rest then two sixteenths: one beam pair, two levels.
        let (line, bar9) = try bar(layout, 8)
        let beams = inBar(line.rhythm.beams, bar9) { $0.frame.midX }.filter { $0.voice == 1 }
        let sixteenthPair = beams.filter { $0.frame.width > 5 }.sorted {
            $0.frame.minX < $1.frame.minX
        }
        try #require(sixteenthPair.count >= 2)
        #expect(abs(sixteenthPair[0].frame.width - sixteenthPair[1].frame.width) < 0.01)
        #expect(
            abs(sixteenthPair[0].frame.minY - sixteenthPair[1].frame.minY) >= style.beamThickness)
        // No Punctuation bar 2, voice 2: dotted eighth + sixteenth: a full beam and a short one.
        let other = try self.layout(noPunctuation, .aboveAndBelow)
        let (line2, bar2) = try bar(other, 1)
        let lower = inBar(line2.rhythm.beams, bar2) { $0.frame.midX }.filter { $0.voice == 2 }
        #expect(lower.contains { abs($0.frame.width - style.beamletLength) < 0.01 })
        #expect(inBar(line2.rhythm.dots, bar2) { $0.center.x }.contains { $0.voice == 2 })
    }

    @Test func restsHaveTheirValue() throws {
        // Soft Spot bar 9, voice 1: a half rest, then an eighth rest.
        let layout = try layout(softSpot, .aboveAndBelow)
        let (line, bar9) = try bar(layout, 8)
        let rests = inBar(line.rhythm.rests, bar9) { $0.center.x }.filter { $0.voice == 1 }
            .sorted { $0.center.x < $1.center.x }
        #expect(rests.map(\.duration) == [-1, 1])
    }

    @Test func tiesShowWhatABeatOnlyHolds() throws {
        // Soft Spot bar 2, voice 1: the 5 on the top string is held into the 3rd eighth.
        for rhythm in [RhythmStyle.aboveAndBelow, .onNumbers] {
            let layout = try layout(softSpot, rhythm)
            let (line, bar2) = try bar(layout, 1)
            let ties = inBar(line.rhythm.ties, bar2) { $0.to }.filter { $0.voice == 1 }
            try #require(ties.count == 1, "\(rhythm)")
            let five = try #require(
                bar2.notes.filter { $0.string == 1 && $0.text == "5" }.min {
                    $0.frame.minX < $1.frame.minX
                })
            #expect(ties[0].string == 1)
            #expect(ties[0].from >= five.frame.maxX)
            #expect(ties[0].y < line.stringYs[0])
        }
    }

    // MARK: C — stems on the numbers

    @Test func onNumbersStartsStemsAtTheOuterNumber() throws {
        let layout = try layout(softSpot, .onNumbers)
        let (line, bar1) = try bar(layout, 0)
        // Voice 1's half note is the 12 on the B string: circled, its stem going up from it.
        let twelve = try #require(bar1.notes.first { $0.text == "12" })
        let circles = inBar(line.rhythm.circles, bar1) { $0.frame.midX }
        #expect(circles.contains { $0.voice == 1 && $0.frame.contains(twelve.frame) })
        let stem = try #require(
            line.rhythm.stems.first { $0.voice == 1 && abs($0.x - twelve.frame.midX) < 0.01 })
        #expect(stem.bottom <= twelve.frame.minY)
        #expect(stem.bottom > twelve.frame.minY - 4)
        // Voice 2's first beat (10 on the A string): stem going down from it.
        let ten = try #require(bar1.notes.first { $0.text == "10" })
        let down = try #require(
            line.rhythm.stems.first { $0.voice == 2 && abs($0.x - ten.frame.midX) < 0.01 })
        #expect(down.top >= ten.frame.maxY && down.top < ten.frame.maxY + 4)
    }

    @Test(arguments: [RhythmStyle.underTab, .aboveAndBelow, .onNumbers])
    func stemsNeverCrossANumber(rhythm: RhythmStyle) throws {
        for path in [softSpot, noPunctuation] {
            for line in try layout(path, rhythm).lines {
                let numbers = line.bars.flatMap(\.notes).map(\.frame)
                for stem in line.rhythm.stems {
                    for number in numbers where stem.frame.intersects(number) {
                        Issue.record("\(path) \(rhythm): stem at x \(stem.x) crosses \(number)")
                    }
                }
            }
        }
    }

    @Test func tupletsGetTheirNumber() throws {
        // techniques.gp5 bar 10 has an eighth-note triplet in voice 1.
        let layout = try layout("Fixtures/generated/techniques.gp5", .aboveAndBelow)
        let (line, bar10) = try bar(layout, 9)
        let tuplets = inBar(line.rhythm.tuplets, bar10) { $0.center.x }
        try #require(tuplets.count == 1)
        #expect(tuplets[0].number == 3)
        #expect(tuplets[0].center.y < line.staffTop)  // voice 1: above
        let stems = inBar(line.rhythm.stems, bar10) { $0.x }.filter { $0.voice == 1 }
        #expect(stems.count >= 3)
    }

    @Test(arguments: [RhythmStyle.underTab, .aboveAndBelow, .onNumbers])
    func rhythmStaysInsideItsLineBelowTheLabels(rhythm: RhythmStyle) throws {
        // Empty bars and a lone whole note (no stem in A and B) leave a line without marks,
        // so only the total is required to be non-empty.
        var total = 0
        for path in RepoFiles.allFixtures {
            for (number, line) in try layout(path, rhythm).lines.enumerated() {
                let place = "\(path) \(rhythm) line \(number + 1)"
                let marks = line.rhythm
                let frames =
                    marks.stems.map(\.frame) + marks.beams.map(\.frame)
                    + marks.rests.map { CGRect(origin: $0.center, size: .zero) }
                    + marks.tuplets.map { CGRect(origin: $0.center, size: .zero) }
                    + marks.circles.map(\.frame)
                total += frames.count
                let labelsBottom = line.top + style.labelRowHeight
                let bottom = line.top + line.height
                for frame in frames {
                    #expect(frame.minY >= labelsBottom - 0.001 && frame.maxY <= bottom, "\(place)")
                }
            }
        }
        #expect(total > 1000)
    }

    @Test func noRhythmKeepsTheS22Layout() throws {
        let song = try GP5.read(Array(RepoFiles.data(softSpot)))
        let plain = TabLayout(song: song, track: 0, width: 760)
        #expect(plain.lines.allSatisfy { $0.rhythm == TabLayout.Rhythm() })
        let split = TabLayout(song: song, track: 0, width: 760, rhythm: .aboveAndBelow)
        // Same bars on the same lines; the lines grow to make room above the strings.
        #expect(
            split.lines.map { $0.bars.map(\.index) } == plain.lines.map { $0.bars.map(\.index) })
        #expect(split.lines[0].staffTop > plain.lines[0].staffTop)
    }

    // MARK: Pictures

    @Test(arguments: [
        ("rhythm-under", RhythmStyle.underTab), ("rhythm-split", .aboveAndBelow),
        ("rhythm-numbers", .onNumbers),
    ])
    func snapshot(name: String, rhythm: RhythmStyle) throws {
        let layout = try layout(softSpot, rhythm)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<2, colors: .light, background: TabColors.lightBackground))
        try Snapshot.check(image, named: name)
    }

    @Test func busySnapshot() throws {
        let layout = try layout(noPunctuation, .aboveAndBelow)
        let image = try #require(
            TabImage.render(
                layout, lines: 0..<3, colors: .light, background: TabColors.lightBackground))
        try Snapshot.check(image, named: "rhythm-split-busy")
    }

    @Test func tupletSnapshot() throws {
        let layout = try layout("Fixtures/generated/techniques.gp5", .aboveAndBelow)
        let line = try #require(layout.lineIndex(ofBar: 9))
        let image = try #require(
            TabImage.render(
                layout, lines: line..<(line + 1), colors: .light,
                background: TabColors.lightBackground))
        try Snapshot.check(image, named: "rhythm-tuplets")
    }
}
