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
        }
    }

    /// Draws `text` with its baseline on the bottom edge of `frame`.
    private static func text(
        _ text: String, font: CTFont, color: CGColor, frame: CGRect, in context: CGContext
    ) {
        context.textPosition = CGPoint(x: frame.minX, y: frame.maxY)
        CTLineDraw(TabFonts.line(text, font: font, color: color), context)
    }
}
