import AppKit

/// Where a question about the song is typed (S9.6): one line that grows with the text. While it
/// has the keyboard, no key does anything to the song.
final class QuestionBox: NSView, NSTextViewDelegate {
    private static let mostHeight: CGFloat = 120
    private static let inset = NSSize(width: 5, height: 6)

    /// Tells when it gets or loses the keyboard, for the outline.
    private final class TextView: NSTextView {
        var onFocus: (() -> Void)?

        override func becomeFirstResponder() -> Bool {
            defer { onFocus?() }
            return super.becomeFirstResponder()
        }

        override func resignFirstResponder() -> Bool {
            defer { onFocus?() }
            return super.resignFirstResponder()
        }
    }

    let textView: NSTextView
    let scrollView = NSScrollView()
    private let placeholder = NSTextField(labelWithString: "Ask about this song")
    /// ⌘Z in the box takes back typing, not the song's last edit.
    private let typing = UndoManager()

    var onSend: (() -> Void)?
    var onLeave: (() -> Void)?
    /// It may need another height.
    var onChange: (() -> Void)?

    init() {
        let textView = TextView(usingTextLayoutManager: false)
        self.textView = textView
        super.init(frame: .zero)
        textView.onFocus = { [weak self] in
            // The window changes its first responder just after this.
            Task { @MainActor in self?.needsDisplay = true }
        }
        textView.isRichText = false
        textView.font = .systemFont(ofSize: 13)
        textView.textColor = .labelColor
        textView.drawsBackground = false
        textView.textContainerInset = Self.inset
        textView.allowsUndo = true
        textView.delegate = self
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.setAccessibilityLabel("Ask about this song")
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        placeholder.font = textView.font
        placeholder.textColor = .tertiaryLabelColor
        placeholder.setAccessibilityElement(false)
        addSubview(placeholder)
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    var hasKeyboard: Bool { window?.firstResponder === textView }

    /// Puts `text` in it, as if it were empty before.
    func start(with text: String) {
        textView.string = text
        textView.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        typing.removeAllActions()
        changed()
    }

    // MARK: Size and look

    func neededHeight(width: CGFloat) -> CGFloat {
        guard let container = textView.textContainer, let layout = textView.layoutManager,
            width > 0
        else { return 30 }
        if textView.frame.width != width {
            textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
        }
        layout.ensureLayout(for: container)
        let text = max(layout.usedRect(for: container).height, 16)
        return min(Self.mostHeight, (text + Self.inset.height * 2).rounded(.up))
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        placeholder.sizeToFit()
        placeholder.frame.origin = CGPoint(x: Self.inset.width + 3, y: Self.inset.height)
        placeholder.isHidden = !textView.string.isEmpty
    }

    override func draw(_ dirtyRect: NSRect) {
        let isFocused = hasKeyboard
        let outline = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSColor.textBackgroundColor.setFill()
        outline.fill()
        outline.lineWidth = isFocused ? 2 : 1
        (isFocused ? NSColor.keyboardFocusIndicatorColor : .separatorColor).setStroke()
        outline.stroke()
    }

    // MARK: Typing

    func undoManager(for view: NSTextView) -> UndoManager? { typing }

    func textDidChange(_ notification: Notification) { changed() }

    private func changed() {
        needsLayout = true
        onChange?()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(insertNewline(_:)): onSend?()
        case #selector(cancelOperation(_:)), #selector(NSTextView.complete(_:)): onLeave?()
        case #selector(insertTab(_:)), #selector(insertBacktab(_:)): break  // a tab is no letter
        default: return false  // ⌥Return starts a new line
        }
        return true
    }

    /// The Edit menu's keys, which would otherwise act on the tab.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard hasKeyboard, let key = KeyStroke(event: event) else {
            return super.performKeyEquivalent(with: event)
        }
        switch (key.key, key.modifiers) {
        case (.character("z"), [.command]):
            textView.breakUndoCoalescing()
            if typing.canUndo { typing.undo() }
        case (.character("z"), [.shift, .command]): if typing.canRedo { typing.redo() }
        case (.character("a"), [.command]): textView.selectAll(nil)
        case (.character("c"), [.command]): textView.copy(nil)
        case (.character("x"), [.command]): textView.cut(nil)
        case (.character("v"), [.command]): textView.paste(nil)
        case (.character("b"), [.command]): break  // Select Bar
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
