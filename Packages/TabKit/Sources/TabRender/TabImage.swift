import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The tab as a PNG, for `tabtool render` and snapshot tests.
public enum TabImage {
    /// Draws the layout's lines `lines` (all when nil) at `scale` pixels per point, with `margin`
    /// points of background around them, and `marks` over them. The image is sRGB, so it looks the same on any Mac.
    public static func render(
        _ layout: TabLayout, lines: Range<Int>? = nil, colors: TabColors, background: CGColor,
        scale: CGFloat = 2, margin: CGFloat = 16, marks: ChangeMarks? = nil,
        markColors: ChangeMarks.Colors = .light
    ) -> CGImage? {
        let range = lines ?? layout.lines.indices
        guard !range.isEmpty, range.lowerBound >= 0, range.upperBound <= layout.lines.count,
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let top = layout.lines[range.lowerBound].top
        let last = layout.lines[range.upperBound - 1]
        let height = last.top + last.height - top
        let pixelWidth = Int(((layout.width + 2 * margin) * scale).rounded(.up))
        let pixelHeight = Int(((height + 2 * margin) * scale).rounded(.up))
        guard
            let context = CGContext(
                data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(background)
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        // Points, with the y axis pointing down, and the first line `margin` from the top.
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: margin, y: margin - top)
        TabDrawing.draw(
            layout, in: context, colors: colors,
            rect: CGRect(x: 0, y: top, width: layout.width, height: height))
        if let marks { TabDrawing.draw(marks, on: layout, in: context, colors: markColors) }
        return context.makeImage()
    }

    public static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
