import AppKit
import TabKit

/// A question in the chat with what came of it (S9.6, A): the question in a bubble on the right
/// with its bars under it, then the answer as plain text over the whole width.
final class AskExchangeView: NSView {
    /// There is one of each in the chat, at its last question.
    struct Buttons {
        let stop, tryAgain, settings: NSButton
    }

    private static let widestBubble: CGFloat = 262

    private(set) var exchange: AssistantSession.Exchange
    private let bubble = Backdrop(radius: 13) { .ask(light: 0xE0EFFF, dark: 0x1D3B60) }
    private let question: NSTextField
    private let place: NSTextField
    private var rows: [NSView] = []
    /// What it says, from top to bottom.
    private(set) var texts: [String] = []
    /// Its edit is in the tab's place now.
    private(set) var isShown: Bool
    private let onLook: () -> Void
    private var card: EditCard?
    /// "Look again", unless its edit is shown now.
    var lookButton: NSButton? { card?.lookButton }

    init(
        _ exchange: AssistantSession.Exchange, buttons: Buttons, isShown: Bool,
        onLook: @escaping () -> Void
    ) {
        self.exchange = exchange
        self.isShown = isShown
        self.onLook = onLook
        question = Self.text(NSAttributedString(string: exchange.question), size: 13)
        place = NSTextField(labelWithString: "")
        super.init(frame: .zero)
        place.font = .systemFont(ofSize: 11)
        place.textColor = .tertiaryLabelColor
        for view in [bubble, question, place] { addSubview(view) }
        show(exchange, buttons: buttons, isShown: isShown)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    func show(_ exchange: AssistantSession.Exchange, buttons: Buttons, isShown: Bool) {
        self.exchange = exchange
        self.isShown = isShown
        card = nil
        place.stringValue = AskPanelViewController.name(of: exchange.place)
        for row in rows { row.removeFromSuperview() }
        switch exchange.state {
        case .thinking:
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.isIndeterminate = true
            spinner.startAnimation(nil)
            NSLayoutConstraint.activate([
                spinner.widthAnchor.constraint(equalToConstant: 16),
                spinner.heightAnchor.constraint(equalToConstant: 16),
            ])
            let words = NSTextField(labelWithString: "Thinking…")
            words.textColor = .secondaryLabelColor
            rows = [Self.line([spinner, words, buttons.stop])]
            texts = [words.stringValue]
        case .answered(let answer, let notes):
            rows =
                notes.map { NoteRow($0) }
                + (answer.isEmpty
                    ? [] : [Self.text(AskPanelViewController.formatted(answer), size: 13)])
            texts = notes + (answer.isEmpty ? [] : [answer])
            if let edit = exchange.edit {
                let card = EditCard(edit, isShown: isShown, onLook: onLook)
                self.card = card
                rows.append(card)
                texts += card.texts
            }
        case .problem(let problem):
            let isStopped = problem == .stopped
            rows = [
                IconRow(
                    problem.message, symbol: isStopped ? nil : "exclamationmark.triangle.fill",
                    size: 13, color: isStopped ? .secondaryLabelColor : .systemRed),
                Self.line(
                    [buttons.tryAgain] + (problem.isForSettings ? [buttons.settings] : [])),
            ]
            texts = [problem.message]
        }
        texts = [exchange.question, place.stringValue] + texts
        for row in rows { addSubview(row) }
    }

    /// Puts everything in its place at this width and returns the height it takes.
    func arrange(width: CGFloat) -> CGFloat {
        let most = min(Self.widestBubble, width) - 22
        let size = Self.size(of: question, width: most)
        bubble.frame = NSRect(
            x: width - size.width - 22, y: 0, width: size.width + 22, height: size.height + 12)
        question.frame = NSRect(origin: CGPoint(x: bubble.frame.minX + 11, y: 6), size: size)
        place.sizeToFit()
        place.frame.origin = CGPoint(x: width - place.frame.width, y: bubble.frame.maxY + 3)
        var y = place.frame.maxY + 8
        for row in rows {
            let height: CGFloat
            switch row {
            case let text as NSTextField: height = Self.size(of: text, width: width).height
            case let row as IconRow: height = row.arrange(width: width)
            case let card as EditCard: height = card.arrange(width: width)
            default: height = row.fittingSize.height
            }
            row.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height + 8
        }
        return y - 8
    }

    // MARK: Pieces

    /// Can be selected and copied, never clicked.
    fileprivate static func text(_ words: NSAttributedString, size: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: size)
        label.allowsEditingTextAttributes = true  // keeps its look while selected
        let whole = NSRange(location: 0, length: words.length)
        let styled = NSMutableAttributedString(attributedString: words)
        for (key, value) in [
            (NSAttributedString.Key.font, NSFont.systemFont(ofSize: size) as Any),
            (.foregroundColor, NSColor.labelColor as Any),
        ] {
            words.enumerateAttribute(key, in: whole) { found, range, _ in
                if found == nil { styled.addAttribute(key, value: value, range: range) }
            }
        }
        label.attributedStringValue = styled
        label.isSelectable = true
        return label
    }

    fileprivate static func size(of label: NSTextField, width: CGFloat) -> NSSize {
        let room = NSRect(x: 0, y: 0, width: width, height: 100_000)
        let size = label.cell?.cellSize(forBounds: room) ?? .zero
        return NSSize(width: min(width, size.width.rounded(.up)), height: size.height.rounded(.up))
    }

