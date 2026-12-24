import AppKit
import TabKit
import TabRender

/// The techniques in the panel (S3.7, S3.8, look B), a list for each hand: symbol, name and key, in
/// groups, with the hand's fingers at the end; those the note at the cursor has are filled in. It follows the cursor.
final class TechniquePanelViewController: NSViewController {
    let titleLabel = BarPanelRow.small("")
    private(set) var buttons: [Technique: PanelButton] = [:]
    /// Bend sizes, under the bend the note has.
    private(set) var bendButtons: [Int: PanelButton] = [:]
    /// Where a harmonic is touched, under the one the note has.
    private(set) var harmonicButtons: [Int: PanelButton] = [:]
    /// The rows that ask for a finger, and the fingers themselves.
    private(set) var fingerRows: [Technique.Hand: PanelButton] = [:]
    private(set) var fingerButtons: [Finger: PanelButton] = [:]
    /// The hits on the guitar, after Pop (S4.1, S8.3).
    private(set) lazy var hitButtons: [GuitarHit: PanelButton] = Dictionary(
        uniqueKeysWithValues: GuitarHit.allCases.map { hit in
            (
                hit,
                PanelButton(hit.title, key: hit.keyLabel, symbol: .hit(hit, hitLook)) {
                    [weak self] in self?.onHit?(hit)
                }
            )
        })
    /// Their symbols are the signs on the tab.
    var hitLook = HitLook.letters {
        didSet {
            guard hitLook != oldValue else { return }
            for (hit, button) in hitButtons { button.symbol = .hit(hit, hitLook) }
        }
    }
    /// pp to ff, in the right hand's list (S8.1).
    private(set) var dynamicButtons: [Dynamic: PanelButton] = [:]
    /// Whose list is shown.
    var hand = Technique.Hand.left {
        didSet { if hand != oldValue { viewIfLoaded?.needsLayout = true } }
    }
    private var headings: [NSTextField] = []
    private var dividers: [NSBox] = []
    private let dynamicHeading = TechniquePanelViewController.heading("")
    private let dynamicDivider = TechniquePanelViewController.divider()
    private let fingerHeading = TechniquePanelViewController.heading("Fingers")
    private let fingerDivider = TechniquePanelViewController.divider()
    /// What the last layout placed; the rest is hidden.
    private var shown: Set<NSView> = []
    private let list = PanelListView()

    var onUse: ((Technique) -> Void)?
    var onHit: ((GuitarHit) -> Void)?
    var onDynamic: ((Dynamic) -> Void)?
    var onBendSize: ((Int) -> Void)?
    var onHarmonicPlace: ((Technique, Int) -> Void)?
    /// A finger was pressed, or the row that asks for one.
    var onFinger: ((Finger) -> Void)?
    var onAskForFinger: ((Technique.Hand) -> Void)?

    private var techniques = NoteTechniques()

    var detail = PanelDetail.namesAndKeys {
        didSet {
            guard detail != oldValue else { return }
            for button in Array(buttons.values) + fingerRows.values + hitButtons.values {
                button.detail = detail
            }
            viewIfLoaded?.needsLayout = true
        }
    }

    /// `asking`: the next key is a finger of this hand, so its row is filled in.
    func show(
        _ techniques: NoteTechniques?, hits: [GuitarHit], dynamic: Dynamic?, title: String,
        isActive: Bool,
        asking: Technique.Hand? = nil
    ) {
        titleLabel.stringValue = title
        let has = techniques ?? NoteTechniques()
        // Always put right: a press that was refused has already flipped its button.
        for (technique, button) in buttons {
            button.state = has.on.contains(technique) ? .on : .off
        }
        for (hit, button) in hitButtons { button.state = hits.contains(hit) ? .on : .off }
        for (level, button) in dynamicButtons {
            button.state = level == dynamic ? .on : .off
        }
        for (size, button) in bendButtons {
            button.state = has.bendQuarterTones == size ? .on : .off
        }
        for (frets, button) in harmonicButtons {
            button.state = has.harmonicFretsAbove == frets ? .on : .off
        }
        for (finger, button) in fingerButtons {
            button.state = has.fingers[finger.hand] == finger ? .on : .off
        }
        for (hand, row) in fingerRows {
            row.state = has.fingers[hand] != nil || asking == hand ? .on : .off
        }
        for button in allButtons { button.isActive = isActive }
        if has != self.techniques {
            self.techniques = has
            viewIfLoaded?.needsLayout = true
        }
    }

