import CoreGraphics
import CoreText

/// A small piece of tab that shows one of the marks, for the key in Settings › AI. Placed by
/// hand; the marks are painted by the code that paints the real ones.
public struct ChangeExample: Equatable, Sendable {
    public struct Number: Equatable, Sendable {
        public var text: String
        public var frame: CGRect
    }

    public static let size = CGSize(width: 144, height: 62)
    private static let style = TabStyle.standard.forChanges
    /// Three strings, with room above them for a thump.
    static let stringYs = (0..<3).map { 30 + CGFloat($0) * style.stringSpacing }

    public private(set) var numbers: [Number] = []
    public private(set) var thumps: [CGRect] = []
    public private(set) var marks: ChangeMarks

    public init(_ key: ChangeMarks.Key) {
        /// A number in the middle of `x`, on string 0–2.
        func number(_ text: String, _ x: CGFloat, _ string: Int) -> Number {
            Number(
                text: text,
                frame: ChangeMarks.numberFrame(
                    text, x: x, y: Self.stringYs[string], style: Self.style))
        }
        func box(_ number: Number, _ sign: ChangeMarks.Sign) -> ChangeMarks.Box {
            .init(kind: .note, sign: sign, bar: 0, frame: ChangeMarks.box(round: number.frame))
        }
        /// One part after the other, from the number to each `to`.
        func lengths(
            _ number: Number, _ parts: [(kind: ChangeMarks.Length.Kind, to: CGFloat)]
        ) -> [ChangeMarks.Length] {
            var from = ChangeMarks.box(round: number.frame).maxX + 0.5
            return parts.map { part in
                defer { from = part.to }
                return .init(
                    kind: part.kind, bar: 0, from: from, to: part.to, y: number.frame.midY,
                    isEnd: true)
            }
        }
        var boxes: [ChangeMarks.Box] = []
        var lines: [ChangeMarks.Length] = []
        var ghosts: [ChangeMarks.Ghost] = []
        switch key {
        case .rang, .rings, .lost:
            let bass = number("3", 18, 1)
            numbers = [number("5", 60, 0), number("7", 100, 0), bass]
            switch key {
            case .rings: lines = lengths(bass, [(.rang, 60), (.added, 132)])
            case .lost: lines = lengths(bass, [(.rang, 52), (.lost, 116)])
            default: lines = lengths(bass, [(.rang, 92)])
            }
            if key != .rang { boxes = [box(bass, .changed)] }
        case .changed:
            let changed = number("11", 70, 1)
            numbers = [number("5", 28, 1), changed, number("8", 114, 1)]
            boxes = [box(changed, .changed)]
        case .added:
            let new = number("2", 40, 1)
            numbers = [number("4", 40, 0), new, number("7", 100, 0)]
            let radius = LayoutBuilder.thumpRadius
            let thump = CGRect(
                x: 100 - radius, y: 14 - radius, width: radius * 2, height: radius * 2)
            thumps = [thump]
            boxes = [
                box(new, .added),
                .init(kind: .hit, sign: .added, bar: 0, frame: thump.insetBy(dx: -3, dy: -3)),
            ]
        case .removed:
            let gone = number("9", 70, 1)
            numbers = [number("5", 28, 1), number("8", 114, 1)]
            ghosts = [.init(text: gone.text, frame: gone.frame)]
            boxes = [box(gone, .removed)]
        }
        marks = ChangeMarks(boxes: boxes, lengths: lines, ghosts: ghosts, key: [key])
    }

    /// The strings, with gaps for the numbers on them.
    private func segments(at y: CGFloat) -> [ClosedRange<CGFloat>] {
        let gaps = (numbers.map(\.frame) + marks.ghosts.map(\.frame))
            .filter { abs($0.midY - y) < 1 }
            .sorted { $0.minX < $1.minX }
        var (from, found): (CGFloat, [ClosedRange<CGFloat>]) = (0, [])
        for gap in gaps {
            found.append(from...(gap.minX - 1.5))
            from = gap.maxX + 1.5
        }
        return found + [from...Self.size.width]
    }

    fileprivate func draw(
        in context: CGContext, colors: TabColors, markColors: ChangeMarks.Colors
    ) {
        let (style, fonts) = (Self.style, TabFonts(style: Self.style))
        context.saveGState()
        defer { context.restoreGState() }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setStrokeColor(colors.strings)
        context.setLineWidth(style.stringLineWidth)
        for y in Self.stringYs {
            for segment in segments(at: y) {
                context.move(to: CGPoint(x: segment.lowerBound, y: y))
                context.addLine(to: CGPoint(x: segment.upperBound, y: y))
            }
        }
        context.strokePath()
        for number in numbers {
            context.textPosition = CGPoint(x: number.frame.minX, y: number.frame.maxY)
            CTLineDraw(TabFonts.line(number.text, font: fonts.fret, color: colors.ink), context)
        }
        context.setStrokeColor(colors.ink)
        context.setLineWidth(style.thumpWidth)
        for thump in thumps { context.strokeEllipse(in: thump) }
        marks.draw(in: context, style: style, colors: markColors, rect: nil)
    }
}

extension TabDrawing {
    /// In a context whose y axis points down, `ChangeExample.size` wide and high.
    public static func draw(
        _ example: ChangeExample, in context: CGContext, colors: TabColors,
        markColors: ChangeMarks.Colors
    ) {
        example.draw(in: context, colors: colors, markColors: markColors)
    }
}