    private static func line(_ views: [NSView]) -> NSView {
        let line = NSStackView(views: views)
        line.spacing = 8
        line.alignment = .centerY
        return line
    }

    /// Words with a small symbol before them.
    fileprivate class IconRow: NSView {
        private let icon: NSImageView?
        private let label: NSTextField
        fileprivate var margin = NSSize.zero

        init(_ text: String, symbol: String?, size: CGFloat, color: NSColor) {
            icon = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
                .map { NSImageView(image: $0) }
            label = AskExchangeView.text(
                NSAttributedString(string: text, attributes: [.foregroundColor: color]),
                size: size)
            super.init(frame: .zero)
            icon?.contentTintColor = color
            icon?.symbolConfiguration = .init(pointSize: size - 1, weight: .regular)
            for view in [icon, label].compactMap({ $0 }) { addSubview(view) }
        }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        func arrange(width: CGFloat) -> CGFloat {
            let left = margin.width + (icon == nil ? 0 : 20)
            let size = AskExchangeView.size(of: label, width: width - left - margin.width)
            label.frame = NSRect(origin: CGPoint(x: left, y: margin.height), size: size)
            icon?.frame = NSRect(x: margin.width, y: margin.height, width: 16, height: 16)
            return size.height + margin.height * 2
        }
    }

    /// An edit the answer came with: what it changed, and what became of it (S9.7).
    private final class EditCard: NSView {
        private let backdrop = Backdrop(radius: 9) { .ask(light: 0xF2F2F5, dark: 0x2C2C2E) }
        private let summary: NSTextField
        private let state: IconRow
        let lookButton: NSButton?
        let texts: [String]
        private let onLook: () -> Void

        init(_ edit: AssistantSession.Edit, isShown: Bool, onLook: @escaping () -> Void) {
            self.onLook = onLook
            let (words, symbol): (String, String?) =
                switch edit.outcome {
                case .waiting:
                    (isShown ? "Shown beside this chat" : "Waits for Keep or Discard", nil)
                case .kept: ("Kept", "checkmark")
                case .discarded: ("Discarded", "xmark")
                case .replaced: ("Replaced by the next change", nil)
                }
            texts = [edit.summary, words]
            summary = AskExchangeView.text(
                NSAttributedString(
                    string: edit.summary,
                    attributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .semibold)]),
                size: 12.5)
            state = IconRow(words, symbol: symbol, size: 11.5, color: .secondaryLabelColor)
            lookButton = isShown ? nil : NSButton(title: "Look again", target: nil, action: nil)
            super.init(frame: .zero)
            for view in [backdrop, summary, state] { addSubview(view) }
            guard let lookButton else { return }
            lookButton.isBordered = false
            lookButton.attributedTitle = NSAttributedString(
                string: lookButton.title,
                attributes: [
                    .foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: 11.5),
                ])
            lookButton.setAccessibilityLabel("Look again: \(edit.summary)")
            lookButton.refusesFirstResponder = true
            lookButton.target = self
            lookButton.action = #selector(look)
            addSubview(lookButton)
        }

        @objc private func look() { onLook() }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        func arrange(width: CGFloat) -> CGFloat {
            let inner = width - 20
            let size = AskExchangeView.size(of: summary, width: inner)
            summary.frame = NSRect(x: 10, y: 8, width: inner, height: size.height)
            lookButton?.sizeToFit()
            let link = lookButton?.frame.size ?? .zero
            let room = inner - (lookButton == nil ? 0 : link.width + 8)
            let height = state.arrange(width: room)
            state.frame = NSRect(x: 10, y: summary.frame.maxY + 4, width: room, height: height)
            lookButton?.frame.origin = CGPoint(
                x: 10 + inner - link.width, y: state.frame.minY + ((15 - link.height) / 2).rounded()
            )
            backdrop.frame = NSRect(x: 0, y: 0, width: width, height: state.frame.maxY + 9)
            return backdrop.frame.height
        }
    }

    /// What the app itself has to say about an answer.
    private final class NoteRow: IconRow {
        private let backdrop = Backdrop(radius: 8) { .ask(light: 0xFFF6DD, dark: 0x3A3019) }

        init(_ text: String) {
            super.init(
                text, symbol: "exclamationmark.circle", size: 12,
                color: .ask(light: 0x6B4A00, dark: 0xF0D48A))
            margin = NSSize(width: 9, height: 6)
            addSubview(backdrop, positioned: .below, relativeTo: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func arrange(width: CGFloat) -> CGFloat {
            let height = super.arrange(width: width)
            backdrop.frame = NSRect(x: 0, y: 0, width: width, height: height)
            return height
        }
    }
}

/// A rounded patch of colour.
final class Backdrop: NSView {
    private let radius: CGFloat
    private let color: () -> NSColor

    init(radius: CGFloat, color: @escaping () -> NSColor) {
        self.radius = radius
        self.color = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        color().setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

extension NSColor {
    /// The colours of the design, as 0xRRGGBB.
    static func ask(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let value = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        }
    }
}

extension AssistantProblem {
    /// Put right in Settings › AI.
    fileprivate var isForSettings: Bool {
        switch self {
        case .keyRefused, .keyNotAllowed, .modelMissing, .notThisMac: true
        default: false
        }
    }
}
