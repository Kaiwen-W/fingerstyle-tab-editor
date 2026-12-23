import CoreGraphics
import CoreText
import Foundation

/// Draws a song's pages: as a PDF, or one page as a picture. Always black on white.
public enum PageDrawing {
    /// A PDF with every page; `title` is the document's name inside the file.
    public static func pdf(_ layout: PageLayout, title: String) -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: layout.size)
        let info = [kCGPDFContextTitle: title] as CFDictionary
        guard let consumer = CGDataConsumer(data: data),
            let context = CGContext(consumer: consumer, mediaBox: &box, info)
        else { return nil }
        for page in layout.pages {
            context.beginPDFPage(nil)
            draw(page, of: layout, in: context)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// Page `number` (0-based) on white, at `scale` pixels per point.
    public static func image(
        _ layout: PageLayout, page number: Int, scale: CGFloat = 2
    ) -> CGImage? {
        guard layout.pages.indices.contains(number),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: Int((layout.size.width * scale).rounded()),
                height: Int((layout.size.height * scale).rounded()), bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(TabColors.lightBackground)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        draw(layout.pages[number], of: layout, in: context)
        return context.makeImage()
    }

    /// Into a context whose y axis points up from the page's bottom left corner.
    private static func draw(
        _ page: PageLayout.Page, of layout: PageLayout, in context: CGContext
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 0, y: layout.size.height)
        context.scaleBy(x: 1, y: -1)
        for words in page.words {
            let font = PageLayout.Words.font(words.role, size: words.fontSize)
            let line = TabFonts.line(words.text, font: font, color: TabColors.light.ink)
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            context.textPosition = CGPoint(x: words.frame.minX, y: words.frame.maxY)
            CTLineDraw(line, context)
        }
        for placed in page.lines {
            let line = layout.music.lines[placed.index]
            var music = layout.music
            music.lines = [line]
            context.saveGState()
            context.translateBy(x: placed.frame.minX, y: placed.frame.minY)
            context.scaleBy(x: layout.scale, y: layout.scale)
            context.translateBy(x: 0, y: -line.top)
            TabDrawing.draw(music, in: context, colors: .light)
            context.restoreGState()
        }
    }
}
