import AppKit
import TabKit

/// Ask, in the panel down the right of the song window (S9.6, A): a chat about the song, the
/// newest at the bottom, with the box for the next question under it. Nothing is sent until Return.
final class AskPanelViewController: NSViewController {
    static let width: CGFloat = 340
    static let examples = [
        "Why is this chord progression used?", "What key is this in?",
        "How should I practise this bar?",
    ]

    let session: AssistantSession
    var questionBox: NSTextView { box.textView }
    /// Beside the panel's close button, which places it.
    let newChatButton = NSButton()
    let settingsButton = NSButton(title: "Open Settings…", target: nil, action: nil)
    let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    let tryAgainButton = NSButton(title: "Try Again", target: nil, action: nil)
    let placeLabel = NSTextField(labelWithString: "")
    let modelLabel = NSTextField(labelWithString: "")
    let tokensLabel = NSTextField(labelWithString: "")
    private(set) var exampleButtons: [NSButton] = []
    let chatScroll = NSScrollView()
    private let box = QuestionBox()
    private let placeBackdrop = Backdrop(radius: 5) { .ask(light: 0xE0EFFF, dark: 0x1D3B60) }
    private let line = NSBox()
    private let page = Page()
    private let setUpLabel = NSTextField(
        wrappingLabelWithString: "Ask questions about this song. First choose who answers.")
    private var exchanges: [AskExchangeView] = []

    /// The song, track and bars a question is about.
    var context: (() -> AssistantSession.Context?)?
    /// Gives the keyboard back to the tab.
    var onLeave: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    init(session: AssistantSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
        session.onChange = { [weak self] in self?.refresh() }
    }

    required init?(coder: NSCoder) { nil }

    /// Lays its content out from the top.
    private final class Page: NSView {
        override var isFlipped: Bool { true }
    }

