import AppKit
import TabKit

/// The small field C opens above a beat (S4.3, A): its letters are the tab's own and stand where
/// the name will be. Return saves, Tab saves and goes on to the next beat, Esc or a click
/// elsewhere closes it and changes nothing. Names of the song that start with what was typed are
/// listed under it (3b).
final class ChordNameField: NSView, NSTextFieldDelegate {
    /// Where to go after saving.
    enum Next { case stay, nextBeat, previousBeat }

    private static let padding = NSSize(width: 4, height: 2)

    let field = NSTextField()
    /// Beside the field on the page, not in it: it hangs below.
    let list = ChordNameList()
    private(set) var isOpen = false
    private(set) var suggestions: [String] = []
    /// The suggestion ↓ went to; nil while the typed text itself will be saved.
    private(set) var chosen: Int? {
        didSet { list.chosen = chosen }
    }
    private var original = ""
    /// The page's place for the name, kept while the field grows with its text.
    private var center: CGFloat = 0
    private var pageBaseline: CGFloat = 0

    /// Saves the name; false when it was refused (the reason is in the status bar).
    var onSave: ((_ name: String, Next) -> Bool)?
    /// The text changed: gives the names to offer.
    var onType: ((String) -> [String])?
    /// It closed; true when the keyboard should go back to the tab.
    var onClose: ((Bool) -> Void)?

    init() {
        super.init(frame: .zero)
        isHidden = true
        list.isHidden = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .center
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel("Chord name")
        addSubview(field)
        list.onClick = { [weak self] index in self?.choose(index) }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// From the field's top edge to the line its letters stand on.
    var baseline: CGFloat { field.frame.minY + field.firstBaselineOffsetFromTop }

    /// Opens with the beat's name selected. `place` first.
    func open(name: String) {
        original = name
        field.stringValue = name
        offer([])
        isOpen = true
        isHidden = false
        fit()
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    /// Puts the letters' middle and baseline here on the page, at this size.
    func place(center: CGFloat, baseline: CGFloat, fontSize: CGFloat) {
        if field.font?.pointSize != fontSize {
            field.font =
                NSFont(name: "TimesNewRomanPS-BoldMT", size: fontSize)
                ?? .boldSystemFont(ofSize: fontSize)
        }
        self.center = center
        pageBaseline = baseline
        fit()
    }

    /// As wide as its text, and never off the page.
    private func fit() {
        guard let font = field.font else { return }
        let text = NSAttributedString(string: text, attributes: [.font: font])
        let height = field.intrinsicContentSize.height
        let width = max(font.pointSize * 2.6, text.size().width.rounded(.up) + 10)
        field.frame = NSRect(
            x: Self.padding.width, y: Self.padding.height, width: width, height: height)
        let size = NSSize(
            width: width + Self.padding.width * 2, height: height + Self.padding.height * 2)
        let page = superview?.bounds.width ?? .greatestFiniteMagnitude
        frame = NSRect(
            x: max(4, min(center - size.width / 2, page - 4 - size.width)),
            y: pageBaseline - baseline, width: size.width, height: size.height)
        placeList()
        needsDisplay = true
    }

    /// Under the field, or over it at the bottom of the window.
    private func placeList() {
        let size = list.fittingSize
        let page = superview?.bounds.width ?? .greatestFiniteMagnitude
        let visible = superview?.visibleRect ?? .zero
        let isLow = frame.maxY + 3 + size.height > visible.maxY
        let hasRoomAbove = frame.minY - 3 - size.height >= visible.minY
        list.frame = NSRect(
            x: max(4, min(frame.minX, page - 4 - size.width)),
            y: isLow && hasRoomAbove ? frame.minY - 3 - size.height : frame.maxY + 3,
            width: size.width, height: size.height)
    }

    private var text: String { field.currentEditor()?.string ?? field.stringValue }

    private func offer(_ names: [String]) {
        suggestions = names
        chosen = nil
        list.names = names
        list.isHidden = names.isEmpty
        placeList()
    }

    func close(returningKeyboard: Bool) {
        guard isOpen else { return }
        isOpen = false  // first: giving the keyboard back ends the field's editing
        isHidden = true
        offer([])
        onClose?(returningKeyboard)
    }

    var hasTyped: Bool { isOpen && text != original }

    /// ⌘Z: takes back what was typed; false when nothing was.
    func restore() -> Bool {
        guard hasTyped else { return false }
        field.stringValue = original
        offer([])
        fit()
        field.currentEditor()?.selectAll(nil)
        return true
    }

    /// Saves a suggestion.
    func choose(_ index: Int) {
        guard isOpen, suggestions.indices.contains(index) else { return }
        chosen = index
        save(.stay)
    }

    private func save(_ next: Next) {
        if onSave?(chosen.map { suggestions[$0] } ?? text, next) != true {
            field.currentEditor()?.selectAll(nil)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        offer(onType?(text) ?? [])
        fit()
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(insertNewline(_:)): save(.stay)
        case #selector(insertTab(_:)): save(.nextBeat)
        case #selector(insertBacktab(_:)): save(.previousBeat)
        case #selector(cancelOperation(_:)): close(returningKeyboard: true)
        case #selector(moveDown(_:)):
            if !suggestions.isEmpty {
                chosen = min(suggestions.count - 1, (chosen ?? -1) + 1)
            }
        case #selector(moveUp(_:)): chosen = chosen.flatMap { $0 > 0 ? $0 - 1 : nil }
        default: return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        close(returningKeyboard: false)
    }

    /// Clicks on its edge don't reach the tab behind it.
    override func mouseDown(with event: NSEvent) {}

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 4, yRadius: 4)
        NSColor.textBackgroundColor.setFill()
        box.fill()
        NSColor.controlAccentColor.setStroke()
        box.lineWidth = 1.5
        box.stroke()
    }
}

/// The names offered under the field.
final class ChordNameList: NSView {
    private static let rowHeight: CGFloat = 22
    private static let font = NSFont.systemFont(ofSize: 13)

