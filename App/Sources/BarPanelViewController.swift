import AppKit
import TabKit

/// The Bar half of the panel (S3.5, option B): every setting of the cursor's bar. It follows the cursor. Ticks and lists act at once; numbers on Return or when
/// the field is left. Return and Esc go back to the tab.
final class BarPanelViewController: NSViewController, NSTextFieldDelegate {
    enum Row: CaseIterable {
        case sectionName, timeSignature, key, tempo, feel, repeats, endings, directions, barLine
    }

    /// What a control asks for.
    enum Edit {
        case sectionName(String)
        case timeSignature(beats: Int, unit: Int)
        case key(sharps: Int, isMinor: Bool)
        case tempo(Int?)
        case feel(Feel, FeelReach)
        case repeatStart(Bool)
        case repeatEnd(times: Int?)
        case ending(Int, Bool)
        case direction(SongDirection, Bool)
        case doubleBar(Bool)
        case insertBar(after: Bool)
        case deleteBar
    }

    /// Whole bars selected on the tab: a feel is then for them. `feel` is nil when they differ.
    struct SelectedBars: Equatable {
        var bars: ClosedRange<Int>
        var feel: Feel?
    }

    static let width: CGFloat = 244
    /// The ten most used are buttons; the others are under More.
    private static let commonDirections: [[SongDirection]] = [
        [.segno, .coda, .fine], [.toCoda, .daCapo, .dalSegno],
        [.daCapoAlCoda, .daCapoAlFine], [.dalSegnoAlCoda, .dalSegnoAlFine],
    ]

    let titleLabel = BarPanelRow.small("")
    let detailLabel = BarPanelRow.small("")
    let nameField = NSTextField()
    let beatsField = NSTextField()
    let unitField = NSTextField()
    let signatureNote = BarPanelRow.small("")
    let keyPopUp = BarPanelPopUp()
    let tempoField = NSTextField()
    let tempoNote = BarPanelRow.small("")
    /// The three signs (S8.2, B).
    let feelButtons = Dictionary(
        uniqueKeysWithValues: Feel.allCases.map { ($0, FeelButton($0)) })
    let feelNote = BarPanelRow.small("")
    /// How far the next sign that is chosen goes on.
    let reachPopUp = BarPanelPopUp()
    let reachLabel = BarPanelRow.small("How far, for the next sign")
    let repeatStartBox = BarPanelButton(
        checkboxWithTitle: "Starts here", target: nil, action: nil)
    let repeatEndBox = BarPanelButton(checkboxWithTitle: "Ends here", target: nil, action: nil)
    let timesField = NSTextField()
    let endingBoxes = ["1st", "2nd", "3rd"].map {
        BarPanelButton(checkboxWithTitle: $0, target: nil, action: nil)
    }
    /// Says which directions the bar has; opens and closes the choice.
    let directionsButton = BarPanelButton()
    /// The rarer ones are never shown as buttons: the More list presses them.
    private(set) var directionButtons: [SongDirection: BarPanelButton] = [:]
    private let moreDirections = BarPanelPopUp(frame: .zero, pullsDown: true)
    private let directionChoice = NSStackView()
    let doubleBarBox = BarPanelButton(checkboxWithTitle: "Double bar", target: nil, action: nil)
    let insertBeforeButton = BarPanelButton(title: "Insert Before", target: nil, action: nil)
    let insertAfterButton = BarPanelButton(title: "Insert After", target: nil, action: nil)
    let deleteButton = BarPanelButton(title: "Delete Bar", target: nil, action: nil)
    /// Closes the whole panel, which puts it beside Note | Bar.
    let closeButton = NSButton()

    /// Makes the edit; returns false when it was refused.
    var onEdit: ((Edit) -> Bool)?
    /// Gives the keyboard back to the tab.
    var onLeave: (() -> Void)?
    var onClose: (() -> Void)?
    /// The keys that go to another row, or false.
    var onKey: ((KeyStroke) -> Bool)?

    private(set) var focusedRow: Row? {
        didSet {
            for (row, view) in rows { view.isFocused = row == focusedRow }
            if focusedRow == .directions { directionChoice.isHidden = false }
        }
    }
    private(set) var settings: BarSettings?
    private var selected: SelectedBars?
    private var rows: [Row: BarPanelRow] = [:]
    /// True while a field's text is put back, so leaving it doesn't apply what was typed.
    private var isCancelling = false

    // MARK: Showing a bar

