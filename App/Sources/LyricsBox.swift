import AppKit
import TabKit
import TabRender

/// The box's text. What is copied inside it comes back as it was; text from elsewhere is tidied,
/// so that its blank lines and indents don't skip notes.
final class LyricsTextView: NSTextView {
    private var own: (pasteboard: NSPasteboard.Name, change: Int)?

    override func writeSelection(
        to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]
    ) -> Bool {
        let isWritten = super.writeSelection(to: pasteboard, types: types)
        if isWritten { own = (pasteboard.name, pasteboard.changeCount) }
        return isWritten
    }

    override func readSelection(
        from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType
    ) -> Bool {
        guard let text = pasteboard.string(forType: .string) else { return false }
        let isOwn = own.map { $0 == (pasteboard.name, pasteboard.changeCount) } == true
        insertText(
            isOwn ? text : LyricText.cleaned(text), replacementRange: selectedRange())
        return true
    }
}

/// The box ⌥L opens over the lower part of the page (S4.4, B): all the song's words as ordinary
/// text. The tab follows as they are typed. ⌘Return or Done saves them, Esc or Cancel changes
/// nothing.
final class LyricsBox: NSView, NSTextViewDelegate {
    static let height: CGFloat = 206

    let textView: LyricsTextView
    /// Which word and note the text cursor is at, or why Done was refused.
    let place = NSTextField(wrappingLabelWithString: "")
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    let doneButton = NSButton(title: "Done", target: nil, action: nil)
    private let title = NSTextField(labelWithString: "Lyrics")
    private let help = NSTextField(
        labelWithString:
            "A space goes to the next note · - splits a word · an extra space skips a note")
    private let scrollView = NSScrollView()
    /// ⌘Z in the box takes back typing, not the song's last edit.
    private let typing = UndoManager()
    private(set) var isOpen = false

    /// The text or the text cursor changed.
    var onChange: ((_ text: String, _ offset: Int) -> Void)?
    var onDone: (() -> Void)?
    var onCancel: (() -> Void)?

    init() {
        // The older text system: it can tint a word without changing the text.
        textView = LyricsTextView(usingTextLayoutManager: false)
        super.init(frame: .zero)
        isHidden = true
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        help.font = .systemFont(ofSize: 12)
        help.textColor = .secondaryLabelColor
        help.lineBreakMode = .byTruncatingTail
        help.allowsExpansionToolTips = true
        place.font = .systemFont(ofSize: 12)
        place.maximumNumberOfLines = 2
        textView.isRichText = false
        textView.font = NSFont(name: "TimesNewRomanPSMT", size: 15) ?? .systemFont(ofSize: 15)
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.allowsUndo = true
        textView.delegate = self
        // Only what is typed: no other quotes, dashes or spellings.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.setAccessibilityLabel("All the words of the song")
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .lineBorder
        for button in [cancelButton, doneButton] {
            button.bezelStyle = .rounded
            button.refusesFirstResponder = true
            button.target = self
        }
        cancelButton.action = #selector(cancel)
        cancelButton.toolTip = "Changes nothing (Esc)"
        doneButton.action = #selector(done)
        doneButton.toolTip = "Saves the words (⌘Return)"
        doneButton.bezelColor = .controlAccentColor
        for view in [title, help, scrollView, place, cancelButton, doneButton] as [NSView] {
            addSubview(view)
        }
        shadow = NSShadow()
        shadow?.shadowBlurRadius = 14
        shadow?.shadowOffset = NSSize(width: 0, height: -4)
        shadow?.shadowColor = .black.withAlphaComponent(0.25)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let inner = bounds.insetBy(dx: 14, dy: 12)
        title.sizeToFit()
        help.sizeToFit()
        title.frame.origin = inner.origin
        let helpLeft = title.frame.maxX + 12
        help.frame = NSRect(
            x: helpLeft, y: title.frame.maxY - help.frame.height,
            width: max(0, min(help.frame.width, inner.maxX - helpLeft)), height: help.frame.height)
        doneButton.frame = NSRect(x: inner.maxX - 76, y: inner.maxY - 28, width: 76, height: 28)
        cancelButton.frame = NSRect(
            x: doneButton.frame.minX - 82, y: inner.maxY - 28, width: 76, height: 28)
        let width = max(0, cancelButton.frame.minX - 12 - inner.minX)
        let height = min(32, place.sizeThatFits(NSSize(width: width, height: 32)).height)
        place.frame = NSRect(
            x: inner.minX, y: inner.maxY - 14 - height / 2, width: width, height: height)
        let top = title.frame.maxY + 8
        scrollView.frame = NSRect(
            x: inner.minX, y: top, width: inner.width, height: max(0, inner.maxY - 38 - top))
        textView.minSize = scrollView.contentSize
    }

