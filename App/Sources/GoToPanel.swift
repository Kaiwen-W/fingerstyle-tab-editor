import AppKit
import TabKit

/// The Go to box (⌘F, option 2 from the S3.1 mockups): a panel floating over the top of the
/// page, which dims behind it. A large field, the kinds All · Bar ⌘B · Section ⌘S · Lyric ⌘L,
/// and results grouped as Bars, Sections and Lyrics. ↑/↓ choose, Return goes, Esc or a click outside
/// closes. ⌘F reopens it with the last search selected.
final class GoToPanel: NSView, NSTextFieldDelegate {
    let field = NSTextField()
    let kindControl = NSSegmentedControl()
    let messageLabel = NSTextField(wrappingLabelWithString: "")
    let results = GoToResultsView()
    private let footer = NSTextField(labelWithString: "")
    private let box = GoToBoxView()

    private(set) var isOpen = false
    private(set) var kind = GoTo.Kind.all
    private(set) var outcome = GoTo.Outcome(results: [])
    /// The highlighted result.
    var chosen: Int {
        get { results.chosen }
        set { results.chosen = newValue }
    }

    var search: GoTo?
    var onGo: ((GoTo.Result) -> Void)?
    var onClose: (() -> Void)?

    static let kinds: [GoTo.Kind] = [.all, .bars, .sections, .lyrics]

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 18)
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        for (index, title) in ["All", "Bar  ⌘B", "Section  ⌘S", "Lyric  ⌘L"].enumerated() {
            kindControl.segmentCount = 4
            kindControl.setLabel(title, forSegment: index)
        }
        kindControl.trackingMode = .selectOne
        kindControl.selectedSegment = 0
        kindControl.controlSize = .small
        kindControl.target = self
        kindControl.action = #selector(kindClicked)
        messageLabel.font = .systemFont(ofSize: 13)
        footer.font = .systemFont(ofSize: 11.5)
        footer.textColor = .secondaryLabelColor
        footer.stringValue =
            "↑ ↓ choose · Return go · Esc close      ⌘B ⌘S ⌘L narrow · same key again for All"
        footer.lineBreakMode = .byTruncatingTail
        results.onPick = { [weak self] index in
            self?.chosen = index
            self?.go()
        }
        addSubview(box)
        for view in [field, kindControl, messageLabel, results, footer] as [NSView] {
            box.addSubview(view)
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    // MARK: Opening and closing

    /// Shows the box with the last search selected, searching everything.
    func open() {
        if !isOpen {
            kind = .all
            kindControl.selectedSegment = 0
        }
        isOpen = true
        isHidden = false
        refresh()
        needsLayout = true
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        isHidden = true
        onClose?()
    }

    private func go() {
        guard outcome.results.indices.contains(chosen) else { return }
        let result = outcome.results[chosen]
        close()
        onGo?(result)
    }

    /// ⌘B, ⌘S and ⌘L narrow the search; the same key again goes back to All.
    func narrow(to wanted: GoTo.Kind) {
        kind = kind == wanted ? .all : wanted
        kindControl.selectedSegment = Self.kinds.firstIndex(of: kind) ?? 0
        refresh()
    }

    @objc private func kindClicked(_ sender: NSSegmentedControl) {
        let picked = Self.kinds[max(0, sender.selectedSegment)]
        kind = picked
        refresh()
        window?.makeFirstResponder(field)
        field.currentEditor()?.moveToEndOfDocument(nil)
    }

    private func refresh() {
        outcome = search?.search(field.stringValue, in: kind) ?? GoTo.Outcome(results: [])
        results.items = outcome.results
        results.chosen = 0
        messageLabel.stringValue = outcome.message?.text ?? ""
        messageLabel.isHidden = outcome.message == nil
        let problem = outcome.message?.isProblem == true
        messageLabel.textColor = problem ? .systemOrange : .secondaryLabelColor
        field.placeholderString =
            switch kind {
            case .all: "Bar number, section name or lyrics"
            case .bars: "Bar number"
            case .sections: "Section name, such as verse or chorus"
            case .lyrics: "Words from the lyrics"
            }
        needsLayout = true
    }

    // MARK: Keys and clicks

    func controlTextDidChange(_ notification: Notification) {
        refresh()
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            chosen = max(0, chosen - 1)
        case #selector(NSResponder.moveDown(_:)):
            chosen = min(max(0, outcome.results.count - 1), chosen + 1)
        case #selector(NSResponder.insertNewline(_:)):
            go()
        case #selector(NSResponder.cancelOperation(_:)):
            close()
        default:
            return false
        }
        return true
    }

    /// Inside the box ⌘B, ⌘S and ⌘L narrow (they don't save, select or loop here), ⌘F selects
    /// the search, and the usual editing keys work on the field.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isOpen, let key = KeyStroke(event: event), key.modifiers == [.command],
            case .character(let character) = key.key
        else { return super.performKeyEquivalent(with: event) }
        let editor = field.currentEditor()
        switch character {
        case "b": narrow(to: .bars)
        case "s": narrow(to: .sections)
        case "l": narrow(to: .lyrics)
        case "f", "a": editor?.selectAll(nil)
        case "c": editor?.copy(nil)
        case "x": editor?.cut(nil)
        case "v": editor?.paste(nil)
        case "z": editor?.undoManager?.undo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// A click on the dimmed page closes the box.
    override func mouseDown(with event: NSEvent) {
        close()
    }

    // MARK: Drawing and layout

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let scrim =
            dark
            ? NSColor.black.withAlphaComponent(0.4)
            : NSColor(srgbRed: 24 / 255, green: 26 / 255, blue: 34 / 255, alpha: 0.26)
        scrim.setFill()
        dirtyRect.intersection(bounds).fill(using: .sourceOver)
    }

    override func layout() {
        super.layout()
        let width = min(540, bounds.width - 32)
        let inner = width - 28
        field.frame = CGRect(x: 14, y: 12, width: inner, height: 30)
        kindControl.sizeToFit()
        kindControl.frame.origin = CGPoint(x: 14, y: field.frame.maxY + 8)
        var y = kindControl.frame.maxY + 10
        let separatorY = y
        if !messageLabel.isHidden {
            messageLabel.preferredMaxLayoutWidth = inner - 0
            let height = messageLabel.sizeThatFits(NSSize(width: inner, height: 200)).height
            messageLabel.frame = CGRect(x: 14, y: y + 10, width: inner, height: height)
            y = messageLabel.frame.maxY + 10
        }
        let listHeight = min(results.contentHeight, 236)
        results.frame = CGRect(x: 4, y: y, width: width - 8, height: listHeight)
        y += listHeight
        footer.sizeToFit()
        footer.frame = CGRect(x: 12, y: y + 7, width: width - 24, height: footer.frame.height)
        y = footer.frame.maxY + 7
        box.lines = [separatorY, footer.frame.minY - 6]
        box.frame = CGRect(x: (bounds.width - width) / 2, y: 30, width: width, height: y)
    }
}