    func show(_ settings: BarSettings, selected: SelectedBars? = nil) {
        guard settings != self.settings || selected != self.selected else { return }
        (self.settings, self.selected) = (settings, selected)
        refresh()
    }

    /// Puts every control back to what the song says.
    private func refresh() {
        guard let settings else { return }
        titleLabel.stringValue = "Bar \(settings.bar + 1)"
        detailLabel.stringValue =
            "of \(settings.barCount)" + (settings.trackCount > 1 ? " · all tracks" : "")
        func note(_ changes: Bool) -> String {
            settings.bar == 0 ? "start of the song" : changes ? "changes here" : "no change"
        }
        nameField.stringValue = settings.sectionName ?? ""
        beatsField.stringValue = "\(settings.beatsPerBar)"
        unitField.stringValue = "\(settings.beatUnit)"
        signatureNote.stringValue = note(settings.timeSignatureChangesHere)
        keyPopUp.selectItem(
            withTag: Self.tag(sharps: settings.keySharps, isMinor: settings.keyIsMinor))
        tempoField.stringValue = "\(settings.tempo)"
        tempoNote.stringValue = note(settings.tempoChangesHere)
        let feel = selected.map(\.feel) ?? settings.feel
        for (own, button) in feelButtons { button.state = own == feel ? .on : .off }
        if let bars = selected?.bars {
            let (first, last) = (bars.lowerBound + 1, bars.upperBound + 1)
            feelNote.stringValue =
                (first == last ? "Bar \(first): " : "Bars \(first) to \(last): ")
                + (feel?.title.lowercased() ?? "not all the same")
        } else {
            feelNote.stringValue = "\(settings.feel.title), \(note(settings.feelChangesHere))"
        }
        reachPopUp.isEnabled = selected == nil
        reachLabel.textColor = selected == nil ? .secondaryLabelColor : .tertiaryLabelColor
        repeatStartBox.state = settings.repeatStarts ? .on : .off
        repeatEndBox.state = settings.repeatTimes != nil ? .on : .off
        timesField.stringValue = "\(settings.repeatTimes ?? 2)"
        for (index, box) in endingBoxes.enumerated() {
            box.state = settings.endings.contains(index + 1) ? .on : .off
        }
        let names = settings.directions.map(\.title).joined(separator: ", ")
        directionsButton.title = names.isEmpty ? "None" : names
        for (direction, button) in directionButtons {
            let isOn = settings.directions.contains(direction)
            button.state = isOn ? .on : .off
            button.title = (isOn ? "✓ " : "") + direction.title
        }
        for item in moreDirections.itemArray.dropFirst() {
            item.state =
                settings.directions.contains { $0.rawValue == item.tag } ? .on : .off
        }
        doubleBarBox.state = settings.hasDoubleBar ? .on : .off
        deleteButton.isEnabled = settings.barCount > 1
    }

    /// Gives the keyboard to a row's first control.
    func focus(_ row: Row) {
        guard let window = view.window else { return }
        if row == .directions { directionChoice.isHidden = false }
        view.layoutSubtreeIfNeeded()
        let control: NSView
        switch row {
        case .sectionName: control = nameField
        case .timeSignature: control = beatsField
        case .key: control = keyPopUp
        case .tempo: control = tempoField
        case .feel: control = feelButtons[settings?.feel ?? .straight] ?? reachPopUp
        case .repeats: control = timesField
        case .endings: control = endingBoxes[0]
        case .directions: control = directionButtons[.segno] ?? directionsButton
        case .barLine: control = doubleBarBox
        }
        window.makeFirstResponder(control)
        focusedRow = row
        rows[row].map { _ = $0.scrollToVisible($0.bounds) }
    }

    // MARK: Editing

    private func send(_ edit: Edit) -> Bool {
        let isDone = onEdit?(edit) ?? false
        if !isDone { refresh() }  // a tick that was refused goes back
        return isDone
    }

