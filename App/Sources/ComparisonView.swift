import AppKit
import TabKit
import TabRender

/// The AI's edit beside the song as it is (S9.7, design B): the changed bars once, with the
/// changes marked, a switch that flips them between before and after, and the list in words. It
/// shows an edit and reports the buttons; it never touches the song.
final class ComparisonView: NSView {
    /// How the tab is drawn, as in the window's own tab.
    struct Look: Equatable {
        var style = TabStyle.standard.forChanges
        var rhythm: RhythmStyle? = .aboveAndBelow
        var zoom: CGFloat = 1
    }

    /// A little smaller than the tab, so that more bars fit beside the chat.
    private static let scale: CGFloat = 0.85
    private static let margin: CGFloat = 14

    let sideSwitch = NSSegmentedControl(
        labels: ["Before", "After"], trackingMode: .selectOne, target: nil, action: nil)
    let keepButton = NSButton(title: "Keep", target: nil, action: nil)
    let discardButton = NSButton(title: "Discard", target: nil, action: nil)
    let helpButton = NSButton(title: "", target: nil, action: nil)
    let playButton = NSButton(title: "", target: nil, action: nil)
    let closeButton = NSButton(title: "Close", target: nil, action: nil)
    /// The version that is heard now.
    var playing: ChangeMarks.Side? {
        didSet { if playing != oldValue { showPlaying() } }
    }
    var playingText: String? { playing == nil ? nil : playingLabel.stringValue }
    let scrollView = NSScrollView()
    private let title = NSTextField(labelWithString: "Proposed Change")
    private let summaryLabel = NSTextField(wrappingLabelWithString: "")
    private let keyView = KeyView()
    private let reasonLabel = NSTextField(wrappingLabelWithString: "")
    private let reasonBackdrop = Backdrop(radius: 6) { .ask(light: 0xFFF6DD, dark: 0x3A3019) }
    /// What became of an edit that is looked at again: no warning.
    private let outcomeBackdrop = Backdrop(radius: 6) { .ask(light: 0xF2F2F5, dark: 0x2C2C2E) }
    private let playingLabel = NSTextField(labelWithString: "")
    private let playingIcon = NSImageView()
    private let playingBackdrop = Backdrop(radius: 0) { .ask(light: 0xF2F2F5, dark: 0x2C2C2E) }
    private let line = NSBox()
    private let page = Page()

    var onPlay: (() -> Void)?
    var onSideChange: (() -> Void)?
    var onClose: (() -> Void)?
    var onKeep: (() -> Void)?
    var onDiscard: (() -> Void)?
    /// What the marks mean, in Settings.
    var onHelp: (() -> Void)?
    var onClick: (() -> Void)? {
        didSet { page.onClick = onClick }
    }

    private(set) var edit: AssistantSession.Edit?
    private(set) var side = ChangeMarks.Side.after
    var look = Look() {
        didSet { if look != oldValue { layOut(keepingPlace: true) } }
    }
    /// An answer is on its way, which may change the edit.
    var isAnswering = false {
        didSet { if isAnswering != oldValue { showReason() } }
    }
    private var hasSongChanged = false

    var isOpen: Bool { edit != nil }
    var summary: String { summaryLabel.stringValue }
    /// The list in words.
    var words: [String] { page.words }
    /// What stands in for the tab when this side has none of the bars.
    var emptyText: String? { page.emptyText }
    var layoutShown: TabLayout { page.layout }
    var marksShown: ChangeMarks { page.marks }
    var keyWords: [String] { keyView.keys.map(\.words) }
    /// Why it can't be kept now.
    var reason: String? { reasonLabel.isHidden ? nil : reasonLabel.stringValue }
    /// What must never overlap.
    var headerParts: [NSView] {
        [
            title, summaryLabel, keyView, helpButton, sideSwitch, playButton, discardButton,
            keepButton, closeButton, reasonBackdrop, outcomeBackdrop, playingBackdrop,
        ]
    }

