import AppKit
import TabKit

extension Technique.Hand {
    var fingerTitle: String { self == .left ? "Fretting" : "Picking" }
    var fingerKeyLabel: String { self == .left ? "F" : "⇧F" }

    /// Shown in the status bar while the next key is a finger.
    var fingerPrompt: String {
        self == .left
            ? "Fretting finger? 1 2 3 4 or T · Esc cancels"
            : "Picking finger? P I M or A · Esc cancels"
    }
}

extension Finger {
    var menuTitle: String {
        let label = label ?? ""
        let names = hand == .left ? ["thumb"] : ["thumb", "index", "middle", "ring"]
        return names.indices.contains(Int(value)) ? "\(label) (\(names[Int(value)]))" : label
    }

    /// For menu items: the hand, then the finger.
    var tag: Int { (hand == .left ? 0 : 10) + Int(value) }

    init?(tag: Int) {
        guard (0..<20).contains(tag) else { return nil }
        self.init(hand: tag < 10 ? .left : .right, value: Int8(tag % 10))
    }
}

/// F or ⇧F, then a finger, marks one note (S3.8, 4a).
extension ScoreViewController {
    /// The next key is a finger of this hand; asking again for the same hand cancels.
    func askForFinger(of hand: Technique.Hand) {
        playback.pauseToEdit()
        if view.window?.firstResponder !== scoreView {
            view.window?.makeFirstResponder(scoreView)
        }
        guard waitingHand != hand else { return stopAskingForFinger() }
        stopAskingForFinger()
        if let refusal = editor.fingerRefusal(at: cursor) {
            show(refusal: refusal)
        } else {
            editor.stopTyping()
            waitingHand = hand
        }
        refreshStatus()
    }

    func stopAskingForFinger() {
        guard waitingHand != nil else { return }
        waitingHand = nil
        refreshStatus()
    }

    /// While a finger is asked for, letters and numbers are fingers or nothing, so a slip never
    /// changes a fret. Any other key cancels and does what it always does (returns false).
    func handleFingerKey(_ key: KeyStroke) -> Bool {
        guard let hand = waitingHand else { return false }
        switch key.key {
        case .escape:
            stopAskingForFinger()
            return true
        case .character(let character) where key.modifiers.isSubset(of: .shift):
            if character == "f" {
                askForFinger(of: key.modifiers.isEmpty ? .left : .right)
            } else if let finger = Finger.all(of: hand).first(where: {
                $0.label?.lowercased() == String(character)
            }) {
                use(finger)
            }
            return true
        default:
            stopAskingForFinger()
            return false
        }
    }

    /// Marks the note at the cursor with a finger, or takes it off. The tab then shows fingers.
    func use(_ finger: Finger) {
        edit(editor.toggleFinger(finger, at: cursor))
        if editor.techniques(at: cursor)?.fingers[finger.hand] == finger { onFingerAdded?() }
    }

    @objc func toggleFinger(_ sender: NSMenuItem) {
        if let finger = Finger(tag: sender.tag) { use(finger) }
    }
}
