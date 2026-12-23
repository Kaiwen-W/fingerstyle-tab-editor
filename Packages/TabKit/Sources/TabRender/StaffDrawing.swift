import CoreGraphics
import CoreText

extension TabDrawing {
    /// The staff above a line of tab: lines, bar lines, clef, key and time signatures, heads,
    /// signs and short lines.
    static func drawStaff(
        _ staff: TabLayout.Staff, line: TabLayout.Line, fonts: TabFonts, style: TabStyle,
        colors: TabColors, in context: CGContext
    ) {
        guard let top = staff.lineYs.first, let bottom = staff.lineYs.last else { return }
        context.setStrokeColor(colors.strings)
        context.setLineWidth(style.stringLineWidth)
        for y in staff.lineYs {
            let crisp = (y * 2).rounded() / 2 + style.stringLineWidth / 2
            context.move(to: CGPoint(x: line.staffLeft, y: crisp))
            context.addLine(to: CGPoint(x: line.staffRight, y: crisp))
        }
        context.strokePath()

        context.setStrokeColor(colors.barLines)
        context.setFillColor(colors.barLines)
        context.setLineWidth(style.barLineWidth)
        // The line at the left edge goes on down to the tab.
        let thin =
            [(line.staffLeft, line.staffTop)] + line.bars.map { ($0.right, bottom) }
            + line.marks.barLines.filter { $0.kind == .thin }.map { ($0.x, bottom) }
        for (x, end) in thin {
            let crisp = (x * 2).rounded() / 2
            context.move(to: CGPoint(x: crisp, y: top))
            context.addLine(to: CGPoint(x: crisp, y: end))
        }
        context.strokePath()
        for mark in line.marks.barLines where mark.kind == .thick {
            let width = style.thickLineWidth
            context.fill(
                CGRect(x: mark.x - width / 2, y: top, width: width, height: bottom - top))
        }

        context.setFillColor(colors.ink)
        for dot in staff.repeatDots {
            context.fillEllipse(in: CGRect(x: dot.x - 1.4, y: dot.y - 1.4, width: 2.8, height: 2.8))
        }
        for ledger in staff.ledgerLines { context.fill(ledger) }

        let font = fonts.symbols(size: 4 * style.staffSpace)
        let small = fonts.symbols(size: 4 * style.staffSpace * LayoutBuilder.reminderScale)
        func draw(_ glyph: StaffGlyph, in frame: CGRect) {
            self.glyph(
                glyph.code, font: font, color: colors.ink,
                origin: CGPoint(
                    x: frame.minX, y: frame.maxY + glyph.box.minY * style.staffSpace), in: context)
        }
        draw(.clef, in: staff.clef)
        for head in staff.heads { draw(head.glyph, in: head.frame) }
        for sign in staff.keySigns + staff.signs.filter({ !$0.isReminder }) {
            draw(sign.glyph, in: sign.frame)
        }
        drawRhythm(staff.rhythm, font: font, style: style, color: colors.ink, in: context)
        drawTechniques(
            staff.techniques, fonts: fonts, style: style, color: colors.ink, in: context)
        for sign in staff.signs where sign.isReminder {
            let scale = style.staffSpace * LayoutBuilder.reminderScale
            let y = sign.frame.maxY + LayoutBuilder.reminderBox(sign.glyph).minY * style.staffSpace
            var x = sign.frame.minX
            for part in [StaffGlyph.openBracket, sign.glyph, .closeBracket] {
                glyph(
                    part.code, font: small, color: colors.ink, origin: CGPoint(x: x, y: y),
                    in: context)
                x += (part.box.width + LayoutBuilder.bracketGap) * scale
            }
        }
        for mark in staff.timeSignatures {
            for (number, frame) in [(mark.numerator, mark.upper), (mark.denominator, mark.lower)] {
                symbols(
                    LayoutBuilder.timeSignatureDigits(number), font: font, color: colors.ink,
                    centeredAt: CGPoint(x: frame.midX, y: frame.midY), in: context)
            }
        }
    }