    /// Applies what is typed in a field. `isReturn`: Return was pressed, so the number of times
    /// makes a repeat end even if it still says 2. False when it was refused.
    private func apply(_ field: NSTextField, isReturn: Bool) -> Bool {
        guard let settings, let onEdit else { return true }
        func number(_ field: NSTextField) -> Int {
            Int(field.stringValue.trimmingCharacters(in: .whitespaces)) ?? 0
        }
        switch field {
        case nameField:
            guard field.stringValue != settings.sectionName ?? "" else { return true }
            return onEdit(.sectionName(field.stringValue))
        case beatsField, unitField:
            var (beats, unit) = (number(beatsField), number(unitField))
            // "3/4" typed in one go.
            let parts = beatsField.stringValue.split(
                separator: "/", omittingEmptySubsequences: false)
            if parts.count == 2 {
                beats = Int(parts[0].trimmingCharacters(in: .whitespaces)) ?? 0
                unit = Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
            guard (beats, unit) != (settings.beatsPerBar, settings.beatUnit) else { return true }
            return onEdit(.timeSignature(beats: beats, unit: unit))
        case tempoField:
            if tempoField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty {
                return onEdit(.tempo(nil))
            }
            guard number(tempoField) != settings.tempo else { return true }
            return onEdit(.tempo(number(tempoField)))
        case timesField:
            let times = number(timesField)
            guard isReturn ? times != settings.repeatTimes : times != settings.repeatTimes ?? 2
            else { return true }
            return onEdit(.repeatEnd(times: times))
        default: return true
        }
    }

    private func row(of field: NSTextField) -> Row {
        switch field {
        case nameField: .sectionName
        case tempoField: .tempo
        case timesField: .repeats
        default: .timeSignature
        }
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        focusedRow = row(of: field)
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
    ) -> Bool {
        guard let field = control as? NSTextField else { return false }
        switch commandSelector {
        case #selector(insertNewline(_:)):
            field.stringValue = textView.string
            guard apply(field, isReturn: true) else {
                textView.selectAll(nil)  // the reason is in the status bar; type it again
                return true
            }
            cancelAndLeave()
        case #selector(cancelOperation(_:)): cancelAndLeave()
        default: return false
        }
        return true
    }

    private func cancelAndLeave() {
        isCancelling = true
        onLeave?()
        isCancelling = false
        refresh()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        focusedRow = nil
        guard !isCancelling else { return }
        // Tab from the beats to the unit (or back) is still the same time signature.
        let movement = notification.userInfo?["NSTextMovement"] as? Int
        if (field === beatsField && movement == NSTextMovement.tab.rawValue)
            || (field === unitField && movement == NSTextMovement.backtab.rawValue)
        {
            focusedRow = .timeSignature
            return
        }
        // A name is saved by Return or Tab; clicking elsewhere leaves it as it was.
        let isTab =
            movement == NSTextMovement.tab.rawValue || movement == NSTextMovement.backtab.rawValue
        if field !== nameField || isTab { _ = apply(field, isReturn: false) }
        refresh()
    }

    @objc private func feelChosen(_ sender: NSButton) {
        guard let feel = feelButtons.first(where: { $0.value === sender })?.key else { return }
        let reach = FeelReach(rawValue: reachPopUp.selectedTag()) ?? .untilNextChange
        _ = send(.feel(feel, reach))
        refresh()  // pressing the one that is on leaves it on
    }

    @objc private func keyChosen() {
        guard let item = keyPopUp.selectedItem else { return }
        _ = send(.key(sharps: item.tag / 2 - 7, isMinor: item.tag % 2 == 1))
    }

    private static func tag(sharps: Int, isMinor: Bool) -> Int {
        (sharps + 7) * 2 + (isMinor ? 1 : 0)
    }

    @objc private func boxClicked(_ sender: NSButton) {
        let isOn = sender.state == .on
        switch sender {
        case repeatStartBox: _ = send(.repeatStart(isOn))
        case repeatEndBox:
            _ = send(.repeatEnd(times: isOn ? Int(timesField.stringValue) ?? 2 : nil))
        case doubleBarBox: _ = send(.doubleBar(isOn))
        case insertBeforeButton: _ = send(.insertBar(after: false))
        case insertAfterButton: _ = send(.insertBar(after: true))
        case deleteButton: _ = send(.deleteBar)
        default:
            if let index = endingBoxes.firstIndex(where: { $0 === sender }) {
                _ = send(.ending(index + 1, isOn))
            } else if let direction = directionButtons.first(where: { $0.value === sender })?.key {
                _ = send(.direction(direction, isOn))
            }
        }
    }

    @objc private func moreDirectionChosen(_ sender: NSMenuItem) {
        guard let direction = SongDirection(rawValue: sender.tag) else { return }
        _ = send(.direction(direction, sender.state != .on))
    }

    @objc private func toggleDirectionChoice() {
        directionChoice.isHidden.toggle()
    }

    @objc private func close() { onClose?() }

    // MARK: Building the panel

    override func loadView() {
        closeButton.image = NSImage(
            systemSymbolName: "xmark", accessibilityDescription: "Hide Panel")
        closeButton.isBordered = false
        closeButton.toolTip = "Hide Panel"
        closeButton.target = self
        closeButton.action = #selector(close)

        for (field, name) in [
            (beatsField, "Beats in the bar"), (unitField, "Beat unit"),
            (tempoField, "Crotchets a minute"), (timesField, "Times played"),
        ] {
            field.alignment = .center
            field.delegate = self
            field.setAccessibilityLabel(name)
            field.widthAnchor.constraint(equalToConstant: field === tempoField ? 48 : 36)
                .isActive = true
        }
        nameField.delegate = self
        nameField.placeholderString = "None"
        nameField.setAccessibilityLabel("Section name")
        nameField.usesSingleLineMode = true
        nameField.cell?.isScrollable = true
        for note in [signatureNote, tempoNote] {
            // The first to give way when the panel is made narrower.
            note.lineBreakMode = .byTruncatingTail
            note.setContentCompressionResistancePriority(.init(100), for: .horizontal)
        }
        fillKeys()
        buildDirections()
        for button in feelButtons.values {
            button.target = self
            button.action = #selector(feelChosen)
        }
        for reach in FeelReach.allCases {
            reachPopUp.menu?.addItem(withTitle: reach.title, action: nil, keyEquivalent: "").tag =
                reach.rawValue
        }
        reachPopUp.setAccessibilityLabel("How far the feel goes on")
        for button in [
            repeatStartBox, repeatEndBox, doubleBarBox, insertBeforeButton, insertAfterButton,
            deleteButton,
        ] + endingBoxes + directionButtons.values {
            button.target = self
            button.action = #selector(boxClicked)
        }
        for button in [insertBeforeButton, insertAfterButton, deleteButton] {
            button.bezelStyle = .rounded
            button.controlSize = .small
        }
        for box in endingBoxes {
            box.onDigit = { [weak self] digit in
                guard let self, endingBoxes.indices.contains(digit - 1) else { return }
                endingBoxes[digit - 1].performClick(nil)
            }
        }

        typealias R = BarPanelRow
        let label = { (text: String) in NSTextField(labelWithString: text) }
        rows = [
            .sectionName: R("Section name", keys: "⌥B", [nameField]),
            .timeSignature: R(
                "Time signature", keys: "⌘T",
                [R.line([beatsField, label("/"), unitField, signatureNote])]),
            .key: R("Key signature", keys: "⌘K", [keyPopUp]),
            .tempo: R("Tempo", keys: "⇧⌘T", [R.line([label("♩ ="), tempoField, tempoNote])]),
            .feel: R(
                "Feel", keys: "",
                [
                    R.line(Feel.allCases.compactMap { feelButtons[$0] }, spacing: 5), feelNote,
                    reachLabel, reachPopUp,
                ]),
            .repeats: R(
                "Repeat", keys: "⌘[  ⌘]  ⇧⌘]",
                [repeatStartBox, R.line([repeatEndBox, timesField, label("times")])]),
            .endings: R("Ending", keys: "⌘E", [R.line(endingBoxes)]),
            .directions: R("Directions", keys: "⌘D", [directionsButton, directionChoice]),
            .barLine: R("Bar line", keys: "⇧⌘D", [doubleBarBox]),
        ]
        connect(keyPopUp, to: .key)
        for button in feelButtons.values { connect(button, to: .feel) }
        connect(reachPopUp, to: .feel)
        for box in [repeatStartBox, repeatEndBox] { connect(box, to: .repeats) }
        for box in endingBoxes { connect(box, to: .endings) }
        for button in [directionsButton] + directionButtons.values {
            connect(button, to: .directions)
        }
        connect(moreDirections, to: .directions)
        connect(doubleBarBox, to: .barLine)
        for button in [insertBeforeButton, insertAfterButton, deleteButton] {
            connect(button, to: nil)
        }
        lay(out: Row.allCases.compactMap { rows[$0] })
        setTabOrder()
    }

    /// Tab goes down the panel, then back to the top.
    private func setTabOrder() {
        let common = Self.commonDirections.joined().compactMap { directionButtons[$0] }
        let order: [NSView] =
            [
                nameField, beatsField, unitField, keyPopUp, tempoField,
            ] + Feel.allCases.compactMap { feelButtons[$0] }
            + [reachPopUp, repeatStartBox, repeatEndBox, timesField]
            + endingBoxes + [directionsButton] + common
            + [moreDirections, doubleBarBox, insertBeforeButton, insertAfterButton, deleteButton]
        for (view, next) in zip(order, order.dropFirst() + [nameField]) {
            view.nextKeyView = next
        }
    }

    private func connect(_ control: any BarPanelControl, to row: Row?) {
        control.onFocus = { [weak self] isFocused in self?.focusedRow = isFocused ? row : nil }
        control.onLeave = { [weak self] in self?.onLeave?() }
    }

    /// Major then minor, each from no sharps or flats: sharps first, then flats.
    private func fillKeys() {
        for isMinor in [false, true] {
            if isMinor { keyPopUp.menu?.addItem(.separator()) }
            for sharps in Array(0...7) + (1...7).map({ -$0 }) {
                keyPopUp.menu?.addItem(
                    withTitle: SongOverview.keyName(sharps: sharps, minor: isMinor), action: nil,
                    keyEquivalent: ""
                ).tag = Self.tag(sharps: sharps, isMinor: isMinor)
            }
        }
        keyPopUp.target = self
        keyPopUp.action = #selector(keyChosen)
        keyPopUp.setAccessibilityLabel("Key signature")
    }

    private func buildDirections() {
        for direction in SongDirection.allCases {
            let button = BarPanelButton(title: direction.title, target: nil, action: nil)
            button.setButtonType(.pushOnPushOff)
            button.bezelStyle = .rounded
            button.controlSize = .small
            directionButtons[direction] = button
        }
        directionsButton.bezelStyle = .rounded
        directionsButton.image = NSImage(
            systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .medium))
        directionsButton.imagePosition = .imageTrailing
        directionsButton.lineBreakMode = .byTruncatingTail
        directionsButton.target = self
        directionsButton.action = #selector(toggleDirectionChoice)
        moreDirections.controlSize = .small
        moreDirections.addItem(withTitle: "More")
        let common = Set(Self.commonDirections.joined())
        for direction in SongDirection.allCases where !common.contains(direction) {
            let item = NSMenuItem(
                title: direction.title, action: #selector(moreDirectionChosen), keyEquivalent: "")
            item.target = self
            item.tag = direction.rawValue
            moreDirections.menu?.addItem(item)
        }
        directionChoice.orientation = .vertical
        directionChoice.alignment = .leading
        directionChoice.spacing = 4
        for line in Self.commonDirections {
            directionChoice.addArrangedSubview(
                BarPanelRow.line(line.compactMap { directionButtons[$0] }))
        }
        directionChoice.addArrangedSubview(moreDirections)
        directionChoice.addArrangedSubview(BarPanelRow.small("Each appears once in a song."))
        directionChoice.isHidden = true
    }

    private func lay(out rows: [BarPanelRow]) {
        let background = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 600))
        let buttons = NSStackView(views: [
            BarPanelRow.line([insertBeforeButton, insertAfterButton]), deleteButton,
        ])
        buttons.orientation = .vertical
        buttons.alignment = .leading
        buttons.spacing = 6
        buttons.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 10, right: 8)
        let column = TopDownStackView(views: rows + [buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        column.edgeInsets = NSEdgeInsets(top: 0, left: 9, bottom: 0, right: 10)
        let scroll = NSScrollView()
        scroll.documentView = column
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        for view in [titleLabel, detailLabel, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        column.translatesAutoresizingMaskIntoConstraints = false
        let clip = scroll.contentView
        NSLayoutConstraint.activate(
            [
                titleLabel.topAnchor.constraint(equalTo: background.topAnchor),
                titleLabel.leadingAnchor.constraint(
                    equalTo: background.leadingAnchor, constant: 18),
                detailLabel.firstBaselineAnchor.constraint(
                    equalTo: titleLabel.firstBaselineAnchor),
                detailLabel.leadingAnchor.constraint(
                    equalTo: titleLabel.trailingAnchor, constant: 1),
                scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
                scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 1),
                scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
                scroll.bottomAnchor.constraint(equalTo: background.bottomAnchor),
                column.topAnchor.constraint(equalTo: clip.topAnchor),
                column.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
                column.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            ] + rows.map { $0.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -19) }
                + [nameField.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -35)])
        view = background
    }
}