    var names: [String] = [] {
        didSet {
            needsDisplay = true
            setAccessibilityLabel("Names in this song: " + names.joined(separator: ", "))
        }
    }
    var chosen: Int? {
        didSet { needsDisplay = true }
    }
    var onClick: ((Int) -> Void)?

    override var isFlipped: Bool { true }

    override var fittingSize: NSSize {
        let widest = names.map { ($0 as NSString).size(withAttributes: [.font: Self.font]).width }
        return NSSize(
            width: max(72, (widest.max() ?? 0).rounded(.up) + 28),
            height: CGFloat(names.count) * Self.rowHeight + 8)
    }

    private func row(_ index: Int) -> NSRect {
        NSRect(
            x: 4, y: 4 + CGFloat(index) * Self.rowHeight, width: bounds.width - 8,
            height: Self.rowHeight)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = names.indices.first(where: { row($0).contains(point) }) { onClick?(index) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        NSColor.windowBackgroundColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
        for (index, name) in names.enumerated() {
            let row = row(index)
            if index == chosen {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: row, xRadius: 4, yRadius: 4).fill()
            }
            let color: NSColor = index == chosen ? .alternateSelectedControlTextColor : .labelColor
            (name as NSString).draw(
                at: NSPoint(x: row.minX + 8, y: row.minY + 3),
                withAttributes: [.font: Self.font, .foregroundColor: color])
        }
    }
}

extension ScoreViewController {
    func connectChordField() {
        scoreView.addSubview(chordField)
        scoreView.addSubview(chordField.list)
        chordField.onType = { [weak self] text in
            guard let self else { return [] }
            clearMessage()
            return song.chordNames(startingWith: text)
        }
        chordField.onSave = { [weak self] name, next in
            self?.saveChordName(name, then: next) ?? false
        }
        chordField.onClose = { [weak self] returnsKeyboard in
            guard let self else { return }
            if returnsKeyboard { view.window?.makeFirstResponder(scoreView) }
            clearMessage()
        }
        scoreView.onLayOut = { [weak self] in
            guard let self, chordField.isOpen else { return }
            placeChordField()
        }
        scoreView.onDoubleClickChord = { [weak self] bar, tick in
            guard let self, finishLyrics() else { return }
            select(nil)
            cursor = cursorMap.cursor(
                bar: bar, tick: tick, string: cursor.string, voice: cursor.voice)
            openChordField()
        }
    }

    /// Where a name can go; the reason is in the status bar where it can't.
    func openChordField() {
        guard !refusesEdit() else { return }
        playback.pauseToEdit()
        select(nil)
        editor.stopTyping()
        if let message = editor.chordNameRefusal(at: cursor) {
            show(refusal: message)
            return
        }
        keepCursorInView()
        placeChordField()
        chordField.open(name: editor.chordName(at: cursor) ?? "")
        clearMessage()
    }

    func placeChordField() {
        guard let place = scoreView.chordNamePlace(at: cursor) else { return }
        chordField.place(
            center: place.x, baseline: place.y,
            fontSize: scoreView.layout.style.sectionFontSize * scoreView.zoom)
    }

    /// What the status bar says while a name is typed.
    var chordPrompt: String? {
        guard chordField.isOpen else { return nil }
        return "Chord name for bar \(cursor.bar + 1), beat \(cursorMap.beatNumber(at: cursor))"
            + " · Return saves · Tab saves and goes on · Esc changes nothing"
    }

    private func saveChordName(_ name: String, then next: ChordNameField.Next) -> Bool {
        guard !refusesEdit() else { return false }
        let outcome = editor.setChordName(name, at: cursor)
        if !outcome.changed, let message = outcome.message {
            show(refusal: message)
            return false
        }
        chordField.close(returningKeyboard: true)
        edit(outcome)
        guard next != .stay else { return true }
        let place = cursorMap.moved(cursor, next == .nextBeat ? .nextMoment : .previousMoment)
        if place != cursor {
            cursor = place
            openChordField()
        }
        return true
    }

    /// Note › Chord Name… (C).
    @objc func editChordName(_ sender: Any?) { openChordField() }

    /// Note › Convert Text Chords.
    @objc func convertTextChords(_ sender: Any?) {
        guard !refusesEdit() else { return }
        select(nil)
        edit(editor.convertTextChords(at: cursor))
    }

    /// Returns false for any other key.
    func handleChordKey(_ key: KeyStroke) -> Bool {
        guard key == KeyStroke(.character("c"), []) else { return false }
        openChordField()
        return true
    }

    /// Nil for other items.
    func validateChordItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(editChordName(_:)): !isTypingElsewhere
        case #selector(convertTextChords(_:)): editor.textChordCount > 0 && !isTypingElsewhere
        default: nil
        }
    }
}
