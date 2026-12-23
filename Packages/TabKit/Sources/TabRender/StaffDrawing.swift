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
}