    override func loadView() {
        let root = Page(frame: NSRect(x: 0, y: 0, width: Self.width, height: 600))
        exampleButtons = Self.examples.map { question in
            let button = ExampleButton(question)
            button.target = self
            button.action = #selector(exampleClicked)
            return button
        }
        for (button, action) in [
            (settingsButton, #selector(openSettings)), (stopButton, #selector(stopClicked)),
            (tryAgainButton, #selector(tryAgainClicked)), (newChatButton, #selector(newChat)),
        ] {
            button.target = self
            button.action = action
            button.refusesFirstResponder = true
            button.controlSize = .small
        }
        newChatButton.image = NSImage(
            systemSymbolName: "square.and.pencil", accessibilityDescription: "New Chat")
        newChatButton.isBordered = false
        newChatButton.toolTip = "New Chat"
        placeLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        placeLabel.textColor = .ask(light: 0x0066D6, dark: 0x4CA6FF)
        placeLabel.toolTip = "What “this bar” means: the bar of the cursor, or the bars selected"
        for label in [modelLabel, tokensLabel] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .tertiaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
        }
        setUpLabel.alignment = .center
        setUpLabel.textColor = .secondaryLabelColor
        line.boxType = .separator
        chatScroll.documentView = page
        chatScroll.drawsBackground = false
        chatScroll.hasVerticalScroller = true
        chatScroll.autohidesScrollers = true
        chatScroll.automaticallyAdjustsContentInsets = false
        box.onSend = { [weak self] in self?.send() }
        box.onLeave = { [weak self] in self?.onLeave?() }
        box.onChange = { [weak self] in self?.view.needsLayout = true }
        for button in exampleButtons { page.addSubview(button) }
        for view in [
            chatScroll, line, placeBackdrop, placeLabel, box, modelLabel, tokensLabel, setUpLabel,
            settingsButton,
        ] {
            root.addSubview(view)
        }
        view = root
        refresh()
    }

    // MARK: What it shows

    /// The cursor or the selection moved, or Ask was opened.
    func show(_ place: AssistantConversation.Place) {
        session.lookAtSettings()
        let name = Self.name(of: place)
        guard placeLabel.stringValue != name else { return }
        placeLabel.stringValue = name
        if isViewLoaded { view.needsLayout = true }
    }

    static func name(of place: AssistantConversation.Place) -> String {
        switch place {
        case .cursor(let bar): "Bar \(bar + 1)"
        case .selection(let bars) where bars.count == 1: "Bar \(bars.lowerBound + 1)"
        case .selection(let bars): "Bars \(bars.lowerBound + 1)–\(bars.upperBound + 1)"
        case .wholeSong: "The whole song"
        }
    }

    /// What can be read in the chat, from top to bottom.
    var shownTexts: [String] {
        exchanges.flatMap(\.texts)
            + (setUpLabel.isHidden ? [] : [setUpLabel.stringValue])
    }

    /// Puts the cursor in the question box.
    func focus() {
        guard session.isSetUp else { return }
        view.window?.makeFirstResponder(questionBox)
        box.needsDisplay = true
    }

    private func refresh() {
        guard isViewLoaded else { return }
        let isSetUp = session.isSetUp
        let buttons = AskExchangeView.Buttons(
            stop: stopButton, tryAgain: tryAgainButton, settings: settingsButton)
        var (isNew, hasMoved) = (false, false)
        let all = session.exchanges
        while exchanges.count > all.count { exchanges.removeLast().removeFromSuperview() }
        for (index, exchange) in all.enumerated() {
            if index == exchanges.count {
                let view = AskExchangeView(
                    exchange, buttons: buttons, isShown: index == session.shownIndex
                ) { [weak self] in self?.session.look(at: index) }
                page.addSubview(view)
                exchanges.append(view)
                isNew = true
            } else if exchanges[index].exchange != exchange {
                exchanges[index].show(
                    exchange, buttons: buttons, isShown: index == session.shownIndex)
                isNew = true
            } else if exchanges[index].isShown != (index == session.shownIndex) {
                // Looking at an edit again leaves the chat where it was scrolled to.
                exchanges[index].show(
                    exchange, buttons: buttons, isShown: index == session.shownIndex)
                hasMoved = true
            }
        }
        if !isSetUp, settingsButton.superview !== view { view.addSubview(settingsButton) }
        settingsButton.controlSize = isSetUp ? .small : .regular
        // In the chat they are where the last question put them.
        for button in [stopButton, tryAgainButton] where button.superview?.superview == nil {
            button.removeFromSuperview()
        }
        if isSetUp, settingsButton.superview === view { settingsButton.removeFromSuperview() }
        setUpLabel.isHidden = isSetUp
        for view in [line, placeBackdrop, placeLabel, box, modelLabel, tokensLabel] as [NSView] {
            view.isHidden = !isSetUp
        }
        for button in exampleButtons { button.isHidden = !isSetUp || !all.isEmpty }
        newChatButton.isEnabled = !all.isEmpty
        modelLabel.stringValue = session.modelLine
        modelLabel.toolTip = session.modelLine
        tokensLabel.stringValue =
            "\(session.tokens.formatted(.number.locale(.init(identifier: "en_GB")))) tokens in this chat"
        if isNew || hasMoved { place() }
        if isNew { showNewest() }
        view.needsLayout = true
    }

    // MARK: Layout

    override func viewDidLayout() {
        super.viewDidLayout()
        place()
    }

    private func place() {
        let bounds = view.bounds
        guard bounds.width > 0 else { return }
        let inner = bounds.width - 24
        // From the bottom up.
        var bottom = bounds.height - 7
        if session.isSetUp {
            for label in [tokensLabel, modelLabel] {
                label.frame = NSRect(x: 10, y: bottom - 14, width: inner + 4, height: 14)
                bottom -= 15
            }
            let height = box.neededHeight(width: inner + 2)
            box.frame = NSRect(x: 11, y: bottom - 6 - height, width: inner + 2, height: height)
            box.needsDisplay = true
            placeLabel.sizeToFit()
            placeBackdrop.frame = NSRect(
                x: 12, y: box.frame.minY - 7 - 18, width: placeLabel.frame.width + 10, height: 18)
            placeLabel.frame.origin = CGPoint(x: 17, y: placeBackdrop.frame.minY + 2)
            bottom = placeBackdrop.frame.minY - 9
            line.frame = NSRect(x: 0, y: bottom, width: bounds.width, height: 1)
        } else {
            let width = min(240, inner)
            let height =
                setUpLabel.cell?.cellSize(
                    forBounds: NSRect(x: 0, y: 0, width: width, height: 1000)
                ).height ?? 34
            settingsButton.sizeToFit()
            let button = settingsButton.frame.size
            let needed = height + 12 + button.height
            // In the middle, or under a chat that was there already.
            let top =
                exchanges.isEmpty
                ? ((bounds.height - needed) / 2).rounded() : bounds.height - needed - 14
            setUpLabel.frame = NSRect(
                x: (bounds.width - width) / 2, y: top, width: width, height: height)
            settingsButton.frame.origin = CGPoint(
                x: ((bounds.width - button.width) / 2).rounded(), y: top + height + 12)
            bottom = exchanges.isEmpty ? 0 : top - 10
        }
        let wasAtEnd = isAtEnd
        chatScroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bottom))
        placeChat(width: bounds.width)
        if wasAtEnd { scroll(to: .greatestFiniteMagnitude) }
    }

    /// A short chat sits low, next to the box.
    private func placeChat(width: CGFloat) {
        let inner = width - 24
        let heights = exchanges.map { $0.arrange(width: inner) }
        let examples = CGFloat(exampleButtons.count) * 35 - 6
        let content =
            exchanges.isEmpty
            ? examples : heights.reduce(0, +) + CGFloat(heights.count - 1) * 14
        let height = max(chatScroll.contentSize.height, content + 13)
        page.frame = NSRect(x: 0, y: 0, width: width, height: height)
        var y = height - 8 - content
        for button in exampleButtons where exchanges.isEmpty {
            button.frame = NSRect(x: 12, y: y, width: inner, height: 29)
            y += 35
        }
        for (exchange, height) in zip(exchanges, heights) {
            exchange.frame = NSRect(x: 12, y: y, width: inner, height: height)
            y += height + 14
        }
    }

    private var isAtEnd: Bool {
        page.frame.height - chatScroll.contentView.bounds.maxY < 2
    }

    /// The end of the chat; from its question on when the newest answer is longer than the panel.
    private func showNewest() {
        guard let newest = exchanges.last else { return }
        scroll(to: newest.frame.minY - 5)
    }

    private func scroll(to y: CGFloat) {
        let most = max(0, page.frame.height - chatScroll.contentView.bounds.height)
        chatScroll.contentView.scroll(to: CGPoint(x: 0, y: min(max(0, y), most)))
        chatScroll.reflectScrolledClipView(chatScroll.contentView)
    }

    // MARK: Buttons and keys

    private func send() {
        let question = questionBox.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !session.isThinking, let context = context?() else { return }
        box.start(with: "")
        session.ask(question, context)
    }

    /// "Look again", for each edit that isn't shown now.
    var lookButtons: [NSButton] { exchanges.compactMap(\.lookButton) }

    /// Only fills in the box, so it can be changed first.
    @objc private func exampleClicked(_ sender: NSButton) {
        box.start(with: sender.title)
        focus()
    }

    @objc private func stopClicked() { session.stop() }

    @objc private func tryAgainClicked() {
        if let context = context?() { session.tryAgain(context) }
    }

    @objc private func newChat() {
        session.startNewChat()
        focus()
    }

    @objc private func openSettings() { onOpenSettings?() }

    /// Esc while an answer is selected.
    override func cancelOperation(_ sender: Any?) { onLeave?() }
}

/// An example question: a quiet outlined row over the whole width.
private final class ExampleButton: NSButton {
    init(_ question: String) {
        super.init(frame: .zero)
        title = question
        isBordered = false
        refusesFirstResponder = true
        toolTip = "Puts this question in the box"
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        if isHighlighted {
            NSColor.quaternaryLabelColor.setFill()
            outline.fill()
        }
        NSColor.separatorColor.setStroke()
        outline.stroke()
        let words = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12.5),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        let height = words.size().height
        words.draw(
            with: NSRect(
                x: 10, y: ((bounds.height - height) / 2).rounded(), width: bounds.width - 20,
                height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
