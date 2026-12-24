import AppKit
import TabKit

extension Technique {
    /// Its key, as in plan.md §5 (S3.7, S3.8).
    var key: KeyStroke {
        let (character, modifiers): (Character, KeyStroke.Modifiers) =
            switch self {
            case .hammer: ("h", [])
            case .legatoSlide: ("s", [])
            case .shiftSlide: ("s", .shift)
            case .tie: ("t", [])
            case .slideInFromBelow: ("/", .option)
            case .slideInFromAbove: ("\\", .option)
            case .slideOutUp: ("/", [])
            case .slideOutDown: ("\\", [])
            case .bend: ("b", [])
            case .bendRelease: ("b", .shift)
            case .vibrato: ("v", [])
            case .wideVibrato: ("v", .shift)
            case .dead: ("x", [])
            case .ghost: ("g", [])
            case .grace: ("g", .shift)
            case .naturalHarmonic: ("n", [])
            case .artificialHarmonic: ("n", .shift)
            case .tappedHarmonic: ("n", .option)
            case .accent: ("a", [])
            case .heavyAccent: ("a", .shift)
            case .staccato: ("k", [])
            case .palmMute: ("m", [])
            case .letRing: ("l", [])
            case .tap: ("t", .shift)
            case .slap: ("s", .option)
            case .pop: ("p", [])
            case .brushDown: ("d", [])
            case .brushUp: ("u", [])
            case .rolledDown: ("d", .shift)
            case .rolledUp: ("u", .shift)
            case .rasgueado: ("r", .option)
            }
        return KeyStroke(.character(character), modifiers)
    }

    private var character: String {
        if case .character(let character) = key.key { return String(character) }
        return ""
    }

    /// "⇧S", "⌥/".
    var keyLabel: String {
        (key.modifiers.contains(.option) ? "⌥" : "") + (key.modifiers.contains(.shift) ? "⇧" : "")
            + character.uppercased()
    }

    fileprivate func setKey(of item: NSMenuItem) {
        item.keyEquivalent = character
        var modifiers: NSEvent.ModifierFlags = []
        if key.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if key.modifiers.contains(.option) { modifiers.insert(.option) }
        item.keyEquivalentModifierMask = modifiers
    }
}

