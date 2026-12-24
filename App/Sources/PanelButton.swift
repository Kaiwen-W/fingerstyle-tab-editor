import AppKit

/// How much the panel can show at its width: as it narrows the keys go first, then all text, as
/// soon as the longest name no longer fits.
enum PanelDetail {
    case namesAndKeys, names, symbols

    init(width: CGFloat) {
        self = width < 180 ? .symbols : width < 205 ? .names : .namesAndKeys
    }
}

/// A row in the panel: a symbol, a name and a key, filled in while it is on. With no room for
/// text it is the symbol alone, and the name and key show when the pointer rests on it. Without
/// a symbol it is a small choice, such as a bend size. The keyboard stays on the tab.
final class PanelButton: NSButton {
    static let height: CGFloat = 21

    var symbol: PanelSymbol? {
        didSet { needsDisplay = true }
    }
    private let name: String
    private let keyLabel: String
    var detail = PanelDetail.namesAndKeys {
        didSet { if detail != oldValue { needsDisplay = true } }
    }
    /// False in a background window: what is on is filled with grey, like the cursor.
    var isActive = true {
        didSet { if isActive != oldValue { needsDisplay = true } }
    }
    /// A line of a list: its name at the left, no outline, no symbol.
    var isListItem = false
    private var isPointedAt = false {
        didSet { if isPointedAt != oldValue { needsDisplay = true } }
    }
    private let onPress: () -> Void

    init(
        _ name: String, key: String = "", symbol: PanelSymbol? = nil, label: String? = nil,
        onPress: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.name = name
        self.keyLabel = key
        self.onPress = onPress
        super.init(frame: .zero)
        title = name
        isBordered = false
        setButtonType(.pushOnPushOff)
        refusesFirstResponder = true
        target = self
        action = #selector(pressed)
        let label = label ?? name
        toolTip = key.isEmpty ? label : "\(label) (\(key))"
        setAccessibilityLabel(key.isEmpty ? label : "\(label), key \(key)")
    }

    required init?(coder: NSCoder) { nil }

    @objc private func pressed() { onPress() }

    /// The words drawn at this width.
    var shownWords: [String] {
        guard symbol != nil else { return [name] }
        return switch detail {
        case .namesAndKeys: [name, keyLabel]
        case .names: [name]
        case .symbols: []
        }
    }

    /// The width the row needs for its words to be drawn in full.
    var neededWidth: CGFloat {
        let sizes: [CGFloat] = symbol == nil ? [11] : [12, 11.5]
        let words = zip(shownWords, sizes).reduce(0) {
            $0 + Self.text($1.0, size: $1.1, color: .labelColor).size().width + 6
        }
        return shownWords.isEmpty || symbol == nil ? words : 34 + words
    }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }

    override func draw(_ dirtyRect: NSRect) {
        let isOn = state == .on
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        if isOn {
            (isActive ? NSColor.controlAccentColor : .quaternaryLabelColor).setFill()
            box.fill()
        } else if isHighlighted || isPointedAt {
            NSColor.quaternaryLabelColor.setFill()
            box.fill()
        }
        if symbol == nil, !isOn, !isListItem {
            NSColor.separatorColor.setStroke()
            box.stroke()
        }
        let color =
            isOn && isActive ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
        let words = shownWords
        guard let symbol else {
            let text = Self.text(
                name, size: isListItem ? 12 : 11, color: isEnabled ? color : .tertiaryLabelColor)
            text.draw(
                at: NSPoint(
                    x: isListItem ? 8 : bounds.midX - text.size().width / 2,
                    y: bounds.midY - text.size().height / 2))
            return
        }
        let y = bounds.midY - PanelSymbol.size.height / 2
        guard !words.isEmpty else {
            symbol.draw(
                at: CGPoint(x: bounds.midX - PanelSymbol.size.width / 2, y: y), color: color)
            return
        }
        symbol.draw(at: CGPoint(x: 6, y: y), color: color)
        var right = bounds.maxX - 6
        if words.count > 1 {
            let key = Self.text(
                keyLabel, size: 11.5, color: isOn && isActive ? color : .secondaryLabelColor)
            let size = key.size()
            key.draw(at: NSPoint(x: right - size.width, y: bounds.midY - size.height / 2))
            right -= size.width + 6
        }
        let text = Self.text(name, size: 12, color: color)
        let height = text.size().height
        text.draw(
            with: NSRect(
                x: 34, y: bounds.midY - height / 2, width: max(0, right - 34), height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private static func text(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: size), .foregroundColor: color,
                .paragraphStyle: style,
            ])
    }
}

/// A scrolling list whose rows are placed by hand for each width, from the top down.
final class PanelListView: NSScrollView {
    private final class Page: NSView {
        override var isFlipped: Bool { true }
    }

    private let page = Page()
    /// Places the rows for a width and returns the height they take.
    var place: ((CGFloat) -> CGFloat)?

    init() {
        super.init(frame: .zero)
        documentView = page
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        automaticallyAdjustsContentInsets = false
    }

    required init?(coder: NSCoder) { nil }

    func add(_ views: [NSView]) { views.forEach(page.addSubview) }

    func placeRows() {
        let width = contentView.bounds.width
        let height = place?(width) ?? 0
        page.frame = NSRect(x: 0, y: 0, width: width, height: max(height, 1))
    }
}
