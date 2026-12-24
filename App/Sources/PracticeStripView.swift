import AppKit

/// The practice controls above the play bar (S5.5, C): tempo, loop, metronome and count-in. As it
/// narrows, "Tempo" and Normal go first; then the three groups take rows of their own.
final class PracticeStripView: NSView, NSTextFieldDelegate {
    /// What it shows. Bars count from 1.
    struct State: Equatable {
        var speed = 1.0
        /// The song's tempo at the place you are at.
        var bpm: Int?
        var isLooping = false
        var bars = 1...1
        var isMetronomeOn = false
        var countsIn = false
        /// How strongly it swings, in percent; nil in a song without swing.
        var swing: Int?
    }

    let speedSlider = NSSlider(
        value: 100, minValue: 25, maxValue: 150, target: nil, action: nil)
    let swingSlider = NSSlider(value: 100, minValue: 50, maxValue: 100, target: nil, action: nil)
    let percentField = NSTextField()
    let bpmField = NSTextField()
    let normalButton = NSButton(title: "Normal", target: nil, action: nil)
    let loopBox = NSButton(checkboxWithTitle: "Loop bar", target: nil, action: nil)
    let fromField = NSTextField()
    let toField = NSTextField()
    let metronomeBox = NSButton(checkboxWithTitle: "Metronome", target: nil, action: nil)
    let countInBox = NSButton(checkboxWithTitle: "Count-in", target: nil, action: nil)
    private let tempoLabel = NSTextField(labelWithString: "Tempo")
    private let swingLabel = NSTextField(labelWithString: "Swing")
    private let lightLabel = NSTextField(labelWithString: "light")
    private let fullLabel = NSTextField(labelWithString: "full")
    private let percentLabel = NSTextField(labelWithString: "%")
    private let bpmLabel = NSTextField(labelWithString: "♩ =")
    private let toLabel = NSTextField(labelWithString: "to")

    var onSpeed: ((Double) -> Void)?
    var onSwing: ((Int) -> Void)?
    var onBpm: ((Double) -> Void)?
    var onLoop: ((Bool) -> Void)?
    var onFirstBar: ((Int) -> Void)?
    var onLastBar: ((Int) -> Void)?
    var onMetronome: ((Bool) -> Void)?
    var onCountIn: ((Bool) -> Void)?
    /// Return or Esc in a field: the keyboard goes back to the tab.
    var onLeave: (() -> Void)?

    var state = State() {
        didSet {
            guard state != oldValue else { return }
            show(includingEdited: false)
            guard (state.swing == nil) != (oldValue.swing == nil) else { return }
            needsLayout = true
            superview?.needsLayout = true  // it may need another row
        }
    }
    private var separators: [CGFloat] = []
    /// Of the loop's box with each of its names.
    private var loopWidths = (short: CGFloat(0), long: CGFloat(0))

    override init(frame: NSRect) {
        super.init(frame: frame)
        let small = NSFont.systemFont(ofSize: 12)
        for label in [
            tempoLabel, swingLabel, lightLabel, fullLabel, percentLabel, bpmLabel, toLabel,
        ] { label.font = small }
        for field in fields {
            field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            field.controlSize = .small
            field.bezelStyle = .roundedBezel
            field.alignment = .center
            field.cell?.isScrollable = true
            field.delegate = self
        }
        for (field, next) in zip(fields, fields.dropFirst() + fields.prefix(1)) {
            field.nextKeyView = next
        }
        for button in [normalButton, loopBox, metronomeBox, countInBox] {
            button.font = small
            button.controlSize = .small
        }
        for control in [speedSlider, swingSlider, normalButton, loopBox, metronomeBox, countInBox]
            as [NSControl]
        {
            control.refusesFirstResponder = true  // the tab keeps the keyboard
            control.target = self
        }
        loopWidths.long = loopBox.fittingSize.width.rounded(.up)
        loopBox.title = "Loop"
        loopWidths.short = loopBox.fittingSize.width.rounded(.up)
        speedSlider.controlSize = .small
        speedSlider.action = #selector(slid)
        swingSlider.controlSize = .small
        swingSlider.action = #selector(swingSlid)
        for label in [lightLabel, fullLabel] { label.textColor = .secondaryLabelColor }
        normalButton.bezelStyle = .rounded
        normalButton.action = #selector(normalPressed)
        loopBox.action = #selector(loopPressed)
        metronomeBox.action = #selector(metronomePressed)
        countInBox.action = #selector(countInPressed)
        speedSlider.toolTip = "Slower (⌥[) or faster (⌥])"
        percentField.toolTip = "Tempo as a percentage of the song's, 25 to 150"
        bpmField.toolTip = "Crotchets per minute at the place you are at"
        normalButton.toolTip = "The song's own tempo (⌥0)"
        loopBox.toolTip = "Play these bars round and round (⌘L)"
        fromField.toolTip = "The loop's first bar"
        toField.toolTip = "The loop's last bar"
        metronomeBox.toolTip = "Click on every beat (⌥M)"
        countInBox.toolTip = "One bar of clicks when you press play (⌥C)"
        swingSlider.toolTip = "How strongly swung bars swing; full is as the sign says"
        swingSlider.setAccessibilityLabel("Swing, from light to full")
        speedSlider.setAccessibilityLabel("Tempo in percent")
        for (field, name) in zip(
            fields, ["Tempo in percent", "Tempo in bpm", "Loop from bar", "Loop to bar"])
        {
            field.setAccessibilityLabel(name)
        }
        for view in allGroups.flatMap(\.self) { addSubview(view) }
        setAccessibilityRole(.group)
        setAccessibilityLabel("Practice controls")
        show(includingEdited: true)
    }

