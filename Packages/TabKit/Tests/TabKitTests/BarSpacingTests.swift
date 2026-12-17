import CoreGraphics
import Testing

@testable import TabRender

/// Spacing inside one bar, and how a line of bars fills its width.
@Suite struct BarSpacingTests {
    private let style = TabStyle.standard
    private let half = 1920
    private let quarter = 960
    private let eighth = 480
    private let sixteenth = 240

    private func bar(_ durations: [Int], textWidth: CGFloat = 0) -> BarSpacing {
        BarSpacing(
            columns: durations.map { .init(duration: $0, textWidth: textWidth) },
            barDuration: durations.reduce(0, +), style: style)
    }

    @Test func longerNotesGetMoreRoom() throws {
        // Nothing drawn in these columns, so only the lengths decide.
        let gaps = bar([quarter, eighth, sixteenth, sixteenth, half]).gaps.map(\.natural)
        try #require(gaps.count == 5)
        #expect(abs(gaps[0] / gaps[1] - 2.squareRoot()) < 0.0001)  // quarter vs eighth
        #expect(gaps[1] > gaps[2])
        #expect(gaps[2] == gaps[3])
        #expect(gaps[2] == style.sixteenthRoom)
        #expect(gaps[4] > gaps[0])
    }

    @Test func numbersNeverGetCloserThanTheirWidthsAllow() throws {
        // Two sixteenths with wide numbers: the numbers decide the room, not the length.
        let spacing = bar([sixteenth, sixteenth], textWidth: 20)
        try #require(spacing.gaps.count == 2)
        #expect(spacing.gaps[0].minimum == 20 + style.numberGap)
        #expect(spacing.gaps[0].natural == 20 + style.numberGap)
        #expect(spacing.gaps[1].minimum == 10 + style.barTail)
        #expect(spacing.lead >= 10 + 4)
    }

    @Test func positionsFollowTheGaps() throws {
        let spacing = bar([eighth, eighth])
        try #require(spacing.gaps.count == 2)
        let placed = spacing.placed(.stretch(1))
        #expect(placed.positions == [spacing.lead, spacing.lead + spacing.gaps[0].natural])
        #expect(placed.width == spacing.naturalWidth)
        #expect(spacing.placed(.stretch(2)).width == 2 * spacing.naturalWidth)
    }

    @Test func squeezingShrinksOnlyTheExtraRoom() {
        let spacing = bar([half, half], textWidth: 7)
        #expect(spacing.minimumWidth < spacing.naturalWidth)
        #expect(spacing.placed(.squeeze(0)).width == spacing.minimumWidth)
        #expect(spacing.placed(.squeeze(1)).width == spacing.naturalWidth)
    }

    @Test func anEmptyBarStillTakesRoom() {
        let spacing = BarSpacing(columns: [], barDuration: 3840, style: style)
        #expect(spacing.gaps.count == 1)
        #expect(spacing.naturalWidth == style.sixteenthRoom * 4)  // a whole note's room
        #expect(spacing.placed(.stretch(1)).positions.isEmpty)
    }

    @Test func aLineFillsItsWidth() {
        let bars = Array(repeating: bar(Array(repeating: eighth, count: 8), textWidth: 7), count: 2)
        let natural = bars.map(\.naturalWidth).reduce(0, +)
        let minimum = bars.map(\.minimumWidth).reduce(0, +)
        func total(_ width: CGFloat) -> CGFloat {
            let fit = LineFit.fitting(bars, into: width, style: style)
            return bars.map { $0.placed(fit).width }.reduce(0, +)
        }
        // Room to spare: stretched to exactly the width.
        #expect(abs(total(natural * 1.3) - natural * 1.3) < 0.001)
        // Less than 60% full: natural spacing.
        #expect(LineFit.fitting(bars, into: natural * 2, style: style) == .stretch(1))
        // Too narrow: squeezed to exactly the width...
        let narrow = (natural + minimum) / 2
        #expect(abs(total(narrow) - narrow) < 0.001)
        // ...but never below the minimum.
        #expect(LineFit.fitting(bars, into: minimum / 2, style: style) == .squeeze(0))
    }
}
