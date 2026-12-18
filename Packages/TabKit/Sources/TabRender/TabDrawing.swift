import CoreGraphics
import CoreText

/// The colours the tab is drawn in.
public struct TabColors: Sendable {
    /// Fret numbers, bar numbers, section names and the marks around the tab.
    public var ink: CGColor
    /// String names.
    public var secondary: CGColor
    public var strings: CGColor
    public var barLines: CGColor

    public init(ink: CGColor, secondary: CGColor, strings: CGColor, barLines: CGColor) {
        self.ink = ink
        self.secondary = secondary
        self.strings = strings
        self.barLines = barLines
    }

    /// For images: black on white, as printed music; string names in grey.
    public static let light = TabColors(
        ink: srgb(0x000000), secondary: srgb(0x555555), strings: srgb(0x000000),
        barLines: srgb(0x000000))
    /// For images: near-white on near-black.
    public static let dark = TabColors(
        ink: srgb(0xF2F2F7), secondary: srgb(0xA1A1A6), strings: srgb(0xD1D1D6),
        barLines: srgb(0xF2F2F7))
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
            context.setLineWidth(layout.style.stringLineWidth)
            for (y, segments) in zip(line.stringYs, line.stringSegments) {
                // A half-point line just below the half point fills one whole pixel on a Retina
                // screen instead of blurring across two.
                let crisp = (y * 2).rounded() / 2 + layout.style.stringLineWidth / 2
                for segment in segments {
                    context.move(to: CGPoint(x: segment.lowerBound, y: crisp))
                    context.addLine(to: CGPoint(x: segment.upperBound, y: crisp))
                }
            }
            context.strokePath()

