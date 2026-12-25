import AppKit
import TabKit

/// The small box for the track's tuning and capo (S3.8, 1a): ready-made tunings, every string and
/// the capo. Each press changes the song at once and is one undo step. The box itself has the
/// keyboard: ↑ ↓ choose a row, ← → change it, Return, Esc or a click elsewhere closes it.
final class TuningBox: NSView {
    static let size = NSSize(width: 212, height: 314)
    /// The strings' rows are 6 (the thickest) to 1.
    static let capoRow = 0
    private static let rowOrder = [6, 5, 4, 3, 2, 1, capoRow]
    private static let rowNames = ["Capo", "1st", "2nd", "3rd", "4th", "5th", "6th"]

    private(set) var isOpen = false
    private(set) var presetButtons: [PanelButton] = []
    private(set) var minusButtons: [Int: NSButton] = [:]
    private(set) var plusButtons: [Int: NSButton] = [:]
    private(set) var valueLabels: [Int: NSTextField] = [:]
    /// The row ← and → change.
    private(set) var selectedRow = 6 {
        didSet { needsDisplay = true }
    }
    private var rowFrames: [Int: NSRect] = [:]
    private var settings = TrackSettings(pitches: [], capo: 0)

    /// The open strings' pitches, lowest string first.
    var onTuning: (([Int]) -> Void)?
    var onCapo: ((Int) -> Void)?
    /// The box closed; true when the keyboard should go back to the tab.
    var onClose: ((Bool) -> Void)?
    /// ⌘ keys, such as ⌘Z, go to the tab.
    var onKey: ((KeyStroke) -> Bool)?

    init() {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        isHidden = true
        setAccessibilityRole(.group)
        setAccessibilityLabel("Tuning and capo")
        var y: CGFloat = 8
        func heading(_ text: String) {
            let label = BarPanelRow.small(text)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.frame = NSRect(x: 14, y: y, width: Self.size.width - 24, height: 15)
            addSubview(label)
            y += 16
        }
        heading("Tuning")
        for preset in TuningPreset.all {
            let button = PanelButton(preset.name) { [weak self] in
                self?.onTuning?(preset.pitches)
                self?.showSettings()  // a press on the one that is on leaves it on
            }
            button.isListItem = true
            button.frame = NSRect(x: 8, y: y, width: Self.size.width - 16, height: 18)
            presetButtons.append(button)
            addSubview(button)
            y += 18
        }
        y += 4
        heading("Each string")
        for row in Self.rowOrder {
            if row == Self.capoRow {
                let line = NSBox()
                line.boxType = .separator
                line.frame = NSRect(x: 14, y: y + 2, width: Self.size.width - 28, height: 1)
                addSubview(line)
                y += 5
            }
            addRow(row, y: y)
            y += 19
        }
        shadow = NSShadow()
        shadow?.shadowBlurRadius = 14
        shadow?.shadowOffset = NSSize(width: 0, height: -4)
        shadow?.shadowColor = .black.withAlphaComponent(0.25)
    }

    required init?(coder: NSCoder) { nil }

    private func addRow(_ row: Int, y: CGFloat) {
        let name = Self.rowNames[row]
        let spoken = row == Self.capoRow ? "Capo" : "\(name) string"
        rowFrames[row] = NSRect(x: 8, y: y, width: Self.size.width - 16, height: 19)
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 12)
        label.frame = NSRect(x: 14, y: y + 2, width: 60, height: 16)
        let value = NSTextField(labelWithString: "")
        value.font = .systemFont(ofSize: 12, weight: .medium)
        value.alignment = .center
        value.frame = NSRect(x: 138, y: y + 2, width: 38, height: 16)
        value.setAccessibilityLabel(spoken)
        valueLabels[row] = value
        for (sign, step, x) in [("−", -1, CGFloat(112)), ("+", 1, 176)] {
            let button = StepButton(sign, label: "\(spoken) \(step < 0 ? "down" : "up")") {
                [weak self] in
                self?.selectedRow = row
                self?.change(row, by: step)
            }
            button.frame = NSRect(x: x, y: y + 1, width: 24, height: 17)
            if step < 0 { minusButtons[row] = button } else { plusButtons[row] = button }
            addSubview(button)
        }
        addSubview(label)
        addSubview(value)
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: What it shows

    func show(_ settings: TrackSettings) {
        self.settings = settings
        showSettings()
    }

    private func showSettings() {
        let count = settings.pitches.count
        for (preset, button) in zip(TuningPreset.all, presetButtons) {
            button.state = preset.pitches == settings.pitches ? .on : .off
            button.isEnabled = preset.pitches.count == count
        }
        for string in 1...6 {
            let has = string <= count
            valueLabels[string]?.stringValue =
                has ? SongOverview.noteName(settings.pitches[count - string]) : "–"
            minusButtons[string]?.isEnabled = has
            plusButtons[string]?.isEnabled = has
        }
        valueLabels[Self.capoRow]?.stringValue = settings.capo == 0 ? "none" : "\(settings.capo)"
        minusButtons[Self.capoRow]?.isEnabled = settings.capo > 0
        plusButtons[Self.capoRow]?.isEnabled = settings.capo < NoteEditor.highestCapo
    }