    override init(frame: NSRect = .zero) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        summaryLabel.font = .systemFont(ofSize: 12.5)
        summaryLabel.isSelectable = false
        reasonLabel.font = .systemFont(ofSize: 12)
        reasonLabel.textColor = .ask(light: 0x6B4A00, dark: 0xF0D48A)
        reasonLabel.isSelectable = false
        line.boxType = .separator
        for (button, action) in [
            (keepButton, #selector(keep)), (discardButton, #selector(discard)),
            (helpButton, #selector(help)), (playButton, #selector(play)),
            (closeButton, #selector(closeClicked)),
        ] {
            button.target = self
            button.action = action
            button.refusesFirstResponder = true
        }
        keepButton.bezelColor = .controlAccentColor
        helpButton.bezelStyle = .helpButton
        helpButton.controlSize = .mini
        helpButton.toolTip = "What the marks mean"
        helpButton.setAccessibilityLabel("What the marks mean")
        keepButton.toolTip = "Puts the whole change in the song. ⌘Z takes it back."
        discardButton.toolTip = "Leaves the song as it is"
        sideSwitch.selectedSegment = 1
        sideSwitch.refusesFirstResponder = true
        sideSwitch.target = self
        sideSwitch.action = #selector(switchSide)
        sideSwitch.setToolTip("The song as it is (←)", forSegment: 0)
        sideSwitch.setToolTip("With the change (→)", forSegment: 1)
        scrollView.documentView = page
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        closeButton.toolTip = "Back to the tab (Esc)"
        playButton.imagePosition = .imageLeading
        playingIcon.image = NSImage(
            systemSymbolName: "play.fill", accessibilityDescription: nil)
        playingIcon.symbolConfiguration = .init(pointSize: 10, weight: .regular)
        playingIcon.contentTintColor = .controlAccentColor
        for view in headerParts + [reasonLabel, playingLabel, playingIcon, line, scrollView] {
            addSubview(view)
        }
        showPlaying()
        showReason()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
    }

    /// Clicks beside the buttons don't reach the tab behind it.
    override func mouseDown(with event: NSEvent) { onClick?() }

    // MARK: What it shows

    func open(_ edit: AssistantSession.Edit) {
        self.edit = edit
        side = .after
        sideSwitch.selectedSegment = 1
        summaryLabel.stringValue = edit.summary
        hasSongChanged = false
        showReason()
        showPlaying()
        page.words = Self.words(of: edit.proposal.changes)
        isHidden = false
        layOut(keepingPlace: false)
        scroll(by: -.greatestFiniteMagnitude)
    }

    func close() {
        edit = nil
        isHidden = true
        hasSongChanged = false
        isAnswering = false
        page.show(nil, scale: 1)
    }

    func show(_ side: ChangeMarks.Side) {
        guard side != self.side else { return }
        self.side = side
        sideSwitch.selectedSegment = side == .before ? 0 : 1
        layOut(keepingPlace: true)
        showPlaying()
        onSideChange?()
    }

    /// Keep is only for the song the edit was made for.
    func songChanged(to song: Song) {
        guard let edit else { return }
        hasSongChanged = edit.proposal.problem(keepingIn: song) != nil
        showReason()
    }

    private func showReason() {
        /// For one that is looked at again.
        let outcome: String? =
            switch edit?.outcome {
            case .kept: "You kept this change."
            case .discarded: "You discarded this change."
            case .replaced: "Your next message changed this further."
            case .waiting, nil: nil
            }
        let reason: String? =
            outcome
            ?? (isAnswering
                ? "Wait for the answer, or press Stop."
                : hasSongChanged ? AssistantProblem.songChanged.message : nil)
        for button in [keepButton, discardButton] { button.isHidden = outcome != nil }
        closeButton.isHidden = outcome == nil
        keepButton.isEnabled = reason == nil
        discardButton.isEnabled = !isAnswering
        reasonLabel.stringValue = reason ?? ""
        reasonLabel.isHidden = reason == nil
        reasonBackdrop.isHidden = reason == nil || outcome != nil
        outcomeBackdrop.isHidden = outcome == nil
        reasonLabel.textColor =
            outcome == nil ? .ask(light: 0x6B4A00, dark: 0xF0D48A) : .labelColor
        needsLayout = true
    }

    /// "Play After", "Stop Before".
    private static func playTitle(_ side: ChangeMarks.Side, isPlaying: Bool) -> String {
        (isPlaying ? "Stop " : "Play ") + (side == .before ? "Before" : "After")
    }

    /// A symbol as a plain picture: beside a real one AppKit draws a button's words lower than
    /// its neighbours'. Always the same size, so that the button is too.
    private static func plainSymbol(_ name: String) -> NSImage? {
        guard
            let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .regular))
        else { return nil }
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            symbol.draw(
                in: NSRect(
                    x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2,
                    width: symbol.size.width, height: symbol.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private func showPlaying() {
        let isPlaying = playing != nil
        playButton.title = Self.playTitle(side, isPlaying: isPlaying)
        playButton.image = Self.plainSymbol(isPlaying ? "stop.fill" : "play.fill")
        let isEmpty = edit?.proposal.changes.shownBars(side).isEmpty != false
        playButton.isEnabled = isPlaying || !isEmpty
        playButton.toolTip =
            isEmpty ? "There is nothing to play here" : "Only the changed bars (Space)"
        let words = NSMutableAttributedString(
            string: "Playing",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.controlAccentColor,
            ])
        words.append(
            NSAttributedString(
                string: " the \(playing == .before ? "Before" : "After") version",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]))
        playingLabel.attributedStringValue = words
        for view in [playingBackdrop, playingLabel, playingIcon] { view.isHidden = !isPlaying }
        needsLayout = true
    }

    /// The widest it gets, so that nothing moves when it is pressed.
    private func widestPlayButton() -> NSSize {
        let title = playButton.title
        defer { playButton.title = title }
        return [ChangeMarks.Side.before, .after].flatMap { side in
            [false, true].map { isPlaying in
                playButton.title = Self.playTitle(side, isPlaying: isPlaying)
                return playButton.intrinsicContentSize
            }
        }.reduce(.zero) {
            NSSize(width: max($0.width, $1.width), height: max($0.height, $1.height))
        }
    }

    /// Every change for itself, in the order of the song, after what has no place in a bar.
    private static func words(of changes: SongChanges) -> [String] {
        let found =
            changes.notes.compactMap { change in
                (change.after ?? change.before).map { (($0.bar, $0.tick), change.text) }
            }
            + changes.beats.map { (($0.bar.after ?? $0.bar.before ?? 0, $0.tick), $0.text) }
        let inOrder = found.enumerated().sorted {
            ($0.element.0.0, $0.element.0.1, $0.offset)
                < ($1.element.0.0, $1.element.0.1, $1.offset)
        }.map(\.element.1)
        // Settings, and bars that were added or deleted.
        let count = changes.settings.count
        let structure = changes.words.dropFirst(count).filter { line in
            changes.bars.contains { $0.before == nil || $0.after == nil }
                && (line.hasSuffix(" added") || line.hasSuffix(" deleted"))
                && line.hasPrefix("Bar") && !line.contains(":")
        }
        return changes.settings + structure + inOrder
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        placeHeader()
        if page.frame.width != scrollView.contentSize.width { layOut(keepingPlace: true) }
    }

    /// From the top down; what doesn't fit beside something goes under it.
    private func placeHeader() {
        guard bounds.width > 0 else { return }
        let (left, right) = (Self.margin, bounds.width - Self.margin)
        let room = max(1, right - left)
        title.sizeToFit()
        helpButton.sizeToFit()
        let help = helpButton.frame.size
        let key = keyView.size(fitting: room - 6 - help.width)
        let isKeyBeside = title.frame.width + 16 + key.width + 6 + help.width <= room
        title.frame.origin = CGPoint(x: left, y: 12)
        title.frame.size.width = min(title.frame.width, room)
        keyView.frame = NSRect(
            x: isKeyBeside ? right - help.width - 6 - key.width : left,
            y: isKeyBeside ? 13 : title.frame.maxY + 4, width: key.width, height: key.height)
        // In line with the key's first row.
        helpButton.frame.origin = CGPoint(
            x: keyView.frame.maxX + 6, y: (keyView.frame.minY + 7.5 - help.height / 2).rounded())
        var y = [title, keyView, helpButton].map(\.frame.maxY).max() ?? 0
        y += 5
        func height(of label: NSTextField, _ width: CGFloat) -> CGFloat {
            (label.cell?.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)
            ).height ?? 17).rounded(.up)
        }
        summaryLabel.frame = NSRect(
            x: left, y: y, width: room, height: height(of: summaryLabel, room))
        y = summaryLabel.frame.maxY + 8
        for control in [sideSwitch, discardButton, keepButton, closeButton] as [NSControl] {
            control.sizeToFit()
        }
        playButton.frame.size = widestPlayButton()
        let tall = max(sideSwitch.frame.height, keepButton.frame.height, playButton.frame.height)
        let buttons =
            closeButton.isHidden
            ? discardButton.frame.width + 8 + keepButton.frame.width : closeButton.frame.width
        sideSwitch.frame.origin = CGPoint(x: left, y: y)
        var x = sideSwitch.frame.maxX + 8
        if x + playButton.frame.width > right {
            (x, y) = (left, y + tall + 6)
        }
        playButton.frame.origin = CGPoint(x: x, y: y)
        if playButton.frame.maxX + 12 + buttons > right { y += tall + 6 }
        closeButton.frame.origin = CGPoint(x: right - closeButton.frame.width, y: y)
        keepButton.frame.origin = CGPoint(x: right - keepButton.frame.width, y: y)
        discardButton.frame.origin = CGPoint(
            x: keepButton.frame.minX - 8 - discardButton.frame.width, y: y)
        y += tall + 10
        if !reasonLabel.isHidden {
            let needed = height(of: reasonLabel, room - 18)
            reasonBackdrop.frame = NSRect(x: left, y: y, width: room, height: needed + 10)
            reasonLabel.frame = reasonBackdrop.frame.insetBy(dx: 9, dy: 5)
            outcomeBackdrop.frame = reasonBackdrop.frame
            y = reasonBackdrop.frame.maxY + 9
        }
        line.frame = NSRect(x: 0, y: y, width: bounds.width, height: 1)
        if playing != nil {
            playingBackdrop.frame = NSRect(x: 0, y: y + 1, width: bounds.width, height: 22)
            playingIcon.frame = NSRect(x: left, y: y + 5, width: 12, height: 14)
            playingLabel.sizeToFit()
            playingLabel.frame = NSRect(
                x: left + 15, y: y + 4, width: max(0, room - 15), height: 16)
            y += 22
        }
        scrollView.frame = NSRect(
            x: 0, y: y + 1, width: bounds.width, height: max(0, bounds.height - y - 1))
    }

    /// Draws the tab again, with the same bar at the top.
    private func layOut(keepingPlace: Bool) {
        guard let edit else { return }
        let place = keepingPlace ? page.place(atY: scrollView.contentView.bounds.minY) : nil
        let changes = edit.proposal.changes
        let scale = Self.scale * look.zoom
        let width = max(100, scrollView.contentSize.width)
        let layout = TabLayout(
            song: side == .before ? edit.proposal.before : edit.proposal.after, track: edit.track,
            width: max(100, (width - Page.margin * 2) / scale), style: look.style,
            rhythm: look.rhythm, bars: changes.shownBars(side))
        let marks = ChangeMarks(changes, on: layout, side: side)
        page.emptyText =
            !layout.lines.isEmpty
            ? nil
            : side == .after
                ? "None of these bars are left in the song."
                : "None of these bars are in the song yet."
        if changes.bars.isEmpty { page.emptyText = "The bars are the same." }
        page.frame.size.width = width
        page.show((layout, marks), scale: scale)
        keyView.keys = marks.key
        placeHeader()
        page.fill(scrollView.contentSize.height)
        if let place { scroll(to: page.y(of: place)) }
    }

    // MARK: Scrolling

    var pageStep: CGFloat { max(40, scrollView.contentView.bounds.height - 40) }

    /// The number of the first bar on the line at the top, 0-based.
    var topBar: Int? { page.place(atY: scrollView.contentView.bounds.minY)?.bar }

    func scroll(by distance: CGFloat) {
        scroll(to: scrollView.contentView.bounds.minY + distance)
    }

    private func scroll(to y: CGFloat) {
        let most = max(0, page.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: min(max(0, y), most)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: Buttons

    @objc private func help() { onHelp?() }
    @objc private func play() { onPlay?() }
    @objc private func closeClicked() { onClose?() }
    @objc private func keep() { onKeep?() }
    @objc private func discard() { onDiscard?() }
    @objc private func switchSide() { show(sideSwitch.selectedSegment == 0 ? .before : .after) }
}

extension ComparisonView {
    /// The tab with its marks, and the list in words under it.
    fileprivate final class Page: NSView {
        static let margin: CGFloat = 12
        private static let top: CGFloat = 10

        private(set) var layout = TabLayout(song: .blank(), track: 0, width: 0, bars: [])
        private(set) var marks = ChangeMarks(
            SongChanges(before: .blank(), after: .blank(), track: 0),
            on: TabLayout(song: .blank(), track: 0, width: 0, bars: []), side: .after)
        private var scale: CGFloat = 1
        var onClick: (() -> Void)?
        var words: [String] = [] {
            didSet { if words != oldValue { showWords() } }
        }
        var emptyText: String? {
            didSet { emptyLabel.stringValue = emptyText ?? "" }
        }
        private let heading = NSTextField(labelWithString: "In Words")
        private let list = NSTextField(wrappingLabelWithString: "")
        private let line = NSBox()
        private let emptyLabel = NSTextField(wrappingLabelWithString: "")
        private var contentHeight: CGFloat = 0

        init() {
            super.init(frame: .zero)
            heading.font = .systemFont(ofSize: 12, weight: .semibold)
            list.font = .systemFont(ofSize: 12)
            list.isSelectable = true
            emptyLabel.textColor = .secondaryLabelColor
            line.boxType = .separator
            for view in [heading, list, line, emptyLabel] { addSubview(view) }
        }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }

        override func mouseDown(with event: NSEvent) { onClick?() }

        private func showWords() {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 3
            list.attributedStringValue = NSAttributedString(
                string: words.joined(separator: "\n"),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: style,
                ])
        }

        /// At the page's width, which is set before.
        func show(_ tab: (TabLayout, ChangeMarks)?, scale: CGFloat) {
            self.scale = scale
            guard let tab else { return }
            (layout, marks) = tab
            let left: CGFloat = 14
            let room = max(1, frame.width - left * 2)
            var y = Self.top + layout.height * scale + 10
            emptyLabel.isHidden = emptyText == nil
            if emptyText != nil {
                emptyLabel.frame = NSRect(x: left, y: 14, width: room, height: 18)
                y = 44
            }
            line.frame = NSRect(x: 0, y: y, width: frame.width, height: 1)
            heading.sizeToFit()
            heading.frame.origin = CGPoint(x: left, y: y + 10)
            let height =
                list.cell?.cellSize(
                    forBounds: NSRect(x: 0, y: 0, width: room, height: 1_000_000)
                ).height ?? 0
            list.frame = NSRect(
                x: left, y: heading.frame.maxY + 5, width: room, height: height.rounded(.up))
            contentHeight = list.frame.maxY + 14
            frame.size.height = contentHeight
            needsDisplay = true
        }

        /// At least as high as the room, so clicks anywhere reach it.
        func fill(_ height: CGFloat) { frame.size.height = max(contentHeight, height) }

        /// The first bar of the line at this height, and how far down the line it is.
        func place(atY y: CGFloat) -> (bar: Int, offset: CGFloat)? {
            guard let index = layout.lineIndex(atY: (y - Self.top) / scale),
                let bar = layout.lines[index].bars.first?.index
            else { return nil }
            return (bar, y - Self.top - layout.lines[index].top * scale)
        }

        func y(of place: (bar: Int, offset: CGFloat)) -> CGFloat {
            guard let index = layout.lineIndex(ofBar: place.bar) else { return 0 }
            let line = layout.lines[index]
            return Self.top + line.top * scale + min(place.offset, line.height * scale - 1)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: Self.margin, y: Self.top)
            context.scaleBy(x: scale, y: scale)
            let visible = CGRect(
                x: (dirtyRect.minX - Self.margin) / scale, y: (dirtyRect.minY - Self.top) / scale,
                width: dirtyRect.width / scale, height: dirtyRect.height / scale)
            TabDrawing.draw(
                layout, in: context, colors: ScoreView.colors(for: effectiveAppearance),
                rect: visible)
            TabDrawing.draw(
                marks, on: layout, in: context, colors: .shown(in: effectiveAppearance),
                rect: visible)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }
    }

    /// What the marks mean, only those that are there.
    fileprivate final class KeyView: NSView {
        private static let sample = CGSize(width: 24, height: 14)
        private static let font = NSFont.systemFont(ofSize: 11)
        var keys: [ChangeMarks.Key] = [] {
            didSet { if keys != oldValue { needsDisplay = true } }
        }

        override var isFlipped: Bool { true }

        private func width(of key: ChangeMarks.Key) -> CGFloat {
            Self.sample.width + 5
                + (key.words as NSString).size(withAttributes: [.font: Self.font]).width.rounded(
                    .up)
        }

        /// Side by side, on as many rows as they need.
        private func places(in width: CGFloat) -> [CGPoint] {
            var (x, y): (CGFloat, CGFloat) = (0, 0)
            return keys.map { key in
                let own = self.width(of: key)
                if x > 0, x + own > width { (x, y) = (0, y + 17) }
                defer { x += own + 12 }
                return CGPoint(x: x, y: y)
            }
        }

        func size(fitting width: CGFloat) -> CGSize {
            let places = places(in: width)
            let right = zip(keys, places).map { $1.x + self.width(of: $0) }.max() ?? 0
            return CGSize(width: min(right, width), height: (places.last?.y ?? 0) + 15)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            for (key, place) in zip(keys, places(in: bounds.width + 0.5)) {
                context.saveGState()
                context.translateBy(x: place.x, y: place.y)
                ChangeMarks.draw(
                    key, in: context, size: Self.sample, colors: .shown(in: effectiveAppearance))
                context.restoreGState()
                (key.words as NSString).draw(
                    at: CGPoint(x: place.x + Self.sample.width + 5, y: place.y),
                    withAttributes: [
                        .font: Self.font, .foregroundColor: NSColor.secondaryLabelColor,
                    ])
            }
        }
    }
}

extension ChangeMarks.Key {
    var words: String {
        switch self {
        case .rang: "Rang before"
        case .rings: "Rings on"
        case .lost: "Rings no more"
        case .changed: "Changed"
        case .added: "Added"
        case .removed: "Removed"
        }
    }
}

extension ChangeMarks.Colors {
    /// Over `background`.
    static func shown(
        in appearance: NSAppearance, background: NSColor = .textBackgroundColor
    ) -> Self {
        var colors =
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? Self.dark : .light
        appearance.performAsCurrentDrawingAppearance {
            colors.background = background.cgColor
        }
        return colors
    }
}