            context.setStrokeColor(colors.barLines)
            context.setLineWidth(layout.style.barLineWidth)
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
                case .barNumber:
                    text(
                        label.text, font: fonts.label, color: colors.ink, frame: label.frame,
                        in: context)
                case .stringName:
                    text(
                        label.text, font: fonts.stringName, color: colors.secondary,
                        frame: label.frame, in: context)
                case .sectionName:
                    text(
                        label.text, font: fonts.section, color: colors.ink, frame: label.frame,
                        in: context)
                }
            }
            drawRhythm(line.rhythm, fonts: fonts, color: colors.ink, in: context)
            drawMarks(
                line.marks, line: line, fonts: fonts, style: layout.style, colors: colors,
                in: context)
        }
    }

    /// Bar-level marks: repeat signs, double and final bars, time signatures, tempo, directions,
    /// key changes, triplet feel, tuning and capo, ending brackets.
    private static func drawMarks(
        _ marks: TabLayout.Marks, line: TabLayout.Line, fonts: TabFonts, style: TabStyle,
        colors: TabColors, in context: CGContext
    ) {
        let top = line.staffTop
        let bottom = line.staffBottom
        context.setLineWidth(style.barLineWidth)
        context.setStrokeColor(colors.barLines)
        context.setFillColor(colors.barLines)
        // Thin lines first: filling a rectangle clears the path being built.
        for barLine in marks.barLines where barLine.kind == .thin {
            let crisp = (barLine.x * 2).rounded() / 2
            context.move(to: CGPoint(x: crisp, y: top))
            context.addLine(to: CGPoint(x: crisp, y: bottom))
        }
        context.strokePath()
        for barLine in marks.barLines where barLine.kind == .thick {
            let width = style.thickLineWidth
            context.fill(
                CGRect(x: barLine.x - width / 2, y: top, width: width, height: bottom - top))
        }

        context.setFillColor(colors.ink)
        context.setStrokeColor(colors.ink)
        for dot in marks.repeatDots {
            context.fillEllipse(in: CGRect(x: dot.x - 1.8, y: dot.y - 1.8, width: 3.6, height: 3.6))
        }
        let signatureFont = fonts.symbols(size: (bottom - top) * style.timeSignatureScale)
        for signature in marks.timeSignatures {
            for (number, frame) in [
                (signature.numerator, signature.upper), (signature.denominator, signature.lower),
            ] {
                symbols(
                    LayoutBuilder.timeSignatureDigits(number), font: signatureFont,
                    color: colors.ink, centeredAt: CGPoint(x: frame.midX, y: frame.midY),
                    in: context)
            }
        }
        for mark in marks.texts {
            let font: CTFont =
                switch mark.kind {
                case .tuning, .repeatCount, .ending: fonts.mark
                case .tempoName, .tempoValue: fonts.markBold
                case .tempoWord, .key: fonts.expression
                case .direction: fonts.direction
                }
            text(mark.text, font: font, color: colors.ink, frame: mark.frame, in: context)
        }
        for symbol in marks.symbols {
            let frame = symbol.frame
            let halves = [
                CGPoint(x: frame.minX + (frame.width - 2) / 4, y: frame.midY),
                CGPoint(x: frame.maxX - (frame.width - 2) / 4, y: frame.midY),
            ]
            let center = CGPoint(x: frame.midX, y: frame.midY)
            switch symbol.kind {
            case .quarterNote:
                let font = fonts.symbols(size: LayoutBuilder.quarterNoteSize)
                glyph(0xECA5, font: font, color: colors.ink, centeredAt: center, in: context)
            case .segno, .segnoSegno:
                let font = fonts.symbols(size: LayoutBuilder.segnoSize)
                for point in symbol.kind == .segno ? [center] : halves {
                    glyph(0xE047, font: font, color: colors.ink, centeredAt: point, in: context)
                }
            case .coda, .doubleCoda:
                let font = fonts.symbols(size: LayoutBuilder.codaSize)
                for point in symbol.kind == .coda ? [center] : halves {
                    glyph(0xE048, font: font, color: colors.ink, centeredAt: point, in: context)
                }
            case .swingEighths, .swingSixteenths, .straight:
                drawSwing(symbol.kind, in: frame, fonts: fonts, color: colors.ink, context: context)
            }
        }
        context.setStrokeColor(colors.ink)
        for ending in marks.endings {
            let y = (ending.y * 2).rounded() / 2 + 0.5
            let hook: CGFloat = 9
            context.move(to: CGPoint(x: ending.left, y: ending.hookLeft ? y + hook : y))
            context.addLine(to: CGPoint(x: ending.left, y: y))
            context.addLine(to: CGPoint(x: ending.right, y: y))
            if ending.hookRight { context.addLine(to: CGPoint(x: ending.right, y: y + hook)) }
            context.strokePath()
        }
    }

    /// Triplet feel, as printed above swung music: two eighths = a triplet's quarter and eighth
    /// (two sixteenths = eighth and sixteenth), or two eighths = two eighths where it stops.
    private static func drawSwing(
        _ kind: TabLayout.Marks.Symbol.Kind, in frame: CGRect, fonts: TabFonts, color: CGColor,
        context: CGContext
    ) {
        let head = fonts.symbols(size: 14)
        let headWidth: CGFloat = 4.13
        let headY = frame.maxY - 1.75
        let sixteenths = kind == .swingSixteenths
        /// A note at `x` with its stem up to `stemTop`; returns the stem's x.
        func note(_ x: CGFloat, stemTop: CGFloat) -> CGFloat {
            glyph(0xE0A4, font: head, color: color, origin: CGPoint(x: x, y: headY), in: context)
            let stemX = x + headWidth - 0.9
            context.fill(CGRect(x: stemX, y: stemTop, width: 0.9, height: headY - 0.5 - stemTop))
            return stemX
        }
        func beam(_ from: CGFloat, _ to: CGFloat, y: CGFloat) {
            context.fill(CGRect(x: from, y: y, width: to + 0.9 - from, height: 1.8))
        }
        // Left: two beamed eighths (or sixteenths).
        let top = frame.minY + 3.5
        let first = note(frame.minX, stemTop: top)
        let second = note(frame.minX + 8, stemTop: top)
        beam(first, second, y: top)
        if sixteenths { beam(first, second, y: top + 2.8) }
        // "="
        context.fill(CGRect(x: frame.minX + 15.5, y: frame.minY + 7.5, width: 5, height: 0.9))
        context.fill(CGRect(x: frame.minX + 15.5, y: frame.minY + 10, width: 5, height: 0.9))
        // Right: what they're played as.
        let rightTop = kind == .straight ? top : frame.minY + 5
        let third = note(frame.minX + 24, stemTop: rightTop)
        let fourth = note(frame.minX + 32, stemTop: rightTop)
        switch kind {
        case .straight:
            beam(third, fourth, y: top)
        case .swingSixteenths:
            beam(third, fourth, y: rightTop)
            context.fill(CGRect(x: fourth - 3, y: rightTop + 2.8, width: 3.9, height: 1.8))
        default:
            // A quarter, then an eighth with its flag.
            glyph(
                0xE240, font: head, color: color, origin: CGPoint(x: fourth, y: rightTop),
                in: context)
        }
        if kind != .straight {
            glyph(
                0xE883, font: fonts.symbols(size: 10), color: color,
                centeredAt: CGPoint(x: (third + fourth) / 2 + 0.5, y: frame.minY + 1.8),
                in: context)
        }
    }

    /// Draws several Bravura glyphs with the middle of their outline at `center`.
    private static func symbols(
        _ text: String, font: CTFont, color: CGColor, centeredAt center: CGPoint,
        in context: CGContext
    ) {
        let line = TabFonts.line(text, font: font, color: color)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y + bounds.midY)
        CTLineDraw(line, context)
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
