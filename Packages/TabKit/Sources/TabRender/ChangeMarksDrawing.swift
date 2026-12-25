import CoreGraphics
import CoreText

extension ChangeMarks {
    public struct Colors: Sendable {
        /// What is there now: boxes and added length.
        public var new: CGColor
        /// What went.
        public var gone: CGColor
        /// How long a note rang all along.
        public var rang: CGColor
        /// Behind a number that went, over the string.
        public var background: CGColor

        public init(new: CGColor, gone: CGColor, rang: CGColor, background: CGColor) {
            self.new = new
            self.gone = gone
            self.rang = rang
            self.background = background
        }

        public static let light = Colors(
            new: TabColors.srgb(0x0A64D8), gone: TabColors.srgb(0xB3261E),
            rang: TabColors.srgb(0x6E6E73), background: TabColors.lightBackground)
        public static let dark = Colors(
            new: TabColors.srgb(0x5AABFF), gone: TabColors.srgb(0xFF8A80),
            rang: TabColors.srgb(0xA1A1A6), background: TabColors.darkBackground)
    }

    /// A small picture of a mark for the words that explain it, `size` wide and high.
    public static func draw(
        _ key: Key, in context: CGContext, size: CGSize, colors: Colors
    ) {
        let (y, box) = (
            size.height / 2,
            CGRect(x: size.width / 2 - 6, y: size.height / 2 - 5, width: 11, height: 10)
        )
        func line(_ kind: Length.Kind) {
            draw(
                Length(kind: kind, bar: 0, from: 1, to: size.width - 1, y: y, isEnd: true),
                in: context, colors: colors)
        }
        func square(_ sign: Sign) {
            draw(Box(kind: .note, sign: sign, bar: 0, frame: box), in: context, colors: colors)
        }
        switch key {
        case .rang: line(.rang)
        case .rings: line(.added)
        case .lost: line(.lost)
        case .changed: square(.changed)
        case .added: square(.added)
        case .removed: square(.removed)
        }
    }

    /// Over the tab, in a context whose y axis points down.
    func draw(in context: CGContext, style: TabStyle, colors: Colors, rect: CGRect?) {
        let fonts = TabFonts(style: style)
        context.saveGState()
        defer { context.restoreGState() }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        func isSeen(_ frame: CGRect) -> Bool {
            rect?.intersects(frame.insetBy(dx: -10, dy: -10)) ?? true
        }
        for length in lengths
        where isSeen(CGRect(x: length.from, y: length.y, width: length.to - length.from, height: 1))
        {
            Self.draw(length, in: context, colors: colors)
        }
        for ghost in ghosts where isSeen(ghost.frame) {
            context.setFillColor(colors.background)
            context.fill(ghost.frame.insetBy(dx: -2, dy: -1.5))
            context.textPosition = CGPoint(x: ghost.frame.minX, y: ghost.frame.maxY)
            CTLineDraw(TabFonts.line(ghost.text, font: fonts.fret, color: colors.gone), context)
        }
        for box in boxes where isSeen(box.frame) { Self.draw(box, in: context, colors: colors) }
    }

    private static func draw(_ length: Length, in context: CGContext, colors: Colors) {
        context.saveGState()
        defer { context.restoreGState() }
        let (color, width, tick): (CGColor, CGFloat, CGFloat) =
            switch length.kind {
            case .rang: (colors.rang, 1.6, 3)
            case .added: (colors.new, 3.2, 4)
            case .lost: (colors.gone, 1.6, 3)
            }
        context.setStrokeColor(color)
        context.setLineWidth(width)
        if length.kind == .lost { context.setLineDash(phase: 0, lengths: [3, 2.5]) }
        context.move(to: CGPoint(x: length.from, y: length.y))
        context.addLine(to: CGPoint(x: length.to, y: length.y))
        context.strokePath()
        guard length.isEnd else { return }
        context.setLineDash(phase: 0, lengths: [])
        context.setLineWidth(1.4)
        context.move(to: CGPoint(x: length.to, y: length.y - tick))
        context.addLine(to: CGPoint(x: length.to, y: length.y + tick))
        context.strokePath()
    }

    private static func draw(_ box: Box, in context: CGContext, colors: Colors) {
        context.saveGState()
        defer { context.restoreGState() }
        let isGone = box.sign == .removed
        context.setStrokeColor(isGone ? colors.gone : colors.new)
        context.setLineWidth(1.2)
        if isGone { context.setLineDash(phase: 0, lengths: [2.5, 2]) }
        let radius = min(3, box.frame.width / 2, box.frame.height / 2)
        context.addPath(
            CGPath(
                roundedRect: box.frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.strokePath()
        guard box.sign != .changed else { return }
        // + or − outside the top right corner.
        context.setLineDash(phase: 0, lengths: [])
        context.setLineWidth(1.3)
        let center = CGPoint(x: box.frame.maxX + 4, y: box.frame.minY)
        context.move(to: CGPoint(x: center.x - 2.5, y: center.y))
        context.addLine(to: CGPoint(x: center.x + 2.5, y: center.y))
        if !isGone {
            context.move(to: CGPoint(x: center.x, y: center.y - 2.5))
            context.addLine(to: CGPoint(x: center.x, y: center.y + 2.5))
        }
        context.strokePath()
    }
}

extension TabDrawing {
    /// What changed, over the tab `layout` was drawn from.
    public static func draw(
        _ marks: ChangeMarks, on layout: TabLayout, in context: CGContext,
        colors: ChangeMarks.Colors, rect: CGRect? = nil
    ) {
        marks.draw(in: context, style: layout.style, colors: colors, rect: rect)
    }
}