/// The panel itself: rounded, with a border and thin dividing lines. Clicks inside it stay in it.
final class GoToBoxView: NSView {
    /// Heights of the dividing lines.
    var lines: [CGFloat] = [] {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        NSColor.windowBackgroundColor.setFill()
        outline.fill()
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        NSColor.separatorColor.setFill()
        for y in lines {
            NSRect(x: 0, y: y, width: bounds.width, height: 1).fill(using: .sourceOver)
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        outline.stroke()
    }

    override func mouseDown(with event: NSEvent) {}
}

/// The results, grouped under small headings, each with its bar number on the right.
final class GoToResultsView: NSView {
    var items: [GoTo.Result] = [] {
        didSet { needsDisplay = true }
    }
    var chosen = 0 {
        didSet { needsDisplay = true }
    }
    var onPick: ((Int) -> Void)?

    private static let rowHeight: CGFloat = 28
    private static let headingHeight: CGFloat = 22

    override var isFlipped: Bool { true }

    /// Each row's place: a heading before the first of each kind.
    private var rows: [(heading: String?, item: Int, y: CGFloat)] {
        var y: CGFloat = items.isEmpty ? 0 : 4
        var rows: [(heading: String?, item: Int, y: CGFloat)] = []
        var last: GoTo.Result.Kind?
        for (index, item) in items.enumerated() {
            var heading: String?
            if item.kind != last {
                heading =
                    switch item.kind {
                    case .bar: "BARS"
                    case .section: "SECTIONS"
                    case .lyric: "LYRICS"
                    }
                y += Self.headingHeight
                last = item.kind
            }
            rows.append((heading, index, y))
            y += Self.rowHeight
        }
        return rows
    }

    var contentHeight: CGFloat {
        (rows.last.map { $0.y + Self.rowHeight } ?? 0) + (items.isEmpty ? 0 : 4)
    }

    override func draw(_ dirtyRect: NSRect) {
        let small = NSFont.systemFont(ofSize: 11)
        let regular = NSFont.systemFont(ofSize: 13)
        let detailFont = NSFont.systemFont(ofSize: 12)
        for row in rows {
            if let heading = row.heading {
                (heading as NSString).draw(
                    at: CGPoint(x: 10, y: row.y - Self.headingHeight + 7),
                    withAttributes: [
                        .font: small, .foregroundColor: NSColor.secondaryLabelColor, .kern: 0.6,
                    ])
            }
            let item = items[row.item]
            let rect = CGRect(x: 0, y: row.y, width: bounds.width, height: Self.rowHeight)
            let isChosen = row.item == chosen
            if isChosen {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            }
            let ink: NSColor = isChosen ? .alternateSelectedControlTextColor : .labelColor
            let soft: NSColor =
                isChosen
                ? .alternateSelectedControlTextColor.withAlphaComponent(0.85) : .secondaryLabelColor
            let right = "Bar \(item.bar)" as NSString
            let rightAttributes: [NSAttributedString.Key: Any] = [
                .font: detailFont.monospacedDigit, .foregroundColor: soft,
            ]
            let rightWidth = right.size(withAttributes: rightAttributes).width
            right.draw(
                at: CGPoint(x: rect.maxX - 10 - rightWidth, y: rect.minY + 6),
                withAttributes: rightAttributes)
            let title = NSMutableAttributedString(
                string: item.title, attributes: [.font: regular, .foregroundColor: ink])
            if let detail = item.detail {
                title.append(
                    NSAttributedString(
                        string: "   " + detail,
                        attributes: [.font: detailFont, .foregroundColor: soft]))
            }
            title.draw(
                with: CGRect(
                    x: 10, y: rect.minY + 5, width: rect.width - 30 - rightWidth, height: 18),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let row = rows.first(where: { point.y >= $0.y && point.y < $0.y + Self.rowHeight }) {
            onPick?(row.item)
        }
    }
}

extension NSFont {
    fileprivate var monospacedDigit: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: pointSize, weight: .regular)
    }
}