    private var allButtons: [PanelButton] {
        Array(buttons.values) + bendButtons.values + harmonicButtons.values + fingerRows.values
            + fingerButtons.values + dynamicButtons.values + hitButtons.values
    }

    private static func heading(_ text: String) -> NSTextField {
        let heading = BarPanelRow.small(text)
        heading.font = .systemFont(ofSize: 11, weight: .semibold)
        return heading
    }

    private static func divider() -> NSBox {
        let divider = NSBox()
        divider.boxType = .separator
        return divider
    }

    override func loadView() {
        for technique in Technique.allCases {
            buttons[technique] = PanelButton(
                technique.title, key: technique.keyLabel, symbol: technique.symbol
            ) { [weak self] in self?.onUse?(technique) }
        }
        for level in Dynamic.offered {
            dynamicButtons[level] = PanelButton(level.label, label: "Dynamics \(level.label)") {
                [weak self] in self?.onDynamic?(level)
            }
        }
        for size in NoteEditor.bendSizes {
            let name = Bend.label(quarterTones: size)
            bendButtons[size] = PanelButton(name, label: "Bend size \(name)") { [weak self] in
                self?.onBendSize?(size)
            }
        }
        for frets in NoteEditor.harmonicPlaces {
            harmonicButtons[frets] = PanelButton(
                "+\(frets)", label: "Touched \(frets) frets above the note"
            ) { [weak self] in
                guard let self else { return }
                onHarmonicPlace?(
                    techniques.on.contains(.tappedHarmonic) ? .tappedHarmonic : .artificialHarmonic,
                    frets)
            }
        }
        for hand in Technique.Hand.allCases {
            fingerRows[hand] = PanelButton(
                "\(hand.fingerTitle) finger", key: hand.fingerKeyLabel,
                symbol: hand == .left ? .frettingFingers : .pickingFingers
            ) { [weak self] in self?.onAskForFinger?(hand) }
            for finger in Finger.all(of: hand) {
                fingerButtons[finger] = PanelButton(
                    finger.label ?? "", label: "\(hand.fingerTitle) finger \(finger.menuTitle)"
                ) { [weak self] in self?.onFinger?(finger) }
            }
        }
        // As many as the hand with the most groups needs.
        for _ in 0..<(Technique.Hand.allCases.map { Technique.groups(of: $0).count }.max() ?? 0) {
            headings.append(Self.heading(""))
            dividers.append(Self.divider())
        }
        titleLabel.lineBreakMode = .byTruncatingTail
        list.add(
            headings + dividers + [dynamicHeading, dynamicDivider, fingerHeading, fingerDivider]
                + allButtons)
        list.place = { [weak self] width in self?.placeRows(width: width) ?? 0 }
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 244, height: 500))
        view.addSubview(titleLabel)
        view.addSubview(list)
        self.view = view
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let bounds = view.bounds
        titleLabel.isHidden = detail == .symbols
        let top: CGFloat = detail == .symbols ? 0 : 20
        titleLabel.frame = NSRect(
            x: 18, y: bounds.maxY - 16, width: max(0, bounds.width - 28), height: 15)
        list.frame = NSRect(
            x: 1, y: 0, width: max(0, bounds.width - 1), height: max(0, bounds.height - top))
        list.placeRows()
    }

    private func placeRows(width: CGFloat) -> CGFloat {
        let isSymbols = detail == .symbols
        // Symbols go side by side when there is room for more than one.
        let columns = isSymbols ? max(1, Int((width - 8) / 38)) : 1
        let cell = isSymbols ? min(36, width - 12) : width - 20
        let left = isSymbols ? (width - CGFloat(columns) * 38 + 2) / 2 : 10
        var y: CGFloat = isSymbols ? 2 : 0
        shown = []
        func start(_ heading: NSTextField, _ divider: NSBox, isFirst: Bool) {
            if isSymbols {
                guard !isFirst else { return }
                place(divider, NSRect(x: 8, y: y + 2, width: width - 16, height: 1))
                y += 5
            } else {
                place(heading, NSRect(x: 18, y: y + 3, width: width - 30, height: 15))
                y += 19
            }
        }
        for (index, group) in Technique.groups(of: hand).enumerated() {
            start(headings[index], dividers[index], isFirst: index == 0)
            headings[index].stringValue = group.title
            var rows = group.techniques.map { (technique: Optional($0), button: buttons[$0]) }
            if group.techniques.contains(.pop) {
                rows += GuitarHit.allCases.map { (nil, hitButtons[$0]) }
            }
            for (number, (technique, button)) in rows.enumerated() {
                let column = number % columns
                if let button {
                    place(
                        button,
                        NSRect(
                            x: left + CGFloat(column) * 38, y: y, width: cell,
                            height: PanelButton.height))
                }
                if column == columns - 1 || number == rows.count - 1 {
                    y += PanelButton.height
                }
                guard !isSymbols, let technique, techniques.on.contains(technique) else {
                    continue
                }
                if [.bend, .bendRelease].contains(technique) {
                    placeChoices(
                        NoteEditor.bendSizes.compactMap { bendButtons[$0] }, width: width, y: &y)
                }
                if [.artificialHarmonic, .tappedHarmonic].contains(technique) {
                    placeChoices(
                        NoteEditor.harmonicPlaces.compactMap { harmonicButtons[$0] },
                        width: width, y: &y)
                }
            }
        }
        if hand == .right {
            start(dynamicHeading, dynamicDivider, isFirst: false)
            dynamicHeading.stringValue =
                detail == .namesAndKeys
                ? "\(DynamicMenu.title)  \(DynamicMenu.louderLabel)  \(DynamicMenu.softerLabel)"
                : DynamicMenu.title
            let choices = Dynamic.offered.compactMap { dynamicButtons[$0] }
            if isSymbols {
                for (number, button) in choices.enumerated() {
                    place(
                        button,
                        NSRect(
                            x: left + CGFloat(number % columns) * 38,
                            y: y + CGFloat(number / columns) * PanelButton.height, width: cell,
                            height: PanelButton.height))
                }
                y += CGFloat((choices.count + columns - 1) / columns) * PanelButton.height
            } else {
                placeChoices(choices, width: width, y: &y)
            }
        }
        if let row = fingerRows[hand] {
            start(fingerHeading, fingerDivider, isFirst: false)
            place(row, NSRect(x: left, y: y, width: cell, height: PanelButton.height))
            y += PanelButton.height
            if !isSymbols {
                placeChoices(
                    Finger.all(of: hand).compactMap { fingerButtons[$0] }, width: width, y: &y)
            }
        }
        for view in headings + dividers
            + [dynamicHeading, dynamicDivider, fingerHeading, fingerDivider] + allButtons
        {
            let isHidden = !shown.contains(view)
            if view.isHidden != isHidden { view.isHidden = isHidden }
        }
        return y + 4
    }

    private func place(_ view: NSView, _ frame: NSRect) {
        view.frame = frame
        shown.insert(view)
    }

    /// A line of small choices under a row.
    private func placeChoices(_ choices: [PanelButton], width: CGFloat, y: inout CGFloat) {
        let left: CGFloat = 22
        // Two lines when the panel is too narrow for one.
        let room = width - left - 10
        let columns = room / CGFloat(choices.count) < 26 ? (choices.count + 1) / 2 : choices.count
        let step = min(36, room / CGFloat(columns))
        for (index, choice) in choices.enumerated() {
            place(
                choice,
                NSRect(
                    x: left + CGFloat(index % columns) * step,
                    y: y + 2 + CGFloat(index / columns) * 20, width: step - 2, height: 18))
        }
        y += 23 + CGFloat((choices.count - 1) / columns) * 20
    }
}