    required init?(coder: NSCoder) { nil }

    private var fields: [NSTextField] { [percentField, bpmField, fromField, toField] }

    // MARK: Showing

    private func text(of field: NSTextField) -> String {
        switch field {
        case percentField: "\(Int((state.speed * 100).rounded()))"
        case bpmField: state.bpm.map { "\(Int((Double($0) * state.speed).rounded()))" } ?? "–"
        case fromField: "\(state.bars.lowerBound)"
        default: "\(state.bars.upperBound)"
        }
    }

    /// A field being typed in keeps what is typed.
    private func show(includingEdited: Bool) {
        for field in fields where includingEdited || field.currentEditor() == nil {
            let text = text(of: field)
            if field.stringValue != text { field.stringValue = text }
        }
        speedSlider.doubleValue = state.speed * 100
        swingSlider.doubleValue = Double(state.swing ?? 100)
        normalButton.isEnabled = state.speed != 1
        loopBox.state = state.isLooping ? .on : .off
        metronomeBox.state = state.isMetronomeOn ? .on : .off
        countInBox.state = state.countsIn ? .on : .off
        let color: NSColor = state.isLooping ? .labelColor : .secondaryLabelColor
        for view in [fromField, toField, toLabel] { view.textColor = color }
    }

    // MARK: Using it