/// The Technique menu (S3.7): the same names, keys and groups as the panel. It shows its keys
/// but never takes them, like the Note menu.
@MainActor
enum TechniqueMenu {
    static func make() -> NSMenu {
        typealias Score = ScoreViewController
        let menu = ShowsKeysOnlyMenu(title: "Technique")
        for group in Technique.groups(of: .left) + Technique.groups(of: .right) {
            for technique in group.techniques {
                let item = menu.addItem(
                    withTitle: technique.title, action: #selector(Score.toggleTechnique(_:)),
                    keyEquivalent: "")
                item.tag = Technique.allCases.firstIndex(of: technique) ?? 0
                technique.setKey(of: item)
            }
            if group.techniques.contains(.pop) {
                for hit in GuitarHit.allCases {
                    // A menu can't show two keys in a row, so the others' are in their names.
                    let isThump = hit == .thump
                    let item = menu.addItem(
                        withTitle: isThump ? hit.title : "\(hit.title) (\(hit.keyLabel))",
                        action: #selector(Score.toggleHit(_:)),
                        keyEquivalent: isThump ? String(hit.letter) : "")
                    item.keyEquivalentModifierMask = []
                    item.tag = hit.tag
                }
            }
            if group.techniques.contains(.bend) {
                let sizes = NSMenu(title: "Bend Size")
                for size in NoteEditor.bendSizes {
                    sizes.addItem(
                        withTitle: Bend.label(quarterTones: size),
                        action: #selector(Score.chooseBendSize(_:)), keyEquivalent: ""
                    ).tag = size
                }
                menu.addItem(withTitle: "Bend Size", action: nil, keyEquivalent: "").submenu =
                    sizes
            }
            if group.techniques.contains(.tappedHarmonic) {
                menu.addItem(withTitle: "Harmonic Touched", action: nil, keyEquivalent: "")
                    .submenu = harmonicMenu()
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: DynamicMenu.title, action: nil, keyEquivalent: "").submenu =
            DynamicMenu.make()
        menu.addItem(.separator())
        for hand in Technique.Hand.allCases {
            let title = "\(hand.fingerTitle) Finger (\(hand.fingerKeyLabel))"
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu =
                fingerMenu(hand)
        }
        menu.addItem(.separator())
        for (title, row) in [("Tuning…", 6), ("Capo…", TuningBox.capoRow)] {
            menu.addItem(
                withTitle: title, action: #selector(Score.showTuningBox(_:)), keyEquivalent: ""
            ).tag = row
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Show Technique Panel",
            action: #selector(Score.toggleTechniquePanel(_:)), keyEquivalent: "")
        return menu
    }

    private static func fingerMenu(_ hand: Technique.Hand) -> NSMenu {
        let menu = NSMenu(title: "\(hand.fingerTitle) Finger")
        for finger in Finger.all(of: hand) {
            menu.addItem(
                withTitle: finger.menuTitle,
                action: #selector(ScoreViewController.toggleFinger(_:)), keyEquivalent: ""
            ).tag = finger.tag
        }
        return menu
    }

    /// The tag is how many frets above; tapped ones are negative.
    private static func harmonicMenu() -> NSMenu {
        let menu = NSMenu(title: "Harmonic Touched")
        for (name, sign) in [("Artificial", 1), ("Tapped", -1)] {
            if sign < 0 { menu.addItem(.separator()) }
            for frets in NoteEditor.harmonicPlaces {
                menu.addItem(
                    withTitle: "\(name), \(frets) Frets Above",
                    action: #selector(ScoreViewController.chooseHarmonicPlace(_:)),
                    keyEquivalent: ""
                ).tag = frets * sign
            }
        }
        return menu
    }
}

extension ScoreViewController {
    /// Puts a technique on the note at the cursor or takes it off; a grace note is asked for in
    /// a box first.
    func use(_ technique: Technique) {
        if technique == .grace, editor.refusal(of: .grace, at: cursor) == nil,
            editor.techniques(at: cursor)?.on.contains(.grace) == false
        {
            openGraceBox()
        } else {
            edit(editor.toggle(technique, at: cursor))
        }
    }

    func setBend(quarterTones: Int) {
        edit(editor.setBend(quarterTones: quarterTones, at: cursor))
    }

    /// Moves the touch point of the harmonic the note has, or gives it one.
    func setHarmonic(_ technique: Technique, fretsAbove: Int) {
        edit(editor.setHarmonic(technique, fretsAbove: fretsAbove, at: cursor))
    }

    @objc func toggleTechnique(_ sender: NSMenuItem) {
        guard Technique.allCases.indices.contains(sender.tag) else { return }
        use(Technique.allCases[sender.tag])
    }

    @objc func chooseBendSize(_ sender: NSMenuItem) { setBend(quarterTones: sender.tag) }

    @objc func chooseHarmonicPlace(_ sender: NSMenuItem) {
        setHarmonic(
            sender.tag < 0 ? .tappedHarmonic : .artificialHarmonic, fretsAbove: abs(sender.tag))
    }

    @objc func toggleTechniquePanel(_ sender: Any?) { onToggleTechniquePanel?() }

    /// The keys of the Technique menu. Returns false for any other key.
    func handleTechniqueKey(_ key: KeyStroke) -> Bool {
        if key.key == .character("f"), key.modifiers.isSubset(of: .shift) {
            askForFinger(of: key.modifiers.isEmpty ? .left : .right)
            return true
        }
        guard let technique = Technique.allCases.first(where: { $0.key == key }) else {
            return false
        }
        use(technique)
        return true
    }

    /// Ticks what the note has. Nil for other menus' items.
    func validateTechniqueItem(_ item: NSMenuItem) -> Bool? {
        let has = editor.techniques(at: cursor)
        var isOn = false
        switch item.action {
        case #selector(toggleTechnique(_:)):
            guard Technique.allCases.indices.contains(item.tag) else { return false }
            isOn = has?.on.contains(Technique.allCases[item.tag]) == true
        case #selector(chooseBendSize(_:)): isOn = has?.bendQuarterTones == item.tag
        case #selector(chooseHarmonicPlace(_:)):
            let technique = item.tag < 0 ? Technique.tappedHarmonic : .artificialHarmonic
            isOn =
                has?.on.contains(technique) == true && has?.harmonicFretsAbove == abs(item.tag)
        case #selector(toggleFinger(_:)):
            isOn = Finger(tag: item.tag).map { has?.fingers[$0.hand] == $0 } == true
        case #selector(showTuningBox(_:)): break
        case #selector(toggleTechniquePanel(_:)):
            item.title =
                isTechniquePanelOpen?() == true ? "Hide Technique Panel" : "Show Technique Panel"
        default: return nil
        }
        item.state = isOn ? .on : .off
        return !isTypingElsewhere
    }
}
