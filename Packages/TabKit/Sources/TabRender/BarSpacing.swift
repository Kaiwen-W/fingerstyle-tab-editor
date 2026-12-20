import CoreGraphics

/// Where the note columns of one bar go. A column is a moment where a beat starts, in either voice.
struct BarSpacing: Equatable {
    struct Column: Equatable {
        /// Time until the next column (or the end of the bar), in ticks: a quarter note is 960.
        var duration: Int
        /// Width of the widest number in the column; 0 when nothing is drawn there.
        var textWidth: CGFloat
        /// More room before the numbers (grace notes, slides into a note) and after them (slides
        /// out of a note, bends).
        var before: CGFloat = 0
        var after: CGFloat = 0
    }

    /// Room after a column: never less than `minimum` (the numbers need it), `natural` when there
    /// is space.
    struct Gap: Equatable {
        var minimum: CGFloat
        var natural: CGFloat
    }

    /// From the bar line to the first column.
    var lead: CGFloat = 0
    /// One per column; a bar with no columns has one gap and no columns.
    var gaps: [Gap] = []
    private var isEmpty = true

    init(columns: [Column], barDuration: Int, style: TabStyle) {
        guard let first = columns.first else {
            // Nothing to play: the room of one note as long as the bar.
            let room = Self.room(for: barDuration, style: style)
            gaps = [Gap(minimum: min(room, style.barLead + style.barTail), natural: room)]
            return
        }
        isEmpty = false
        lead = max(style.barLead, first.before + first.textWidth / 2 + 5)
        gaps = columns.indices.map { index in
            let column = columns[index]
            let needed =
                index + 1 < columns.count
                ? (column.textWidth + columns[index + 1].textWidth) / 2 + style.numberGap
                    + column.after + columns[index + 1].before
                : column.textWidth / 2 + style.barTail + column.after
            let room = Self.room(for: column.duration, style: style)
            return Gap(minimum: needed, natural: max(needed, room))
        }
    }

    /// Makes room for bar-level marks: `lead` more before the first column (a repeat sign, a time
    /// signature), `tail` more after the last (a closing repeat sign, a final bar), and at least
    /// `width` in all (words above the bar).
    mutating func reserve(lead extraLead: CGFloat, tail: CGFloat, width: CGFloat) {
        lead += extraLead
        guard let last = gaps.indices.last else { return }
        gaps[last].minimum += tail
        gaps[last].natural += tail
        if minimumWidth < width {
            gaps[last].minimum += width - minimumWidth
            gaps[last].natural = max(gaps[last].natural, gaps[last].minimum)
        }
    }

    /// A sixteenth note's room × √(length in sixteenths).
    private static func room(for duration: Int, style: TabStyle) -> CGFloat {
        style.sixteenthRoom * (CGFloat(max(duration, 0)) / 240).squareRoot()
    }

    var naturalWidth: CGFloat { gaps.reduce(lead) { $0 + $1.natural } }
    var minimumWidth: CGFloat { gaps.reduce(lead) { $0 + $1.minimum } }

    /// The columns' positions from the bar line, and the bar's width.
    func placed(_ fit: LineFit) -> (positions: [CGFloat], width: CGFloat) {
        let widths: [CGFloat]
        var x: CGFloat
        switch fit {
        case .stretch(let factor):
            x = lead * factor
            widths = gaps.map { $0.natural * factor }
        case .squeeze(let amount):
            x = lead
            widths = gaps.map { $0.minimum + ($0.natural - $0.minimum) * amount }
        }
        var positions: [CGFloat] = []
        for width in widths {
            positions.append(x)
            x += width
        }
        // An empty bar's single gap has no column in front of it.
        return (isEmpty ? [] : positions, x)
    }
}

/// How a line's bars are spaced to fill its width.
enum LineFit: Equatable {
    /// Every bar's natural spacing times this factor.
    case stretch(CGFloat)
    /// Between minimum (0) and natural (1) spacing, for bars too wide for the line.
    case squeeze(CGFloat)

    static func fitting(_ bars: [BarSpacing], into width: CGFloat, style: TabStyle) -> LineFit {
        let natural = bars.reduce(0) { $0 + $1.naturalWidth }
        guard natural > width else {
            let fillsEnough = natural >= width * style.stretchThreshold && natural > 0
            return .stretch(fillsEnough ? width / natural : 1)
        }
        let minimum = bars.reduce(0) { $0 + $1.minimumWidth }
        guard natural > minimum else { return .squeeze(0) }
        return .squeeze(max(0, (width - minimum) / (natural - minimum)))
    }
}
