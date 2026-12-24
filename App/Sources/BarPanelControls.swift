import AppKit

/// What the bar panel's controls share: they can have the keyboard (whatever the Mac's "keyboard
/// navigation" setting says), and Return or Esc in them goes back to the tab.
@MainActor
protocol BarPanelControl: NSView {
    var onFocus: ((Bool) -> Void)? { get set }
    var onLeave: (() -> Void)? { get set }
    /// A digit typed while the control has the keyboard.
    var onDigit: ((Int) -> Void)? { get set }
}

extension BarPanelControl {
    /// Returns false for keys the control should handle itself (Space, Tab…).
    fileprivate func handle(_ event: NSEvent) -> Bool {
        guard let key = KeyStroke(event: event), key.modifiers.isEmpty else { return false }
        switch key.key {
        case .returnKey, .escape:
            onLeave?()
        case .character(let digit) where digit.isASCII && digit.isWholeNumber:
            guard let onDigit else { return false }
            onDigit(digit.wholeNumberValue ?? 0)
        default: return false
        }
        return true
    }
}

class BarPanelButton: NSButton, BarPanelControl {
    var onFocus: ((Bool) -> Void)?
    var onLeave: (() -> Void)?
    var onDigit: ((Int) -> Void)?

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        defer { onFocus?(true) }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { onFocus?(false) }
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard !handle(event) else { return }
        switch event.specialKey {
        case .leftArrow?, .upArrow?: window?.selectPreviousKeyView(nil)
        case .rightArrow?, .downArrow?: window?.selectNextKeyView(nil)
        default: super.keyDown(with: event)
        }
    }
}

final class BarPanelPopUp: NSPopUpButton, BarPanelControl {
    var onFocus: ((Bool) -> Void)?
    var onLeave: (() -> Void)?
    var onDigit: ((Int) -> Void)?

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        defer { onFocus?(true) }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { onFocus?(false) }
        return super.resignFirstResponder()
    }

    /// Space, ↑ and ↓ open the list, where typing a name finds it.
    override func keyDown(with event: NSEvent) {
        if !handle(event) { super.keyDown(with: event) }
    }
}

/// One setting: its name and key on top, its controls below; tinted while it has the keyboard.
final class BarPanelRow: NSView {
    var isFocused = false {
        didSet { if isFocused != oldValue { needsDisplay = true } }
    }

    init(_ title: String, keys: String, _ content: [NSView]) {
        super.init(frame: .zero)
        let name = Self.small(title)
        let key = Self.small(keys)
        key.alignment = .right
        let stack = NSStackView(views: content)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        for view in [name, key, stack] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            name.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            key.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
            key.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 5),
            stack.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
        ])
    }

    required init?(coder: NSCoder) { nil }

    static func small(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }

    static func line(_ views: [NSView], spacing: CGFloat = 6) -> NSStackView {
        let line = NSStackView(views: views)
        line.orientation = .horizontal
        line.alignment = .firstBaseline
        line.spacing = spacing
        return line
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isFocused else { return }
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
        box.fill()
        NSColor.controlAccentColor.setStroke()
        box.stroke()
    }
}

/// The panel's background: the window's colour, with lines where it meets the toolbar and tab.
final class BarPanelBackground: NSView {
    /// Offered ⌘ keys while something in the panel has the keyboard.
    var onKey: ((KeyStroke) -> Bool)?

    override var isOpaque: Bool { true }

    override func layout() {
        super.layout()
        needsDisplay = true  // the toolbar's height may have changed
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
        NSColor.separatorColor.setFill()
        NSRect(
            x: bounds.minX, y: bounds.maxY - safeAreaInsets.top, width: bounds.width, height: 1
        ).fill(using: .sourceOver)
        NSRect(x: bounds.minX, y: bounds.minY, width: 1, height: bounds.height)
            .fill(using: .sourceOver)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if hasKeyboard, let key = KeyStroke(event: event), onKey?(key) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    private var hasKeyboard: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        // While typing, the keyboard belongs to a text view inside the field.
        return responder.isDescendant(of: self)
    }
}

/// Content that starts at the top when it scrolls.
final class TopDownStackView: NSStackView {
    override var isFlipped: Bool { true }
}
