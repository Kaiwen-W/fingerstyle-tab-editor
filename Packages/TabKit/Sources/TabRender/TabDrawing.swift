import CoreGraphics
import CoreText

/// The colours the tab is drawn in.
public struct TabColors: Sendable {
    /// Fret numbers and section names.
    public var ink: CGColor
    /// Bar numbers and string names.
    public var secondary: CGColor
    public var strings: CGColor
    public var barLines: CGColor

    public init(ink: CGColor, secondary: CGColor, strings: CGColor, barLines: CGColor) {
        self.ink = ink
        self.secondary = secondary
        self.strings = strings
        self.barLines = barLines
    }

    /// For images: dark grey on white.
    public static let light = TabColors(
        ink: srgb(0x1D1D1F), secondary: srgb(0x6E6E73), strings: srgb(0xB8B8BE),
        barLines: srgb(0x7C7C82))
    /// For images: light grey on near-black.
    public static let dark = TabColors(
        ink: srgb(0xF2F2F7), secondary: srgb(0xA1A1A6), strings: srgb(0x56565B),
        barLines: srgb(0x9A9AA0))
    public static let lightBackground = srgb(0xFFFFFF)
    public static let darkBackground = srgb(0x1E1E1E)

    static func srgb(_ hex: UInt32) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Paints a `TabLayout` into a Core Graphics context whose y axis points down (as in a flipped
/// view). Works the same for the screen, PNG images and, later, PDF.
public enum TabDrawing {
    /// Draws the lines that touch `rect` (everything when nil).
    public static func draw(
        _ layout: TabLayout, in context: CGContext, colors: TabColors, rect: CGRect? = nil
    ) {
        let fonts = TabFonts(style: layout.style)
        context.saveGState()
        defer { context.restoreGState() }
        // The y axis points down, so text has to be flipped back upright.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setLineWidth(1)
        for line in layout.lines {
            if let rect, line.top >= rect.maxY || line.top + line.height <= rect.minY { continue }

            context.setStrokeColor(colors.strings)
            for (y, segments) in zip(line.stringYs, line.stringSegments) {
                for segment in segments {
                    context.move(to: CGPoint(x: segment.lowerBound, y: y))
                    context.addLine(to: CGPoint(x: segment.upperBound, y: y))
                }
            }
            context.strokePath()

            context.setStrokeColor(colors.barLines)
            for x in [line.staffLeft] + line.bars.map(\.right) {
                // On a half point, so a 1-point line covers whole pixels on a Retina screen.
                let crisp = (x * 2).rounded() / 2
                context.move(to: CGPoint(x: crisp, y: line.staffTop))
                context.addLine(to: CGPoint(x: crisp, y: line.staffBottom))
            }
            context.strokePath()

            for note in line.bars.flatMap(\.notes) {
                text(note.text, font: fonts.fret, color: colors.ink, frame: note.frame, in: context)
            }
            for label in line.labels {
                switch label.kind {
                case .barNumber, .stringName:
                    text(
                        label.text, font: fonts.label, color: colors.secondary, frame: label.frame,
                        in: context)
                case .sectionName:
                    text(
                        label.text, font: fonts.section, color: colors.ink, frame: label.frame,
                        in: context)
                    if let box = label.box {
                        context.setStrokeColor(colors.ink)
                        context.stroke(box.insetBy(dx: 0.5, dy: 0.5))
                    }
                }
            }
            drawRhythm(line.rhythm, fonts: fonts, color: colors.ink, in: context)
        }
    }

    /// Stems, beams, flags, dots, rests, tuplet numbers, tie arcs and circles. Symbols are
    /// Bravura glyphs (SMuFL code points).
    private static func drawRhythm(
        _ rhythm: TabLayout.Rhythm, fonts: TabFonts, color: CGColor, in context: CGContext
    ) {
        context.setFillColor(color)
        context.setStrokeColor(color)
        for stem in rhythm.stems { context.fill(stem.frame) }
        for beam in rhythm.beams { context.fill(beam.frame) }
        for dot in rhythm.dots {
            context.fillEllipse(
                in: CGRect(x: dot.center.x - 1.4, y: dot.center.y - 1.4, width: 2.8, height: 2.8))
        }
        for flag in rhythm.flags {
            // flag8thUp U+E240, flag8thDown U+E241, then 16th, 32nd… in pairs.
            let code = 0xE240 + 2 * max(0, flag.count - 1) + (flag.stemUp ? 0 : 1)
            glyph(
                code, font: fonts.symbols, color: color,
                origin: CGPoint(x: flag.x - 0.5, y: flag.y), in: context)
        }
        for rest in rhythm.rests {
            // restWhole U+E4E3, restHalf U+E4E4, restQuarter U+E4E5, rest8th U+E4E6…
            let code = 0xE4E3 + min(max(Int(rest.duration) + 2, 0), 8)
            glyph(code, font: fonts.symbols, color: color, centeredAt: rest.center, in: context)
        }
        context.setLineWidth(1)
        for tuplet in rhythm.tuplets {
            // tuplet0 U+E880 … tuplet9 U+E889.
            let digits = String(tuplet.number).compactMap(\.wholeNumberValue)
            let width = CGFloat(digits.count) * 7
            for (index, digit) in digits.enumerated() {
                let center = CGPoint(
                    x: tuplet.center.x - width / 2 + 3.5 + CGFloat(index) * 7, y: tuplet.center.y)
                glyph(
                    0xE880 + digit, font: fonts.symbols, color: color, centeredAt: center,
                    in: context)
            }
            if let bracket = tuplet.bracket {
                let hook: CGFloat = tuplet.stemUp ? 3 : -3  // towards the notes
                let y = tuplet.center.y
                context.move(to: CGPoint(x: bracket.lowerBound, y: y + hook))
                context.addLine(to: CGPoint(x: bracket.lowerBound, y: y))
                context.addLine(to: CGPoint(x: tuplet.center.x - width / 2 - 2, y: y))
                context.move(to: CGPoint(x: tuplet.center.x + width / 2 + 2, y: y))
                context.addLine(to: CGPoint(x: bracket.upperBound, y: y))
                context.addLine(to: CGPoint(x: bracket.upperBound, y: y + hook))
                context.strokePath()
            }
        }
        for tie in rhythm.ties {
            // Short arcs stay flat, so they don't turn into a caret.
            let lift = min(6, (tie.to - tie.from) * 0.3)
            context.move(to: CGPoint(x: tie.from, y: tie.y))
            context.addQuadCurve(
                to: CGPoint(x: tie.to, y: tie.y),
                control: CGPoint(x: (tie.from + tie.to) / 2, y: tie.y - lift))
            context.strokePath()
        }
        for circle in rhythm.circles { context.strokeEllipse(in: circle.frame) }
    }

    /// Draws a Bravura glyph with its origin at `origin`.
    private static func glyph(
        _ code: Int, font: CTFont, color: CGColor, origin: CGPoint, in context: CGContext
    ) {
        guard let scalar = Unicode.Scalar(code) else { return }
        context.textPosition = origin
        CTLineDraw(TabFonts.line(String(Character(scalar)), font: font, color: color), context)
    }

    /// Draws a Bravura glyph with the middle of its outline at `center`.
    private static func glyph(
        _ code: Int, font: CTFont, color: CGColor, centeredAt center: CGPoint,
        in context: CGContext
    ) {
        guard let scalar = Unicode.Scalar(code) else { return }
        let line = TabFonts.line(String(Character(scalar)), font: font, color: color)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        // The y axis points down, so the glyph's upward offsets are subtracted.
        context.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y + bounds.midY)
        CTLineDraw(line, context)
    }

    /// Draws `text` with its baseline on the bottom edge of `frame`.
    private static func text(
        _ text: String, font: CTFont, color: CGColor, frame: CGRect, in context: CGContext
    ) {
        context.textPosition = CGPoint(x: frame.minX, y: frame.maxY)
        CTLineDraw(TabFonts.line(text, font: font, color: color), context)
    }
}
