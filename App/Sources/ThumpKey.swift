import AppKit
import TabKit

/// The wrist thump's name, key and symbol, and what they do (S4.1). It is for a beat, played or not,
/// so it is not one of the note's techniques; it stands beside them in the panel and the menu.
enum WristThump {
    static let title = "Wrist thump"
    static let key = KeyStroke(.character("w"), [])
    static let keyLabel = "W"
}

extension ScoreViewController {
    /// At the cursor, or on every selected beat; those stay selected.
    func useThump() {
        let selected = selection
        let outcome = editor.toggleThump(at: cursor, in: selected)
        edit(outcome)
        if outcome.changed, let selected { select(selected) }
    }

    @objc func toggleThump(_ sender: Any?) { useThump() }

    /// Returns false for any other key.
    func handleThumpKey(_ key: KeyStroke) -> Bool {
        guard key == WristThump.key else { return false }
        useThump()
        return true
    }

    /// Ticked where the cursor's moment has one. Nil for other items.
    func validateThumpItem(_ item: NSMenuItem) -> Bool? {
        guard item.action == #selector(toggleThump(_:)) else { return nil }
        item.state = editor.hasThump(at: cursor) ? .on : .off
        return !isTypingElsewhere
    }
}
