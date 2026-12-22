import AppKit

/// Melody | Thumb at the left end of the status bar (S3.6): the voice being written is filled in
/// with the accent colour, or grey in a background window, like the cursor. A standard segmented
/// control, except for how it is drawn.
final class VoiceSwitch: NSSegmentedControl {
    override class var cellClass: AnyClass? {
        get { VoiceSwitchCell.self }
        set {}
    }

    var isActive = true {
        didSet { if isActive != oldValue { needsDisplay = true } }
    }

    init() {
        super.init(frame: .zero)
        segmentCount = 2
        trackingMode = .selectOne
        controlSize = .small
        font = .systemFont(ofSize: 11.5)
        for (segment, name) in ["Melody", "Thumb"].enumerated() {
            setLabel(name, forSegment: segment)
            setWidth(58, forSegment: segment)
        }
        selectedSegment = 0
        refusesFirstResponder = true  // the tab keeps the keyboard
        setAccessibilityLabel("Voice")
        toolTip = "The voice you are writing (Tab switches)"
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 20) }
}

private final class VoiceSwitchCell: NSSegmentedCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        let isActive = (controlView as? VoiceSwitch)?.isActive ?? true
        let outline = NSBezierPath(
            roundedRect: cellFrame.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        NSColor.controlBackgroundColor.setFill()
        outline.fill()
        NSColor.separatorColor.setStroke()
        outline.stroke()
        let width = cellFrame.width / CGFloat(max(1, segmentCount))
        for segment in 0..<segmentCount {
            let part = NSRect(
                x: cellFrame.minX + CGFloat(segment) * width, y: cellFrame.minY, width: width,
                height: cellFrame.height)
            let isOn = segment == selectedSegment
            if isOn {
                (isActive ? NSColor.controlAccentColor : .quaternaryLabelColor).setFill()
                NSBezierPath(roundedRect: part.insetBy(dx: 2, dy: 2), xRadius: 3.5, yRadius: 3.5)
                    .fill()
            }
            let words = NSAttributedString(
                string: label(forSegment: segment) ?? "",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: isOn ? .semibold : .regular),
                    .foregroundColor: isOn && isActive
                        ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor,
                ])
            let size = words.size()
            words.draw(at: NSPoint(x: part.midX - size.width / 2, y: part.midY - size.height / 2))
        }
    }
}