    /// The staff's stems, beams, flags, rests, dots, tuplet numbers and ties.
    private static func drawRhythm(
        _ rhythm: StaffRhythm, font: CTFont, style: TabStyle, color: CGColor, in context: CGContext
    ) {
        let space = style.staffSpace
        context.setFillColor(color)
        context.setStrokeColor(color)
        for frame in rhythm.stems.map(\.frame) + rhythm.restLines { context.fill(frame) }
        for beam in rhythm.beams {
            context.addLines(between: beam.corners)
            context.closePath()
            context.fillPath()
        }
        for symbol in rhythm.flags + rhythm.rests + rhythm.dots {
            glyph(
                symbol.glyph.code, font: font, color: color,
                origin: CGPoint(
                    x: symbol.frame.minX, y: symbol.frame.maxY + symbol.glyph.box.minY * space),
                in: context)
        }
        for tuplet in rhythm.tuplets {
            symbols(
                LayoutBuilder.tupletDigits(tuplet.number), font: font, color: color,
                centeredAt: CGPoint(x: tuplet.frame.midX, y: tuplet.frame.midY), in: context)
            context.setLineWidth(0.16 * space)
            for half in tuplet.bracket {
                context.addLines(between: half)
                context.strokePath()
            }
        }
        context.setFillColor(color)
        context.setLineWidth(0.3)
        for tie in rhythm.ties {
            let inset = (tie.end.x - tie.start.x) * StaffRhythm.Tie.shoulder
            let pull = tie.bend * 4 / 3
            curve(
                [
                    tie.start, CGPoint(x: tie.start.x + inset, y: tie.start.y + pull),
                    CGPoint(x: tie.end.x - inset, y: tie.end.y + pull), tie.end,
                ], isAbove: tie.bend < 0, thickness: 0.2 * space, in: context)
        }
    }

    /// A tie or slur: thick in the middle, pointed at the ends; the fine outline keeps short ones
    /// visible.
    private static func curve(
        _ points: [CGPoint], isAbove: Bool, thickness: CGFloat, in context: CGContext
    ) {
        let back = (isAbove ? 1 : -1) * thickness * 4 / 3
        context.move(to: points[0])
        context.addCurve(to: points[3], control1: points[1], control2: points[2])
        context.addCurve(
            to: points[0], control1: CGPoint(x: points[2].x, y: points[2].y + back),
            control2: CGPoint(x: points[1].x, y: points[1].y + back))
        context.closePath()
        context.setLineWidth(0.3)
        context.drawPath(using: .fillStroke)
    }

    /// Slurs, slides, grace notes, accents, staccato and fingering.
    private static func drawTechniques(
        _ marks: StaffTechniques, fonts: TabFonts, style: TabStyle, color: CGColor,
        in context: CGContext
    ) {
        let space = style.staffSpace
        let font = fonts.symbols(size: 4 * space)
        let small = fonts.symbols(size: 4 * space * LayoutBuilder.graceSignScale)
        func draw(_ glyph: StaffGlyph, in frame: CGRect, font: CTFont, scale: CGFloat = 1) {
            self.glyph(
                glyph.code, font: font, color: color,
                origin: CGPoint(
                    x: frame.minX, y: frame.maxY + glyph.box.minY * space * scale), in: context)
        }
        func line(_ start: CGPoint, _ end: CGPoint) {
            context.setLineWidth(0.16 * space)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        }
        context.setFillColor(color)
        context.setStrokeColor(color)
        for slur in marks.slurs {
            curve(slur.points, isAbove: slur.isAbove, thickness: 0.22 * space, in: context)
        }
        for slide in marks.slides { line(slide.start, slide.end) }
        for grace in marks.graces {
            for ledger in grace.ledgerLines { context.fill(ledger) }
            if grace.join.count == 4 {
                curve(grace.join, isAbove: false, thickness: 0.12 * space, in: context)
            } else if grace.join.count == 2 {
                line(grace.join[0], grace.join[1])
            }
            draw(grace.glyph, in: grace.frame, font: font)
            if let sign = grace.sign {
                draw(
                    sign, in: grace.signFrame, font: small, scale: LayoutBuilder.graceSignScale)
            }
        }
        for mark in marks.articulations { draw(mark.glyph, in: mark.frame, font: font) }
        for finger in marks.fingers {
            symbols(
                finger.text, font: fonts.staffFinger(finger.isPicking), color: color,
                centeredAt: CGPoint(x: finger.frame.midX, y: finger.frame.midY), in: context)
        }
    }
}