    // MARK: Opening and closing

    func open(text: String, offset: Int) {
        isOpen = true
        isHidden = false
        textView.string = text
        typing.removeAllActions()
        layoutSubtreeIfNeeded()
        focus()
        moveTextCursor(to: offset)
        changed()  // also when the text cursor was there already
    }

    func close() {
        isOpen = false
        isHidden = true
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    func moveTextCursor(to offset: Int) {
        let range = NSRange(location: offset, length: 0)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    /// Spaces at the end, to reach a note after the last word.
    func addSpaces(_ count: Int) {
        let end = NSRange(location: textView.string.utf16.count, length: 0)
        textView.insertText(String(repeating: " ", count: count), replacementRange: end)
    }

    func show(_ message: String, isProblem: Bool) {
        place.stringValue = message
        place.textColor = isProblem ? .systemOrange : .labelColor
        needsLayout = true
    }

    @objc private func done() { onDone?() }
    @objc private func cancel() { onCancel?() }

    // MARK: Undo

    var canUndo: Bool { typing.canUndo }
    var canRedo: Bool { typing.canRedo }

    func undo() {
        textView.breakUndoCoalescing()
        if typing.canUndo { typing.undo() }
    }

    func redo() {
        if typing.canRedo { typing.redo() }
    }

    func undoManager(for view: NSTextView) -> UndoManager? { typing }

    // MARK: Typing

    func textDidChange(_ notification: Notification) { changed() }
    func textViewDidChangeSelection(_ notification: Notification) { changed() }

    private func changed() {
        guard isOpen else { return }
        let text = textView.string
        let offset = textView.selectedRange().location
        let whole = NSRange(location: 0, length: text.utf16.count)
        textView.layoutManager?.removeTemporaryAttribute(
            .backgroundColor, forCharacterRange: whole)
        let word = LyricText.wordRange(in: text, at: offset)
        textView.layoutManager?.addTemporaryAttribute(
            .backgroundColor, value: NSColor.controlAccentColor.withAlphaComponent(0.3),
            forCharacterRange: NSRange(word))
        onChange?(text, offset)
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(cancelOperation(_:)), #selector(NSTextView.complete(_:)): cancel()
        case #selector(insertTab(_:)), #selector(insertBacktab(_:)): break  // a tab is no letter
        default: return false
        }
        return true
    }

    /// The keys the menus would otherwise use for the tab.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isOpen, window?.firstResponder === textView, let key = KeyStroke(event: event) else {
            return super.performKeyEquivalent(with: event)
        }
        switch (key.key, key.modifiers) {
        case (.returnKey, [.command]): done()
        case (.character("z"), [.command]): undo()
        case (.character("z"), [.command, .shift]): redo()
        case (.character("a"), [.command]): textView.selectAll(nil)
        case (.character("c"), [.command]): textView.copy(nil)
        case (.character("x"), [.command]): textView.cut(nil)
        case (.character("v"), [.command]): textView.paste(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// Clicks on the box itself don't reach the tab behind it.
    override func mouseDown(with event: NSEvent) {}

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 11, yRadius: 11)
        NSColor.windowBackgroundColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
    }
}

