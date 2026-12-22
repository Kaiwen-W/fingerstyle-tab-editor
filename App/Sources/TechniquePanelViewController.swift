import AppKit
import TabKit

/// The Note half of the panel (S3.7, look B): every technique with its symbol, name and key, in
/// groups; those the note at the cursor has are filled in. It follows the cursor.
final class TechniquePanelViewController: NSViewController {
    let titleLabel = BarPanelRow.small("")
    private(set) var buttons: [Technique: PanelButton] = [:]
    /// Bend sizes, under the bend the note has.
    private(set) var bendButtons: [Int: PanelButton] = [:]
    /// Where a harmonic is touched, under the one the note has.
    private(set) var harmonicButtons: [Int: PanelButton] = [:]
    private var headings: [NSTextField] = []
    private var dividers: [NSBox] = []
    private let list = PanelListView()

    var onUse: ((Technique) -> Void)?
    var onBendSize: ((Int) -> Void)?
    var onHarmonicPlace: ((Technique, Int) -> Void)?

    private var techniques = NoteTechniques()

    var detail = PanelDetail.namesAndKeys {
        didSet {
            guard detail != oldValue else { return }
            for button in buttons.values { button.detail = detail }
            viewIfLoaded?.needsLayout = true
        }
    }

    func show(_ techniques: NoteTechniques?, title: String, isActive: Bool) {
        titleLabel.stringValue = title
        let has = techniques ?? NoteTechniques()
        // Always put right: a press that was refused has already flipped its button.
        for (technique, button) in buttons {
            button.state = has.on.contains(technique) ? .on : .off
        }
        for (size, button) in bendButtons {
            button.state = has.bendQuarterTones == size ? .on : .off
        }
        for (frets, button) in harmonicButtons {
            button.state = has.harmonicFretsAbove == frets ? .on : .off
        }
        for button in allButtons { button.isActive = isActive }
        if has != self.techniques {
            self.techniques = has
            viewIfLoaded?.needsLayout = true
        }
    }

    private var allButtons: [PanelButton] {
        Array(buttons.values) + bendButtons.values + harmonicButtons.values
    }

    override func loadView() {
        for technique in Technique.allCases {
            buttons[technique] = PanelButton(
                technique.title, key: technique.keyLabel, symbol: technique.symbol
            ) { [weak self] in self?.onUse?(technique) }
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
        for group in Technique.groups {
            let heading = BarPanelRow.small(group.title)
            heading.font = .systemFont(ofSize: 11, weight: .semibold)
            headings.append(heading)
            let divider = NSBox()
            divider.boxType = .separator
            dividers.append(divider)
        }
        titleLabel.lineBreakMode = .byTruncatingTail
        for button in Array(bendButtons.values) + harmonicButtons.values { button.isHidden = true }
        list.add(headings + dividers + allButtons)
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
        for (index, group) in Technique.groups.enumerated() {
            headings[index].isHidden = isSymbols
            dividers[index].isHidden = !isSymbols || index == 0
            if isSymbols {
                dividers[index].frame = NSRect(x: 8, y: y + 2, width: width - 16, height: 1)
                if index > 0 { y += 5 }
            } else {
                headings[index].frame = NSRect(x: 18, y: y + 3, width: width - 30, height: 15)
                y += 19
            }
            for (place, technique) in group.techniques.enumerated() {
                let column = place % columns
                buttons[technique]?.frame = NSRect(
                    x: left + CGFloat(column) * 38, y: y, width: cell, height: PanelButton.height)
                if column == columns - 1 || place == group.techniques.count - 1 {
                    y += PanelButton.height
                }
                if [.bend, .bendRelease].contains(technique) {
                    placeChoices(
                        NoteEditor.bendSizes.compactMap { bendButtons[$0] }, under: technique,
                        width: width, y: &y)
                }
                if [.artificialHarmonic, .tappedHarmonic].contains(technique) {
                    placeChoices(
                        NoteEditor.harmonicPlaces.compactMap { harmonicButtons[$0] },
                        under: technique, width: width, y: &y)
                }
            }
        }
        if !techniques.on.contains(.bend) && !techniques.on.contains(.bendRelease) || isSymbols {
            for view in bendButtons.values { view.isHidden = true }
        }
        if techniques.harmonicFretsAbove == nil || isSymbols {
            for view in harmonicButtons.values { view.isHidden = true }
        }
        return y + 8
    }

    /// A line of small choices under `technique`, only while the note has it.
    private func placeChoices(
        _ choices: [PanelButton], under technique: Technique, width: CGFloat, y: inout CGFloat
    ) {
        guard detail != .symbols, techniques.on.contains(technique) else { return }
        let left: CGFloat = 22
        // Two lines when the panel is too narrow for one.
        let room = width - left - 10
        let columns = room / CGFloat(choices.count) < 26 ? (choices.count + 1) / 2 : choices.count
        let step = min(36, room / CGFloat(columns))
        for (index, choice) in choices.enumerated() {
            choice.isHidden = false
            choice.frame = NSRect(
                x: left + CGFloat(index % columns) * step,
                y: y + 2 + CGFloat(index / columns) * 20, width: step - 2, height: 18)
        }
        y += 23 + CGFloat((choices.count - 1) / columns) * 20
    }
}