    private func change(_ row: Int, by step: Int) {
        if row == Self.capoRow {
            let capo = settings.capo + step
            if (0...NoteEditor.highestCapo).contains(capo) { onCapo?(capo) }
        } else if row <= settings.pitches.count {
            var pitches = settings.pitches
            pitches[pitches.count - row] += step
            onTuning?(pitches)
        }
    }

    // MARK: Opening and closing

    func open(at row: Int) {
        selectedRow = row
        isOpen = true
        isHidden = false
        window?.makeFirstResponder(self)
    }

    func close(returningKeyboard: Bool) {
        guard isOpen else { return }
        isOpen = false  // first: giving the keyboard back closes the box too
        isHidden = true
        onClose?(returningKeyboard)
    }

    override func resignFirstResponder() -> Bool {
        close(returningKeyboard: false)
        return super.resignFirstResponder()
    }

    // MARK: Keys and drawing

    override func keyDown(with event: NSEvent) {
        guard let key = KeyStroke(event: event) else { return }
        if key.modifiers.contains(.command) {
            if onKey?(key) != true { super.keyDown(with: event) }
            return
        }
        guard key.modifiers.isEmpty else { return }
        let place = Self.rowOrder.firstIndex(of: selectedRow) ?? 0
        switch key.key {
        case .up: selectedRow = Self.rowOrder[max(0, place - 1)]
        case .down: selectedRow = Self.rowOrder[min(Self.rowOrder.count - 1, place + 1)]
        case .left: change(selectedRow, by: -1)
        case .right: change(selectedRow, by: 1)
        case .returnKey, .escape: close(returningKeyboard: true)
        default: break  // letters and numbers do nothing here
        }
    }

    /// A click on a row chooses it. Clicks on the box never reach the tab behind it.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let row = rowFrames.first(where: { $0.value.contains(point) })?.key {
            selectedRow = row
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor.windowBackgroundColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
        guard let row = rowFrames[selectedRow] else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: row, xRadius: 5, yRadius: 5).fill()
    }
}

/// − or + beside a string or the capo. The keyboard stays with the box.
private final class StepButton: NSButton {
    private let onPress: () -> Void

    init(_ sign: String, label: String, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        title = sign
        isBordered = false
        refusesFirstResponder = true
        target = self
        action = #selector(pressed)
        toolTip = label
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func pressed() { onPress() }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5)
        (isHighlighted ? NSColor.quaternaryLabelColor : .controlBackgroundColor).setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
        let sign = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: isEnabled ? NSColor.labelColor : .tertiaryLabelColor,
            ])
        let size = sign.size()
        sign.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

/// Lies over the sidebar's tuning line, with a faint outline to show it can be pressed.
final class TuningLineButton: NSButton {
    private var isPointedAt = false {
        didSet { if isPointedAt != oldValue { needsDisplay = true } }
    }

    init() {
        super.init(frame: .zero)
        title = ""
        isBordered = false
        refusesFirstResponder = true
        toolTip = "Change the tuning and capo"
        setAccessibilityLabel("Tuning and capo")
    }

    required init?(coder: NSCoder) { nil }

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
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        if isPointedAt || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.12 : 0.06).setFill()
            box.fill()
        }
        NSColor.separatorColor.setStroke()
        box.stroke()
    }
}

extension ScoreViewController {
    func connectTuningBox() {
        tuningBox.onTuning = { [weak self] pitches in
            guard let self else { return }
            edit(editor.setTuning(pitches, at: cursor))
        }
        tuningBox.onCapo = { [weak self] fret in
            guard let self else { return }
            edit(editor.setCapo(fret, at: cursor))
        }
        tuningBox.onKey = { [weak self] key in self?.handle(key) ?? false }
        tuningBox.onClose = { [weak self] returnsKeyboard in
            guard let self, returnsKeyboard else { return }
            view.window?.makeFirstResponder(scoreView)
        }
    }

    /// The sidebar's tuning line opens the box, or closes it.
    func toggleTuningBox() {
        if tuningBox.isOpen {
            tuningBox.close(returningKeyboard: true)
        } else {
            openTuningBox(at: 6)
        }
    }

    /// Technique › Tuning… and Capo…; the tag is the row to start on.
    @objc func showTuningBox(_ sender: NSMenuItem) { openTuningBox(at: sender.tag) }

    func openTuningBox(at row: Int) {
        guard !refusesEdit() else { return }
        playback.pauseToEdit()
        stopAsking()
        tuningBox.show(editor.trackSettings)
        placeTuningBox()
        tuningBox.open(at: row)
    }

    /// Beside the sidebar's tuning line, or as near as the page has room.
    func placeTuningBox() {
        let room = scrollView.frame.insetBy(dx: 8, dy: 8)
        let size = TuningBox.size
        var top = room.maxY
        if let line = tuningLine?(), !line.isHiddenOrHasHiddenAncestor {
            top = min(top, view.convert(line.bounds, from: line).maxY)
        }
        tuningBox.frame = NSRect(
            x: room.minX, y: max(room.minY, top - size.height), width: size.width,
            height: size.height)
    }
}
