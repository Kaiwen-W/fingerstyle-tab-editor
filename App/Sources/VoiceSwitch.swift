import AppKit

/// A small switch such as Melody | Thumb at the left end of the status bar (S3.6): the choice made
/// is filled in with the accent colour, or grey in a background window, like the cursor. A
/// standard segmented control, except for how it is drawn.
final class VoiceSwitch: NSSegmentedControl {
    override class var cellClass: AnyClass? {
        get { VoiceSwitchCell.self }
        set {}
    }

    var isActive = true {
        didSet { if isActive != oldValue { needsDisplay = true } }
    }

    /// The toolbar draws a capsule around it, so it has no outline of its own there.
    var isInToolbar = false

    convenience init() {
        self.init(
            ["Melody", "Thumb"], segmentWidth: 58, label: "Voice",
            toolTip: "The voice you are writing (Tab switches)")
    }

    init(_ names: [String], segmentWidth: CGFloat, label: String, toolTip: String) {
        super.init(frame: .zero)
        segmentCount = names.count
        trackingMode = .selectOne
        controlSize = .small
        font = .systemFont(ofSize: 11.5)
        for (segment, name) in names.enumerated() {
            setLabel(name, forSegment: segment)
            setWidth(segmentWidth, forSegment: segment)
        }
        selectedSegment = 0
        refusesFirstResponder = true  // the tab keeps the keyboard
        setAccessibilityLabel(label)
        self.toolTip = toolTip
        naturalWidth = CGFloat(names.count) * (segmentWidth + 2)
    }

    required init?(coder: NSCoder) { nil }

    private var naturalWidth: CGFloat = 0

    /// Shares `room` out, up to `widest` for each choice, and returns the width it takes. The
    /// choices are as wide as they are drawn, so clicks land on the right one.
    func fit(room: CGFloat, widest: CGFloat) -> CGFloat {
        let each = min(widest, (room / CGFloat(segmentCount)).rounded(.down) - 2)
        if width(forSegment: 0) != each {
            for segment in 0..<segmentCount { setWidth(each, forSegment: segment) }
            naturalWidth = CGFloat(segmentCount) * (each + 2)
            invalidateIntrinsicContentSize()
        }
        return naturalWidth
    }

    override var intrinsicContentSize: NSSize { NSSize(width: naturalWidth, height: 20) }
}

private final class VoiceSwitchCell: NSSegmentedCell {
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        let isActive = (controlView as? VoiceSwitch)?.isActive ?? true
        let outline = NSBezierPath(
            roundedRect: cellFrame.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        let isInToolbar = (controlView as? VoiceSwitch)?.isInToolbar ?? false
        if !isInToolbar {
            NSColor.controlBackgroundColor.setFill()
            outline.fill()
            NSColor.separatorColor.setStroke()
            outline.stroke()
        }
        let width = cellFrame.width / CGFloat(max(1, segmentCount))
        for segment in 0..<segmentCount {
            let part = NSRect(
                x: cellFrame.minX + CGFloat(segment) * width, y: cellFrame.minY, width: width,
                height: cellFrame.height)
            let isOn = segment == selectedSegment
            if isOn {
                (isActive ? NSColor.controlAccentColor : .quaternaryLabelColor).setFill()
                let choice = isInToolbar ? part.insetBy(dx: 4, dy: 0) : part.insetBy(dx: 2, dy: 2)
                let radius = isInToolbar ? choice.height / 2 : 3.5
                NSBezierPath(roundedRect: choice, xRadius: radius, yRadius: radius).fill()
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
