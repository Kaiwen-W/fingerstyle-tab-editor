import AppKit
import TabKit

/// Dynamics (S8.1): the names, keys and menu, and what they do. Without a selection they are for
/// every note your voice plays on the cursor's beat.
enum DynamicMenu {
    static let title = "Dynamics"
    static let louderLabel = "⇧, louder"
    static let softerLabel = "⇧. softer"

    /// Technique › Dynamics. It shows its keys but leaves them to the tab.
    @MainActor static func make() -> NSMenu {
        let menu = ShowsKeysOnlyMenu(title: title)
        for level in Dynamic.offered {
            menu.addItem(
                withTitle: level.label, action: #selector(ScoreViewController.chooseDynamic(_:)),
                keyEquivalent: ""
            ).tag = Int(level.rawValue)
        }
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Louder", action: #selector(ScoreViewController.makeLouder(_:)),
            keyEquivalent: ","
        ).keyEquivalentModifierMask = .shift
        menu.addItem(
            withTitle: "Softer", action: #selector(ScoreViewController.makeSofter(_:)),
            keyEquivalent: "."
        ).keyEquivalentModifierMask = .shift
        return menu
    }
}

extension ScoreViewController {
    func useDynamic(_ level: Dynamic) {
        editLoudness { $0.setDynamic(level, at: $1, in: $2) }
    }

    func changeLoudness(by steps: Int) {
        editLoudness { $0.changeLoudness(by: steps, at: $1, in: $2) }
    }

    /// What is selected stays selected, and a message stays too.
    private func editLoudness(
        _ change: (inout NoteEditor, TabCursor, TabSelection?) -> EditOutcome
    ) {
        let selected = selection
        let outcome = change(&editor, cursor, selected)
        edit(outcome)
        guard outcome.changed, let selected else { return }
        select(selected)
        if let message = outcome.message { show(refusal: message) }
    }

    @objc func chooseDynamic(_ sender: NSMenuItem) {
        if let level = Dynamic(rawValue: Int8(clamping: sender.tag)) { useDynamic(level) }
    }

    @objc func makeLouder(_ sender: Any?) { changeLoudness(by: 1) }
    @objc func makeSofter(_ sender: Any?) { changeLoudness(by: -1) }

    /// Returns false for any other key. With Shift down a keyboard sends < and >.
    func handleDynamicKey(_ key: KeyStroke) -> Bool {
        guard key.modifiers == .shift else { return false }
        switch key.key {
        case .character(","), .character("<"): changeLoudness(by: 1)
        case .character("."), .character(">"): changeLoudness(by: -1)
        default: return false
        }
        return true
    }

    /// Ticks the note's own. Nil for other items.
    func validateDynamicItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(chooseDynamic(_:)):
            item.state =
                editor.dynamic(at: cursor).map { Int($0.rawValue) } == item.tag ? .on : .off
        case #selector(makeLouder(_:)), #selector(makeSofter(_:)): break
        default: return nil
        }
        return !isTypingElsewhere
    }
}
