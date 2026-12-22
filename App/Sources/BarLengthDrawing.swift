import AppKit
import TabKit
import TabRender

/// Words about a bar that doesn't add up (Quiet), or a small mark by its number (Beat Ruler),
/// in the tab's coordinates.
struct BarFlag {
    var problem: BarCheck.Problem
    var text: String
    var frame: CGRect
}

/// The beat ruler over the cursor's bar, in the tab's coordinates.
struct BarRuler {
    /// 0-based.
    var bar: Int
    /// One box per beat of the cursor's voice.
    var pieces: [CGRect]
    var rests: [Bool]
    /// Which piece the cursor is on.
    var current: Int?
    /// x where each beat of the time signature starts, and where the bar should end.
    var beatStarts: [CGFloat]
    var post: CGFloat
    /// The gap up to the end post when the voice is too short.
    var missing: CGRect?
    /// What's wrong, or "melody: full".
    var text: String
    var textOrigin: CGPoint
    var isTooLong: Bool?
}

extension ScoreView {
    private static let flagFont = NSFont.systemFont(ofSize: 9.5, weight: .bold)
    private static let rulerFont = NSFont.systemFont(ofSize: 8.5)
    private static let flagLine: CGFloat = 12
    private static let rulerHeight: CGFloat = 34

    /// Red for too long, amber for too short, readable on the page in light and dark. Shapes and
    /// words differ too, so colour is never the only sign.
    private static func color(tooLong: Bool) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return switch (tooLong, isDark) {
            case (true, false): NSColor(srgbRed: 0.70, green: 0.15, blue: 0.12, alpha: 1)
            case (true, true): NSColor(srgbRed: 1, green: 0.48, blue: 0.45, alpha: 1)
            case (false, false): NSColor(srgbRed: 0.60, green: 0.35, blue: 0, alpha: 1)
            case (false, true): NSColor(srgbRed: 1, green: 0.71, blue: 0.33, alpha: 1)
            }
        }
    }

    private static func voiceName(_ voice: Int) -> String { voice == 0 ? "melody" : "thumb" }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    /// Room the tab leaves above bars. Quiet needs it only where something is wrong; the ruler
    /// has it on every line, so the tab stays still as the cursor moves.
    var warningRows: [Int: CGFloat] {
        switch barLengths {
        case .quiet: barCheck.problems.mapValues { CGFloat($0.count) * Self.flagLine + 3 }
        case .ruler:
            Dictionary(
                uniqueKeysWithValues: song.measureHeaders.indices.map { ($0, Self.rulerHeight) })
        }
    }

    // MARK: What to show

    var barFlags: [BarFlag] {
        let ruler = barRuler
        return layout.lines.flatMap { line in
            line.bars.flatMap { bar -> [BarFlag] in
                let problems = barCheck.problems[bar.index] ?? []
                switch barLengths {
                case .quiet: return words(for: problems, bar: bar, line: line)
                case .ruler:
                    let others = problems.filter {
                        ruler?.bar != $0.bar || cursor?.voice != $0.voice
                    }
                    return marks(for: others, bar: bar, line: line)
                }
            }
        }
    }

    /// One line of words per voice, shortened where the bar is narrow.
    private func words(
        for problems: [BarCheck.Problem], bar: TabLayout.Bar, line: TabLayout.Line
    ) -> [BarFlag] {
        guard let row = line.warningRow else { return [] }
        return problems.enumerated().map { index, problem in
            let room = bar.right - bar.left - 10
            let choices = [
                "\(problem.text) · \(Self.voiceName(problem.voice))", problem.text, problem.badge,
            ]
            let text =
                choices.first { Self.width($0, Self.flagFont) <= room } ?? problem.badge
            return BarFlag(
                problem: problem, text: text,
                frame: CGRect(
                    x: bar.left + 5, y: row.lowerBound + 2 + CGFloat(index) * Self.flagLine,
                    width: Self.width(text, Self.flagFont), height: Self.flagLine))
        }
    }

    /// A small triangle and "+½" after the bar's number (and section name).
    private func marks(
        for problems: [BarCheck.Problem], bar: TabLayout.Bar, line: TabLayout.Line
    ) -> [BarFlag] {
        let labels = line.labels.filter {
            $0.kind != .stringName && $0.frame.minX >= bar.left - 1 && $0.frame.minX < bar.right
        }
        let baseline =
            line.labels.first { $0.kind == .barNumber }?.frame.maxY ?? line.staffTop - 20
        var x = (labels.map(\.frame.maxX).max() ?? bar.left) + 6
        return problems.map { problem in
            let width = 11 + Self.width(problem.badge, Self.flagFont)
            defer { x += width + 6 }
            return BarFlag(
                problem: problem, text: problem.badge,
                frame: CGRect(x: x, y: baseline - 9.5, width: width, height: Self.flagLine))
        }
    }

    var barRuler: BarRuler? {
        guard barLengths == .ruler, let cursor,
            let line = layout.lineIndex(ofBar: cursor.bar).map({ layout.lines[$0] }),
            let bar = line.bars.first(where: { $0.index == cursor.bar }),
            let row = line.warningRow,
            let fill = BarCheck.fill(
                song: song, track: trackIndex, bar: cursor.bar, voice: cursor.voice)
        else { return nil }
        let left = bar.left + 5
        let beats = CGFloat(fill.beatsInBar)
        let total = CGFloat(fill.total)
        // As wide as the bar, but never past the edge of the page.
        let scale = min(
            (bar.right - bar.left - 10) / beats,
            max(1, layout.width - left - 2) / max(total, beats))
        let top = row.lowerBound + 14
        func box(from start: CGFloat, length: CGFloat) -> CGRect {
            CGRect(x: left + start * scale, y: top, width: length * scale, height: 9)
        }
        let post = left + beats * scale
        return BarRuler(
            bar: cursor.bar,
            pieces: fill.pieces.map { box(from: CGFloat($0.start), length: CGFloat($0.length)) },
            rests: fill.pieces.map(\.isRest),
            current: fill.pieces.firstIndex { $0.beat == cursor.beat },
            beatStarts: (0..<fill.beatsInBar).map { left + CGFloat($0) * scale }, post: post,
            missing: fill.problem?.isTooLong == false
                ? box(from: total, length: beats - total) : nil,
            text: fill.problem?.text ?? "\(Self.voiceName(cursor.voice)): full",
            textOrigin: CGPoint(x: left, y: row.lowerBound + 1),
            isTooLong: fill.problem?.isTooLong)
    }

    // MARK: Drawing (layout coordinates)

    /// Under the tab: Quiet's tint, with a solid edge when too long and a dashed one when short.
    func drawBarTints() {
        guard barLengths == .quiet else { return }
        for line in layout.lines {
            guard let row = line.warningRow else { continue }
            for bar in line.bars {
                guard let problems = barCheck.problems[bar.index] else { continue }
                let isTooLong = problems.contains(where: \.isTooLong)
                let color = Self.color(tooLong: isTooLong)
                let path = NSBezierPath(
                    roundedRect: CGRect(
                        x: bar.left + 1, y: row.lowerBound, width: bar.right - bar.left - 2,
                        height: line.top + line.height - 3 - row.lowerBound), xRadius: 5,
                    yRadius: 5)
                color.withAlphaComponent(0.1).setFill()
                path.fill()
                color.setStroke()
                path.lineWidth = 1
                if !isTooLong { path.setLineDash([4, 3], count: 2, phase: 0) }
                path.stroke()
            }
        }
    }

    /// Over the tab: the words or marks, and the ruler.
    func drawBarFlags() {
        for flag in barFlags {
            let color = Self.color(tooLong: flag.problem.isTooLong)
            var origin = flag.frame.origin
            if barLengths == .ruler {
                // ▲ filled: too long. ▽ outlined: something missing.
                let (x, y) = (flag.frame.minX, flag.frame.minY + 2)
                let isTooLong = flag.problem.isTooLong
                let triangle = NSBezierPath()
                triangle.move(to: CGPoint(x: x, y: isTooLong ? y + 7.5 : y))
                triangle.line(to: CGPoint(x: x + 8.5, y: isTooLong ? y + 7.5 : y))
                triangle.line(to: CGPoint(x: x + 4.25, y: isTooLong ? y : y + 7.5))
                triangle.close()
                color.set()
                if isTooLong { triangle.fill() } else { triangle.stroke() }
                origin.x += 11
            }
            Self.draw(flag.text, at: origin, font: Self.flagFont, color: color)
        }
        if let barRuler { draw(barRuler) }
    }

    private func draw(_ ruler: BarRuler) {
        let tooLong = Self.color(tooLong: true)
        for (index, piece) in ruler.pieces.enumerated() {
            let isPast = piece.maxX > ruler.post + 0.01
            let isCurrent = index == ruler.current
            let color = isPast ? tooLong : cursorColor
            let path = NSBezierPath(
                roundedRect: piece.insetBy(dx: min(0.6, piece.width / 4), dy: 0), xRadius: 1.5,
                yRadius: 1.5)
            color.withAlphaComponent(isCurrent ? 0.85 : 0.2).setFill()
            path.fill()
            color.setStroke()
            path.lineWidth = isCurrent ? 1.4 : 0.8
            if ruler.rests[index] { path.setLineDash([2, 2], count: 2, phase: 0) }
            path.stroke()
        }
        if let missing = ruler.missing { drawGap(missing) }
        NSColor.secondaryLabelColor.setFill()
        let bottom = (ruler.pieces.first?.maxY ?? 0)
        let step = (ruler.post - (ruler.beatStarts.first ?? 0)) / CGFloat(ruler.beatStarts.count)
        for (index, x) in ruler.beatStarts.enumerated() {
            CGRect(x: x, y: bottom, width: 0.8, height: 3).fill()
            let number = "\(index + 1)"
            let width = Self.width(number, Self.rulerFont)
            guard step > width + 2 else { continue }
            Self.draw(
                number, at: CGPoint(x: x + (step - width) / 2, y: bottom + 0.5),
                font: Self.rulerFont, color: .secondaryLabelColor)
        }
        NSColor.labelColor.setFill()
        CGRect(x: ruler.post - 0.9, y: bottom - 13, width: 1.8, height: 17).fill()
        Self.draw(
            ruler.text, at: ruler.textOrigin,
            font: ruler.isTooLong == nil ? Self.rulerFont : Self.flagFont,
            color: ruler.isTooLong.map(Self.color(tooLong:)) ?? .secondaryLabelColor)
    }

    /// A striped, dashed box for the time that's missing.
    private func drawGap(_ gap: CGRect) {
        let color = Self.color(tooLong: false)
        let box = gap.insetBy(dx: min(0.8, gap.width / 4), dy: 0)
        color.setStroke()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: box).addClip()
        let stripes = NSBezierPath()
        for x in stride(from: box.minX - box.height, to: box.maxX, by: 4) {
            stripes.move(to: CGPoint(x: x, y: box.maxY))
            stripes.line(to: CGPoint(x: x + box.height, y: box.minY))
        }
        stripes.lineWidth = 1.2
        stripes.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let edge = NSBezierPath(rect: box)
        edge.setLineDash([3, 2], count: 2, phase: 0)
        edge.stroke()
    }

    private static func draw(_ text: String, at point: CGPoint, font: NSFont, color: NSColor) {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            .draw(at: point)
    }
}
