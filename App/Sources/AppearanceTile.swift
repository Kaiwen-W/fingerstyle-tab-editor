import AppKit

/// One look to choose in the settings: a small picture of a window with its name under it, as in
/// the Mac's own settings.
final class AppearanceTile: NSButton {
    private static let picture = NSSize(width: 72, height: 50)
    private let style: AppearanceStyle

    init(_ style: AppearanceStyle) {
        self.style = style
        super.init(frame: .zero)
        title = style.title
        setButtonType(.radio)
        focusRingType = .exterior
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: 88, height: 76) }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    private var pictureFrame: NSRect {
        NSRect(
            x: (bounds.width - Self.picture.width) / 2, y: 4, width: Self.picture.width,
            height: Self.picture.height)
    }

    /// The whole tile, name and all, can be clicked.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override var focusRingMaskBounds: NSRect { pictureFrame }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: pictureFrame, xRadius: 7, yRadius: 7).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = pictureFrame
        let shape = NSBezierPath(roundedRect: frame, xRadius: 7, yRadius: 7)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        switch style {
        case .light: Self.drawWindow(in: frame, isDark: false)
        case .dark: Self.drawWindow(in: frame, isDark: true)
        case .system:
            Self.drawWindow(in: frame, isDark: false)
            NSRect(x: frame.midX, y: frame.minY, width: frame.width / 2, height: frame.height)
                .clip()
            Self.drawWindow(in: frame, isDark: true)
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        shape.stroke()
        if state == .on {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(
                roundedRect: frame.insetBy(dx: -2.5, dy: -2.5), xRadius: 9.5, yRadius: 9.5)
            ring.lineWidth = 3
            ring.stroke()
        }
        let words = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: state == .on ? .semibold : .regular),
                .foregroundColor: NSColor.labelColor,
            ])
        let size = words.size()
        words.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: frame.maxY + 5))
    }

    /// A song's window on a desktop: a sidebar, and three lines of tab.
    private static func drawWindow(in frame: NSRect, isDark: Bool) {
        func grey(_ white: CGFloat) -> NSColor { NSColor(white: white, alpha: 1) }
        (isDark
            ? NSColor(srgbRed: 0.10, green: 0.16, blue: 0.30, alpha: 1)
            : NSColor(srgbRed: 0.56, green: 0.76, blue: 0.97, alpha: 1)).setFill()
        frame.fill()
        let window = NSRect(
            x: frame.minX + 10, y: frame.minY + 9, width: frame.width, height: frame.height)
        grey(isDark ? 0.16 : 1).setFill()
        NSBezierPath(roundedRect: window, xRadius: 4, yRadius: 4).fill()
        grey(isDark ? 0.24 : 0.90).setFill()
        NSRect(x: window.minX, y: window.minY + 4, width: 18, height: window.height).fill()
        NSBezierPath(
            roundedRect: NSRect(x: window.minX, y: window.minY, width: 18, height: 12), xRadius: 4,
            yRadius: 4
        ).fill()
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(
                ovalIn: NSRect(
                    x: window.minX + 3 + CGFloat(index) * 4.5, y: window.minY + 3, width: 3,
                    height: 3)
            ).fill()
        }
        grey(isDark ? 0.60 : 0.45).setFill()
        for line in 0..<4 {
            NSRect(
                x: window.minX + 23, y: window.minY + 9 + CGFloat(line) * 7, width: 33, height: 1.2
            ).fill()
        }
    }
}
