import AppKit
import TabKit
import TabRender

/// One of the Feel row's three (S8.2, B): it shows the sign, and its name when pointed at.
final class FeelButton: BarPanelButton {
    static let size = NSSize(width: 60, height: 26)
    private let feel: Feel

    init(_ feel: Feel) {
        self.feel = feel
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        setButtonType(.pushOnPushOff)
        isBordered = false
        title = ""
        image = NSImage(size: FeelSign.size, flipped: true) { _ in
            if let context = NSGraphicsContext.current?.cgContext {
                FeelSign.draw(feel, at: .zero, color: NSColor.black.cgColor, in: context)
            }
            return true
        }
        image?.isTemplate = true
        toolTip = feel.title
        setAccessibilityLabel(feel.title)
        widthAnchor.constraint(equalToConstant: Self.size.width).isActive = true
        heightAnchor.constraint(equalToConstant: Self.size.height).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let isOn = state == .on
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        (isOn
            ? NSColor.controlAccentColor
            : isHighlighted ? .tertiaryLabelColor : .quaternaryLabelColor)
            .setFill()
        box.fill()
        let color = isOn ? NSColor.alternateSelectedControlTextColor : .labelColor
        FeelSign.draw(
            feel,
            at: CGPoint(
                x: bounds.midX - FeelSign.size.width / 2,
                y: bounds.midY - FeelSign.size.height / 2),
            color: color.cgColor, in: context)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}
