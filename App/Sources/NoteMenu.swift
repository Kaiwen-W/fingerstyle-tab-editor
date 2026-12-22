import AppKit
import TabKit

/// The Note menu: lengths, dot, tuplets, rest, adding or removing beats (S3.4), and which voice
/// is being written (S3.6).
///
/// It shows its keys but never takes them: R, I, [ ] and . have no ⌘, and a menu would take them
/// away from a file name or a search being typed. The tab handles them (`handleNoteKey`), when
/// it has the keyboard.
@MainActor
enum NoteMenu {
    /// Notes in the time of how many, as .gp5 files can store.
    static let tuplets: [(count: Int, times: Int)] = [
        (3, 2), (5, 4), (6, 4), (7, 4), (9, 8), (10, 8), (11, 8), (12, 8), (13, 8),
    ]

    static func make() -> NSMenu {
        typealias Score = ScoreViewController
        let menu = ShowsKeysOnlyMenu(title: "Note")
        func add(
            _ title: String, _ action: Selector, _ key: String = "",
            _ modifiers: NSEvent.ModifierFlags = []
        ) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        for (index, length) in NoteLength.all.enumerated() {
            add(length.name, #selector(Score.setNoteLength(_:)), "\(index + 1)", .option).tag =
                Int(length.duration)
        }
        _ = add("Shorter", #selector(Score.makeNoteShorter(_:)), "[")
        _ = add("Longer", #selector(Score.makeNoteLonger(_:)), "]")
        menu.addItem(.separator())
        _ = add("Dotted", #selector(Score.toggleDot(_:)), ".")
        _ = add("Triplet", #selector(Score.toggleTriplet(_:)), "t", .option)
        let tuplet = NSMenu(title: "Tuplet")
        let choose = #selector(Score.setTuplet(_:))
        tuplet.addItem(withTitle: "None", action: choose, keyEquivalent: "").tag = 0
        for (count, times) in tuplets {
            tuplet.addItem(
                withTitle: "\(count) in the time of \(times)", action: choose, keyEquivalent: ""
            ).tag = count
        }
        menu.addItem(withTitle: "Tuplet", action: nil, keyEquivalent: "").submenu = tuplet
        menu.addItem(.separator())
        _ = add("Rest", #selector(Score.makeRest(_:)), "r")
        _ = add("Insert Beat", #selector(Score.insertBeat(_:)), "i")
        _ = add("Delete Beat", #selector(Score.deleteBeat(_:)), "\u{8}", .shift)
        menu.addItem(.separator())
        let arrow = { (key: Int) in UnicodeScalar(key).map { String(Character($0)) } ?? "" }
        _ = add(
            "Melody Voice", #selector(Score.chooseMelody(_:)), arrow(NSUpArrowFunctionKey), .option)
        _ = add(
            "Thumb Voice", #selector(Score.chooseThumb(_:)), arrow(NSDownArrowFunctionKey), .option)
        _ = add("Other Voice", #selector(Score.chooseOtherVoice(_:)), "\t")
        menu.addItem(.separator())
        _ = add("Chord Name…", #selector(Score.editChordName(_:)), "c")
        _ = add("Convert Text Chords", #selector(Score.convertTextChords(_:)))
        _ = add("Lyrics", #selector(Score.editLyrics(_:)), "l", .option)
        return menu
    }
}

extension ScoreViewController {
    @objc func setNoteLength(_ sender: NSMenuItem) {
        edit(editor.setLength(Int8(sender.tag), at: cursor))
    }

    @objc func makeNoteShorter(_ sender: Any?) { edit(editor.makeShorter(at: cursor)) }
    @objc func makeNoteLonger(_ sender: Any?) { edit(editor.makeLonger(at: cursor)) }
    @objc func toggleDot(_ sender: Any?) { edit(editor.toggleDot(at: cursor)) }
    @objc func toggleTriplet(_ sender: Any?) { edit(editor.toggleTriplet(at: cursor)) }

    @objc func setTuplet(_ sender: NSMenuItem) {
        edit(editor.setTuplet(sender.tag == 0 ? nil : Int32(sender.tag), at: cursor))
    }

    @objc func makeRest(_ sender: Any?) { edit(editor.makeRest(at: cursor)) }
    @objc func insertBeat(_ sender: Any?) { edit(editor.insertBeat(at: cursor)) }
    @objc func deleteBeat(_ sender: Any?) { edit(editor.deleteBeat(at: cursor)) }

    @objc func chooseMelody(_ sender: Any?) { choose(voice: 0) }
    @objc func chooseThumb(_ sender: Any?) { choose(voice: 1) }
    @objc func chooseOtherVoice(_ sender: Any?) { choose(voice: 1 - cursor.voice) }

    /// Ticks the voice being written. Nil for other menus' items.
    func validateVoiceItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(chooseMelody(_:)): item.state = cursor.voice == 0 ? .on : .off
        case #selector(chooseThumb(_:)): item.state = cursor.voice == 1 ? .on : .off
        case #selector(chooseOtherVoice(_:)): break
        default: return nil
        }
        return !isTypingElsewhere
    }

    /// The keys of the Note menu (plan.md §5, S3.4). Returns false for any other key.
    func handleNoteKey(_ key: KeyStroke) -> Bool {
        switch (key.key, key.modifiers) {
        case (.character(let digit), [.option]) where ("1"..."7").contains(digit):
            let index = (digit.wholeNumberValue ?? 1) - 1
            edit(editor.setLength(NoteLength.all[index].duration, at: cursor))
        case (.character("["), []): makeNoteShorter(nil)
        case (.character("]"), []): makeNoteLonger(nil)
        case (.character("."), []): toggleDot(nil)
        case (.character("t"), [.option]): toggleTriplet(nil)
        case (.character("r"), []): makeRest(nil)
        case (.character("i"), []): insertBeat(nil)
        case (.delete, [.shift]): deleteBeat(nil)
        default: return false
        }
        return true
    }

    /// Ticks what the beat is, and greys out what can't be done. Nil for other menus' items.
    /// While something else is being typed in, everything is greyed out.
    func validateNoteItem(_ item: NSMenuItem) -> Bool? {
        let beat = editor.beat(at: cursor)
        let tuplet = beat.map { Int($0.tuplet ?? 0) }
        var isOn = false
        var isEnabled = beat != nil
        switch item.action {
        case #selector(setNoteLength(_:)): isOn = beat.map { Int($0.duration) } == item.tag
        case #selector(toggleDot(_:)): isOn = beat?.isDotted == true
        case #selector(toggleTriplet(_:)): isOn = tuplet == 3
        case #selector(setTuplet(_:)):
            isOn = tuplet == item.tag || (tuplet == 1 && item.tag == 0)
        case #selector(makeRest(_:)): isEnabled = beat != nil && beat?.status != 2
        case #selector(insertBeat(_:)): isEnabled = true
        case #selector(makeNoteShorter(_:)), #selector(makeNoteLonger(_:)),
            #selector(deleteBeat(_:)):
            break
        default: return nil
        }
        item.state = isOn ? .on : .off
        return isEnabled && !isTypingElsewhere
    }

    /// The Go to box, the grace note box, a chord name, the lyrics box, a sheet such as Save As, or
    /// another window has the keyboard.
    var isTypingElsewhere: Bool {
        if goTo.isOpen || graceBox.isOpen || chordField.isOpen || lyricsBox.isOpen
            || view.window?.attachedSheet != nil
        {
            return true
        }
        guard let keyWindow = NSApp.keyWindow else { return false }
        return keyWindow !== view.window
    }
}