extension ScoreViewController {
    func connectLyricsBox(in page: NSView) {
        lyricsBox.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(lyricsBox)
        NSLayoutConstraint.activate([
            lyricsBox.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 14),
            lyricsBox.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -14),
            lyricsBox.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -10),
            lyricsBox.heightAnchor.constraint(equalToConstant: LyricsBox.height),
        ])
        lyricsBox.onChange = { [weak self] text, offset in self?.showLyrics(text, at: offset) }
        lyricsBox.onDone = { [weak self] in _ = self?.finishLyrics() }
        lyricsBox.onCancel = { [weak self] in self?.cancelLyrics() }
    }

    /// Note › Lyrics (⌥L).
    @objc func editLyrics(_ sender: Any?) {
        guard !refusesEdit() else { return }
        playback.pauseToEdit()
        select(nil)
        editor.stopTyping()
        if let message = editor.lyricsRefusal() {
            show(refusal: message)
            return
        }
        beforeLyrics = cursor
        let (text, offset) = editor.lyricsText(at: cursor)
        // The page can scroll until its last line stands above the box.
        scrollView.contentInsets.bottom = LyricsBox.height + 18
        view.layoutSubtreeIfNeeded()
        lyricsBox.open(text: text, offset: offset)
        clearMessage()
    }

    /// The tab and the document have the words as they are typed, so that saving or closing the
    /// window doesn't lose them. Nothing is final until Done.
    private func showLyrics(_ text: String, at offset: Int) {
        let song = editor.songWithLyrics(text)
        if song.header != scoreView.song.header {
            scoreView.song = song
            onSongChange?(song)
        }
        let notes = editor.song.lyricNotes(track: editor.track)
        let index = LyricText.noteIndex(in: text, at: offset)
        var message = "There is no melody note left for this place."
        if notes.indices.contains(index) {
            let note = notes[index]
            let there = place(of: note)
            let range = LyricText.wordRange(in: text, at: offset)
            let word = String(decoding: Array(text.utf16)[range], as: UTF16.self)
            message =
                (word.isEmpty ? "The text cursor is" : "“\(word)” is")
                + " at bar \(note.bar + 1), beat \(cursorMap.beatNumber(at: there))."
            scoreView.writtenWord = note
            place(there)
        } else {
            scoreView.writtenWord = nil
        }
        switch editor.wordsWithoutNotes(in: text) {
        case 0: break
        case 1: message += " 1 word has no note, so it isn’t shown on the tab."
        case let count: message += " \(count) words have no note, so they aren’t shown on the tab."
        }
        let letters = LyricText.unstorable(in: text)
        if letters.isEmpty {
            lyricsBox.show(message, isProblem: false)
        } else {
            lyricsBox.show(
                LyricText.cannotStore(letters)
                    + " Take \(letters.count == 1 ? "it" : "them") out to press Done.",
                isProblem: true)
        }
    }

    private func place(of note: LyricNote) -> TabCursor {
        let there = cursorMap.cursor(
            bar: note.bar, tick: note.tick, string: note.string, voice: 0)
        return there.voice == 0 ? there : cursorMap.moved(there, .voice(0))
    }

    /// Saves the words and closes the box, if it is open. False when a letter can't be saved: the
    /// box stays, and says which.
    func finishLyrics() -> Bool {
        guard lyricsBox.isOpen else { return true }
        guard !refusesEdit() else { return false }
        let outcome = editor.setLyrics(
            lyricsBox.textView.string, from: beforeLyrics ?? cursor, at: cursor)
        guard outcome.changed || outcome.message == nil else {
            lyricsBox.focus()
            return false
        }
        closeLyricsBox()
        edit(outcome)
        return true
    }

    func cancelLyrics() {
        guard lyricsBox.isOpen else { return }
        closeLyricsBox()
        if scoreView.song.header != song.header {
            scoreView.song = song
            onSongChange?(song)
        }
        if let beforeLyrics { place(beforeLyrics) }
    }

    private func closeLyricsBox() {
        lyricsBox.close()
        scoreView.writtenWord = nil
        scrollView.contentInsets.bottom = 0
        view.window?.makeFirstResponder(scoreView)
    }

    /// A click on the tab: the text cursor goes to that note's word, or the next note's.
    func moveTextCursor(to target: TabLayout.Target) {
        let notes = editor.song.lyricNotes(track: editor.track)
        let index =
            notes.firstIndex { ($0.bar, $0.tick) >= (target.bar, target.tick) }
            ?? max(0, notes.count - 1)
        let text = lyricsBox.textView.string
        let missing = index - LyricText.noteIndex(in: text, at: text.utf16.count)
        if missing > 0 { lyricsBox.addSpaces(missing) }
        lyricsBox.focus()
        if let offset = LyricText.offset(ofNote: index, in: lyricsBox.textView.string) {
            lyricsBox.moveTextCursor(to: offset)
        }
    }

    /// What the status bar says while the words are written.
    var lyricsPrompt: String? {
        lyricsBox.isOpen ? "Writing lyrics · Done saves · Cancel changes nothing" : nil
    }

    /// Returns false for any other key.
    func handleLyricsKey(_ key: KeyStroke) -> Bool {
        guard key == KeyStroke(.character("l"), [.option]) else { return false }
        editLyrics(nil)
        return true
    }

    /// Nil for other items.
    func validateLyricsItem(_ item: NSMenuItem) -> Bool? {
        item.action == #selector(editLyrics(_:)) ? !isTypingElsewhere : nil
    }

    /// Go to: the note a found word belongs to.
    func go(to note: LyricNote) {
        select(nil)
        cursor = place(of: note)
        jump(toBar: note.bar)
        onCursorBarChange?(note.bar)
        playback.cursorWasPlaced()
    }
}

extension ScoreView {
    /// A tint behind the word being written, in layout coordinates.
    func drawWrittenWord(in context: CGContext) {
        guard let writtenWord else { return }
        for line in layout.lines {
            for word in line.lyrics.words
            where (word.bar, word.tick) == (writtenWord.bar, writtenWord.tick) {
                context.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.3).cgColor)
                context.addPath(
                    CGPath(
                        roundedRect: word.frame.insetBy(dx: -3, dy: -4), cornerWidth: 3,
                        cornerHeight: 3, transform: nil))
                context.fillPath()
            }
        }
    }
}
