import AppKit
import TabRender

/// What the marks in a proposed change mean (Settings › AI, design A): each on a small piece of
/// tab with its name and a short explanation, in two columns of three.
final class MarksKeyView: NSView {
    static let size = NSSize(width: 720, height: 244)
    private static let scale: CGFloat = 0.9
    private static let firstRow: CGFloat = 40
    private static let rowHeight: CGFloat = 68
    private static let columnWidth: CGFloat = 372
    private static let textLeft: CGFloat = 142
    private static let textWidth: CGFloat = 206

    /// The heading, then a name and an explanation for each mark.
    private(set) var labels: [NSTextField] = []
    private let line = NSBox()

    init() {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        line.boxType = .separator
        line.frame = NSRect(x: 0, y: 0, width: Self.size.width, height: 1)
        addSubview(line)
        add("Marks in a Proposed Change", .systemFont(ofSize: 13, weight: .semibold), .labelColor)
            .setFrameOrigin(NSPoint(x: -2, y: 17))  // a label's text begins 2 points in
        for (index, key) in ChangeMarks.Key.allCases.enumerated() {
            let corner = Self.corner(index)
            let name = add(key.words, .systemFont(ofSize: 13, weight: .semibold), .labelColor)
            let words = add(key.explanation, .systemFont(ofSize: 11.5), .secondaryLabelColor)
            // In the middle beside the strings.
            let top = corner.y + 33 - (name.frame.height + words.frame.height) / 2
            name.setFrameOrigin(NSPoint(x: corner.x + Self.textLeft, y: top.rounded()))
            words.setFrameOrigin(NSPoint(x: corner.x + Self.textLeft, y: name.frame.maxY))
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.size }

    /// Down the first column, then the second.
    private static func corner(_ index: Int) -> CGPoint {
        CGPoint(
            x: CGFloat(index / 3) * columnWidth, y: firstRow + CGFloat(index % 3) * rowHeight)
    }

    private func add(_ words: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: words)
        label.font = font
        label.textColor = color
        label.isSelectable = false
        label.frame.size =
            label.cell?.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: Self.textWidth, height: 1000)) ?? .zero
        label.frame.size.width = Self.textWidth
        labels.append(label)
        addSubview(label)
        return label
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for (index, key) in ChangeMarks.Key.allCases.enumerated() {
            let corner = Self.corner(index)
            context.saveGState()
            context.translateBy(x: corner.x, y: corner.y)
            context.scaleBy(x: Self.scale, y: Self.scale)
            TabDrawing.draw(
                ChangeExample(key), in: context, colors: ScoreView.colors(for: effectiveAppearance),
                markColors: .shown(in: effectiveAppearance, background: .windowBackgroundColor))
            context.restoreGState()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

extension ChangeMarks.Key {
    fileprivate var explanation: String {
        switch self {
        case .rang: "How long the note already rings in your song."
        case .rings: "How much longer it would ring."
        case .lost: "The part of the note that would go."
        case .changed: "Something here is different, such as the fret."
        case .added: "A note, hit or bar that isn’t in your song yet."
        case .removed: "A note, hit or bar that would go."
        }
    }
}
