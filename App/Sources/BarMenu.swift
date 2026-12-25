import AppKit
import TabKit

/// A menu that shows its keys but never takes them: the tab handles them when it has the
/// keyboard, so they are never taken from a name, a search or a number being typed.
final class ShowsKeysOnlyMenu: NSMenu {
    override func performKeyEquivalent(with event: NSEvent) -> Bool { false }
}

/// The Bar menu (S3.5): inserting and deleting bars, and everything set on a bar. Items that
/// need a value end in "…" and open the bar panel at that setting.
@MainActor
enum BarMenu {
    static func make() -> NSMenu {
        typealias Score = ScoreViewController
        let menu = ShowsKeysOnlyMenu(title: "Bar")
        func add(
            _ title: String, _ action: Selector, _ key: String = "",
            _ modifiers: NSEvent.ModifierFlags = .command
        ) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key)
                .keyEquivalentModifierMask = modifiers
        }
        add("Insert Bar After", #selector(Score.insertBarAfter(_:)), "\r")
        add("Insert Bar Before", #selector(Score.insertBarBefore(_:)), "\r", [.shift, .command])
        add("Delete Bar", #selector(Score.deleteBar(_:)), "\u{8}")
        menu.addItem(.separator())
        add("Bar Text…", #selector(Score.editSectionName(_:)), "b", .option)
        add("Time Signature…", #selector(Score.editTimeSignature(_:)), "t")
        add("Key Signature…", #selector(Score.editKey(_:)), "k")
        add("Tempo…", #selector(Score.editTempo(_:)), "t", [.shift, .command])
        add("Feel…", #selector(Score.editFeel(_:)))
        menu.addItem(.separator())
        add("Repeat Start", #selector(Score.toggleRepeatStart(_:)), "[")
        add("Repeat End", #selector(Score.toggleRepeatEnd(_:)), "]")
        add(
            "Repeat End with Count…", #selector(Score.editRepeatCount(_:)), "]", [.shift, .command])
        add("1st/2nd Ending…", #selector(Score.editEndings(_:)), "e")
        menu.addItem(.separator())
        add("Directions…", #selector(Score.editDirections(_:)), "d")
        add("Double Bar", #selector(Score.toggleDoubleBar(_:)), "d", [.shift, .command])
        menu.addItem(.separator())
        add("Show Bar Panel", #selector(Score.toggleBarPanel(_:)))
        return menu
    }
}

extension ScoreViewController {
    private var bar: BarSettings? { editor.barSettings(at: cursor.bar) }

    @objc func insertBarAfter(_ sender: Any?) { edit(editor.insertBar(after: true, at: cursor)) }
    @objc func insertBarBefore(_ sender: Any?) { edit(editor.insertBar(after: false, at: cursor)) }
    @objc func deleteBar(_ sender: Any?) { edit(editor.deleteBar(at: cursor)) }

    @objc func toggleRepeatStart(_ sender: Any?) {
        edit(editor.setRepeatStart(bar?.repeatStarts != true, at: cursor))
    }

    @objc func toggleRepeatEnd(_ sender: Any?) {
        edit(editor.setRepeatEnd(times: bar?.repeatTimes == nil ? 2 : nil, at: cursor))
    }

    @objc func toggleDoubleBar(_ sender: Any?) {
        edit(editor.setDoubleBar(bar?.hasDoubleBar != true, at: cursor))
    }

    @objc func editSectionName(_ sender: Any?) { openBarSetting(.sectionName) }

    private func openBarSetting(_ row: BarPanelViewController.Row) {
        playback.pauseToEdit()
        onEditBar?(row)
    }

    /// A name above the tab was double-clicked.
    func editSectionName(ofBar bar: Int) {
        if cursor.bar != bar { cursor = cursorMap.moved(cursor, .firstMoment(ofBar: bar)) }
        editSectionName(nil)
    }

    @objc func editTimeSignature(_ sender: Any?) { openBarSetting(.timeSignature) }
    @objc func editKey(_ sender: Any?) { openBarSetting(.key) }
    @objc func editTempo(_ sender: Any?) { openBarSetting(.tempo) }
    @objc func editFeel(_ sender: Any?) { openBarSetting(.feel) }
    @objc func editRepeatCount(_ sender: Any?) { openBarSetting(.repeats) }
    @objc func editEndings(_ sender: Any?) { openBarSetting(.endings) }
    @objc func editDirections(_ sender: Any?) { openBarSetting(.directions) }
    @objc func toggleBarPanel(_ sender: Any?) { onToggleBarPanel?() }

    /// The whole bars that are selected, and their feel when it is the same in all.
    var selectedFeel: BarPanelViewController.SelectedBars? {
        guard let selection, selection.isWholeBars else { return nil }
        let feels = Set(selection.bars.map(song.feel(ofBar:)))
        return .init(bars: selection.bars, feel: feels.count == 1 ? feels.first : nil)
    }

    /// The keys of the Bar menu (plan.md §5, S3.5). Returns false for any other key.
    func handleBarKey(_ key: KeyStroke) -> Bool {
        if handleBarPanelKey(key) { return true }
        switch (key.key, key.modifiers) {
        case (.returnKey, [.command]): insertBarAfter(nil)
        case (.returnKey, [.shift, .command]): insertBarBefore(nil)
        case (.delete, [.command]): deleteBar(nil)
        case (.character("["), [.command]): toggleRepeatStart(nil)
        case (.character("]"), [.command]): toggleRepeatEnd(nil)
        case (.character("d"), [.shift, .command]): toggleDoubleBar(nil)
        default: return false
        }
        return true
    }

    /// Those that open the bar panel at a setting; they work from inside the panel too.
    func handleBarPanelKey(_ key: KeyStroke) -> Bool {
        switch (key.key, key.modifiers) {
        case (.character("b"), [.option]): editSectionName(nil)
        case (.character("t"), [.command]): editTimeSignature(nil)
        case (.character("k"), [.command]): editKey(nil)
        case (.character("t"), [.shift, .command]): editTempo(nil)
        // With ⇧ held, the keyboard sends } for ].
        case (.character("]"), [.shift, .command]), (.character("}"), [.shift, .command]):
            editRepeatCount(nil)
        case (.character("e"), [.command]): editEndings(nil)
        case (.character("d"), [.command]): editDirections(nil)
        default: return false
        }
        return true
    }

    /// Makes an edit asked for in the bar panel; false when it was refused.
    func edit(_ request: BarPanelViewController.Edit) -> Bool {
        let selected = selection
        let outcome =
            switch request {
            case .sectionName(let name): editor.setSectionName(name, at: cursor)
            case .timeSignature(let beats, let unit):
                editor.setTimeSignature(beats: beats, unit: unit, at: cursor)
            case .key(let sharps, let isMinor):
                editor.setKey(sharps: sharps, isMinor: isMinor, at: cursor)
            case .tempo(let tempo): editor.setTempo(tempo, at: cursor)
            case .feel(let feel, let reach):
                editor.setFeel(feel, reach, at: cursor, in: selection)
            case .repeatStart(let isOn): editor.setRepeatStart(isOn, at: cursor)
            case .repeatEnd(let times): editor.setRepeatEnd(times: times, at: cursor)
            case .ending(let number, let isOn): editor.setEnding(number, isOn, at: cursor)
            case .direction(let direction, let isOn):
                editor.setDirection(direction, isOn, at: cursor)
            case .doubleBar(let isOn): editor.setDoubleBar(isOn, at: cursor)
            case .insertBar(let after): editor.insertBar(after: after, at: cursor)
            case .deleteBar: editor.deleteBar(at: cursor)
            }
        edit(outcome)
        // The bars stay selected, so another feel can be tried on them.
        if case .feel = request, outcome.changed, let selected { select(selected) }
        return !isLocked && (outcome.changed || outcome.message == nil)
    }

    /// Ticks what the bar has, and greys out what can't be done. Nil for other menus' items.
    func validateBarItem(_ item: NSMenuItem) -> Bool? {
        var isOn = false
        var isEnabled = bar != nil
        switch item.action {
        case #selector(toggleRepeatStart(_:)): isOn = bar?.repeatStarts == true
        case #selector(toggleRepeatEnd(_:)): isOn = bar?.repeatTimes != nil
        case #selector(toggleDoubleBar(_:)): isOn = bar?.hasDoubleBar == true
        case #selector(deleteBar(_:)): isEnabled = (bar?.barCount ?? 0) > 1
        case #selector(toggleBarPanel(_:)):
            item.title = isBarPanelOpen?() == true ? "Hide Bar Panel" : "Show Bar Panel"
        case #selector(insertBarAfter(_:)), #selector(insertBarBefore(_:)),
            #selector(editSectionName(_:)), #selector(editTimeSignature(_:)),
            #selector(editKey(_:)), #selector(editTempo(_:)), #selector(editFeel(_:)),
            #selector(editRepeatCount(_:)), #selector(editEndings(_:)),
            #selector(editDirections(_:)):
            break
        default: return nil
        }
        item.state = isOn ? .on : .off
        return isEnabled && !isTypingElsewhere
    }
}
