import AppKit
import TabKit

/// The hits on the guitar: their keys, and what they do (S4.1, S8.3). They are for a beat, played or
/// not, so they are not among the note's techniques; they stand beside them in the panel and menu.
/// The wrist thump has a key of its own; ⇧W asks for one of the others.
extension GuitarHit {
    static let prompt = "Hit? K knock, G golpe or N nail snare · Esc cancels"
    static let askKey = KeyStroke(.character("w"), .shift)

    /// By itself for the wrist thump, after ⇧W for the others.
    var letter: Character {
        switch self {
        case .thump: "w"
        case .knock: "k"
        case .golpe: "g"
        case .nailSnare: "n"
        }
    }

    var keyLabel: String {
        (self == .thump ? "" : "⇧W ") + String(letter).uppercased()
    }

    var tag: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension ScoreViewController {
    /// At the cursor, or on every selected beat; those stay selected.
    func use(_ hit: GuitarHit) {
        let selected = selection
        let outcome = editor.toggleHit(hit, at: cursor, in: selected)
        edit(outcome)
        if outcome.changed, let selected { select(selected) }
    }

    @objc func toggleHit(_ sender: NSMenuItem) {
        guard GuitarHit.allCases.indices.contains(sender.tag) else { return }
        use(GuitarHit.allCases[sender.tag])
    }

    /// W and ⇧W. Returns false for any other key.
    func handleHitKey(_ key: KeyStroke) -> Bool {
        if key == GuitarHit.askKey {
            guard !refusesEdit() else { return true }
            playback.pauseToEdit()
            editor.stopTyping()
            statusMessage = nil
            waiting = .hit
            refreshStatus()
            return true
        }
        guard key == KeyStroke(.character(GuitarHit.thump.letter), []) else { return false }
        use(.thump)
        return true
    }

    /// While a hit is asked for, letters and numbers are hits or nothing, so a slip never changes
    /// a note; ⇧W again cancels. Any other key cancels and does what it always does.
    func handleKeyAfterAskingForHit(_ key: KeyStroke) -> Bool {
        switch key.key {
        case .escape:
            stopAsking()
            return true
        case .character(let character) where key.modifiers.isSubset(of: .shift):
            if key == GuitarHit.askKey {
                stopAsking()
            } else if key.modifiers.isEmpty,
                let hit = GuitarHit.allCases.first(where: { $0.letter == character })
            {
                use(hit)
            }
            return true
        default:
            stopAsking()
            return false
        }
    }

    /// Ticked where the cursor's moment has one. Nil for other items.
    func validateHitItem(_ item: NSMenuItem) -> Bool? {
        guard item.action == #selector(toggleHit(_:)),
            GuitarHit.allCases.indices.contains(item.tag)
        else { return nil }
        item.state = editor.hits(at: cursor).contains(GuitarHit.allCases[item.tag]) ? .on : .off
        return !isTypingElsewhere
    }
}
