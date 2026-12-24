import CoreGraphics
import TabKit

/// The signs for straight and swung music as on the tab, for the app's buttons (S8.2).
public enum FeelSign {
    public static let size = CGSize(width: 38, height: 15)

    /// Its top-left corner at `origin`, in a context whose y axis points down.
    public static func draw(
        _ feel: Feel, at origin: CGPoint, color: CGColor, in context: CGContext
    ) {
        let kind: TabLayout.Marks.Symbol.Kind =
            switch feel {
            case .straight: .straight
            case .swungQuavers: .swingEighths
            case .swungSemiquavers: .swingSixteenths
            }
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setFillColor(color)
        TabDrawing.drawSwing(
            kind, in: CGRect(origin: origin, size: size), fonts: TabFonts(style: TabStyle()),
            color: color, context: context)
        context.restoreGState()
    }
}
