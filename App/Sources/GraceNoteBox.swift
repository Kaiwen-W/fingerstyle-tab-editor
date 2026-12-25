import AppKit
import TabKit

/// The small box ⇧G opens by the note (S3.7, 3b): the grace note's fret and how it joins. Return
/// adds it, Esc or a click elsewhere closes the box. ↑ and ↓ choose how it joins, so the hands
/// can stay on the keyboard.
final class GraceNoteBox: NSView, NSTextFieldDelegate {
    static let size = NSSize(width: 252, height: 122)
    static let joins: [GraceJoin] = [.hammer, .slide, .plain]

    let fretField = NSTextField()
    let joinSwitch = VoiceSwitch(
        ["Hammer-on", "Slide", "Plain"], segmentWidth: 74, label: "Joins by",
        toolTip: "How the grace note joins its note (↑ ↓)")
    let addButton = NSButton(title: "Add", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let fretLabel = NSTextField(labelWithString: "Grace note, fret")
    private let joinLabel = BarPanelRow.small("Joins by")
    private let hint = BarPanelRow.small("↑ ↓ join")

    private(set) var isOpen = false
    /// Adds the grace note; false when it was refused (the reason is in the status bar).
    var onAdd: ((_ fret: Int?, GraceJoin) -> Bool)?
    /// The box closed; true when the keyboard should go back to the tab.
    var onClose: ((Bool) -> Void)?

    init() {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        isHidden = true
        fretLabel.font = .systemFont(ofSize: 13)
        fretField.alignment = .center
        fretField.delegate = self
        fretField.setAccessibilityLabel("Grace note’s fret")
        for button in [addButton, cancelButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.refusesFirstResponder = true
            button.target = self
        }
        addButton.action = #selector(add)
        addButton.bezelColor = .controlAccentColor
        cancelButton.action = #selector(cancel)
        for view in [
            fretLabel, fretField, joinLabel, joinSwitch, hint, cancelButton, addButton,
        ] as [NSView] { addSubview(view) }
        fretLabel.frame = NSRect(x: 14, y: 14, width: 110, height: 18)
        fretField.frame = NSRect(x: 128, y: 11, width: 44, height: 22)
        joinLabel.frame = NSRect(x: 14, y: 42, width: 200, height: 15)
        joinSwitch.frame = NSRect(x: 13, y: 60, width: 226, height: 20)
        hint.frame = NSRect(x: 14, y: 95, width: 70, height: 15)
        cancelButton.frame = NSRect(x: 106, y: 91, width: 66, height: 22)
        addButton.frame = NSRect(x: 176, y: 91, width: 62, height: 22)
        shadow = NSShadow()
        shadow?.shadowBlurRadius = 14
        shadow?.shadowOffset = NSSize(width: 0, height: -4)
        shadow?.shadowColor = .black.withAlphaComponent(0.25)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    func open() {
        fretField.stringValue = ""
        joinSwitch.selectedSegment = 0
        isOpen = true
        isHidden = false
        window?.makeFirstResponder(fretField)
    }

    func close(returningKeyboard: Bool) {
        guard isOpen else { return }
        isOpen = false  // first: giving the keyboard back ends the field's editing
        isHidden = true
        onClose?(returningKeyboard)
    }

    @objc private func add() {
        let text = fretField.currentEditor()?.string ?? fretField.stringValue
        let fret = Int(text.trimmingCharacters(in: .whitespaces))
        let join = Self.joins[max(0, joinSwitch.selectedSegment)]
        if onAdd?(fret, join) == true {
            close(returningKeyboard: true)
        } else {
            fretField.currentEditor()?.selectAll(nil)
        }
    }

    @objc private func cancel() { close(returningKeyboard: true) }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(insertNewline(_:)): add()
        case #selector(cancelOperation(_:)): cancel()
        case #selector(moveDown(_:)):
            joinSwitch.selectedSegment = min(Self.joins.count - 1, joinSwitch.selectedSegment + 1)
        case #selector(moveUp(_:)):
            joinSwitch.selectedSegment = max(0, joinSwitch.selectedSegment - 1)
        default: return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        close(returningKeyboard: false)
    }

    /// Clicks on the box itself don't reach the tab behind it.
    override func mouseDown(with event: NSEvent) {}

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor.windowBackgroundColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
    }
}

extension ScoreViewController {
    func openGraceBox() {
        guard !refusesEdit() else { return }
        playback.pauseToEdit()
        placeGraceBox()
        graceBox.open()
    }

    /// Under the note's strings, or above them when there is no room; always on the page.
    func placeGraceBox() {
        guard let slot = scoreView.cursorFrame, let staff = scoreView.cursorStaffFrame else {
            return
        }
        let note = view.convert(slot, from: scoreView)
        let strings = view.convert(staff, from: scoreView)
        let room = scrollView.frame.insetBy(dx: 8, dy: 8)
        let size = GraceNoteBox.size
        var y = strings.minY - 14 - size.height
        if y < room.minY { y = strings.maxY + 14 }
        graceBox.frame = NSRect(
            x: min(
                max(note.midX - size.width / 2, room.minX), max(room.minX, room.maxX - size.width)),
            y: min(max(y, room.minY), max(room.minY, room.maxY - size.height)), width: size.width,
            height: size.height)
    }

    func addGrace(fret: Int?, join: GraceJoin) -> Bool {
        let outcome = editor.setGrace(fret: fret ?? -1, join: join, at: cursor)
        edit(outcome)
        return !isLocked && outcome.message == nil
    }
}