    @objc private func slid() { onSpeed?((speedSlider.doubleValue / 5).rounded() / 20) }
    @objc private func swingSlid() {
        onSwing?(Int((swingSlider.doubleValue / 10).rounded()) * 10)
    }
    @objc private func normalPressed() { onSpeed?(1) }
    @objc private func loopPressed() { onLoop?(loopBox.state == .on) }
    @objc private func metronomePressed() { onMetronome?(metronomeBox.state == .on) }
    @objc private func countInPressed() { onCountIn?(countInBox.state == .on) }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let typed = field.stringValue.trimmingCharacters(in: CharacterSet(charactersIn: " %"))
        if typed != text(of: field), let number = Double(typed), number > 0, number < 1e6 {
            switch field {
            case percentField: onSpeed?(number / 100)
            case bpmField: onBpm?(number)
            case fromField: onFirstBar?(Int(number))
            default: onLastBar?(Int(number))
            }
        }
        show(includingEdited: true)
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): break
        case #selector(NSResponder.cancelOperation(_:)):
            control.abortEditing()
            show(includingEdited: true)
        default: return false
        }
        onLeave?()
        return true
    }

    // MARK: Layout

    private static let rowHeight: CGFloat = 35

    /// How much is shown.
    private struct Size {
        var isFull: Bool
        /// "Loop" instead of "Loop bar".
        var isShort = false
        var field: CGFloat = 38
        var slider: CGFloat
        /// Between a group and the line beside it.
        var gap: CGFloat

        static let all = [
            Size(isFull: true, slider: 110, gap: 14), Size(isFull: false, slider: 90, gap: 12),
            least,
        ]
        static let least = Size(isFull: false, isShort: true, field: 34, slider: 60, gap: 8)
    }

    /// Those shown: swing only in a song that has it.
    private var groups: [[NSView]] {
        allGroups.filter { state.swing != nil || $0.first !== swingLabel }
    }

    /// Tempo, swing, loop, clicks.
    private var allGroups: [[NSView]] {
        [
            [
                tempoLabel, speedSlider, percentField, percentLabel, bpmLabel, bpmField,
                normalButton,
            ],
            [swingLabel, lightLabel, swingSlider, fullLabel],
            [loopBox, fromField, toLabel, toField], [metronomeBox, countInBox],
        ]
    }

    private func pieces(of group: Int, _ size: Size) -> [(view: NSView, width: CGFloat)] {
        groups[group].compactMap { view in
            switch view {
            case tempoLabel, normalButton, lightLabel, fullLabel:
                size.isFull ? (view, view.fittingSize.width.rounded(.up)) : nil
            case speedSlider: (view, size.slider)
            case swingSlider: (view, (size.slider * 0.7).rounded())
            case loopBox: (view, size.isShort ? loopWidths.short : loopWidths.long)
            case is NSTextField where fields.contains { $0 === view }: (view, size.field)
            // A little more room before the next box.
            case metronomeBox: (view, view.fittingSize.width.rounded(.up) + size.gap / 2)
            default: (view, view.fittingSize.width.rounded(.up))
            }
        }
    }

    private static let space: CGFloat = 5

    private func width(of groups: [Int], _ size: Size) -> CGFloat {
        let inside = groups.map { group in
            let pieces = pieces(of: group, size)
            return pieces.map(\.width).reduce(0, +) + CGFloat(pieces.count - 1) * Self.space
        }
        return inside.reduce(0, +) + CGFloat(2 * groups.count) * size.gap
    }

    private func rows(forWidth width: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [[]]
        for group in groups.indices {
            let longer = (rows.last ?? []) + [group]
            if longer.count == 1 || self.width(of: longer, .least) <= width {
                rows[rows.count - 1] = longer
            } else {
                rows.append([group])
            }
        }
        return rows
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        CGFloat(rows(forWidth: width).count) * Self.rowHeight + 1
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let rows = rows(forWidth: bounds.width)
        let size =
            Size.all.first { size in rows.allSatisfy { width(of: $0, size) <= bounds.width } }
            ?? .least
        for view in [swingLabel, swingSlider] { view.isHidden = state.swing == nil }
        for view in [lightLabel, fullLabel] {
            view.isHidden = state.swing == nil || !size.isFull
        }
        tempoLabel.isHidden = !size.isFull
        normalButton.isHidden = !size.isFull
        loopBox.title = size.isShort ? "Loop" : "Loop bar"
        separators = []
        for (row, groups) in rows.enumerated() {
            let middle = bounds.maxY - 1 - Self.rowHeight * (CGFloat(row) + 0.5)
            var x: CGFloat = 0
            for group in groups {
                if x > 0 { separators.append(x) }
                x += size.gap
                for (view, width) in pieces(of: group, size) {
                    let height = view.fittingSize.height
                    view.frame = NSRect(
                        x: x, y: (middle - height / 2).rounded(), width: width, height: height)
                    x += width + Self.space
                }
                x += size.gap - Self.space
            }
        }
        // Only for the usual single row.
        if rows.count > 1 { separators = [] }
        needsDisplay = true
    }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.minX, y: bounds.maxY - 1, width: bounds.width, height: 1)
            .fill(using: .sourceOver)
        for x in separators {
            NSRect(x: x.rounded(), y: bounds.midY - 9, width: 1, height: 18)
                .fill(using: .sourceOver)
        }
    }
}

/// Opens the strip. A dot says that something in it is on; with little room it is a metronome.
final class PracticeButton: NSButton {
    static let width: CGFloat = 96
    static let smallWidth: CGFloat = 34

    var isOpen = false {
        didSet { if isOpen != oldValue { needsDisplay = true } }
    }
    var hasDot = false {
        didSet {
            guard hasDot != oldValue else { return }
            setAccessibilityLabel(hasDot ? "Practice, something is on" : "Practice")
            needsDisplay = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        title = "Practice"
        isBordered = false
        refusesFirstResponder = true
        toolTip = "Tempo, loop, metronome and count-in"
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor.controlAccentColor
        if isOpen || isHighlighted {
            accent.withAlphaComponent(isHighlighted ? 0.24 : 0.14).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let color: NSColor = isOpen ? accent : .labelColor
        let isSmall = bounds.width < Self.width
        if isSmall {
            draw(symbol: "metronome", size: 14, color: color, at: bounds.midX)
        } else {
            let words = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                    .foregroundColor: color,
                ])
            let size = words.size()
            words.draw(at: NSPoint(x: 20, y: (bounds.midY - size.height / 2).rounded()))
            draw(
                symbol: isOpen ? "chevron.down" : "chevron.up", size: 9, color: color,
                at: bounds.maxX - 13)
        }
        if hasDot {
            accent.setFill()
            let dot =
                isSmall
                ? NSRect(x: bounds.maxX - 8, y: 3, width: 6, height: 6)
                : NSRect(x: 8, y: bounds.midY - 3, width: 6, height: 6)
            NSBezierPath(ovalIn: dot).fill()
        }
    }

    private func draw(symbol: String, size: CGFloat, color: NSColor, at x: CGFloat) {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(look)
        else { return }
        image.draw(
            in: NSRect(
                x: x - image.size.width / 2, y: bounds.midY - image.size.height / 2,
                width: image.size.width, height: image.size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
