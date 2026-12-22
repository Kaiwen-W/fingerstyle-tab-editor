import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Lengths, rests and beats in the song window, the Note menu, and how bars that don't add up
/// are shown (S3.4). Each test has its own settings store, never the app's real one.
@MainActor
@Suite struct DurationViewTests {
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"

    private func setting() throws -> BarLengthSetting {
        BarLengthSetting(defaults: try #require(UserDefaults(suiteName: suiteName)))
    }

    private func forget() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private func window(
        _ setting: BarLengthSetting
    ) throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        let controller = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: "soft-spot.gp5", barLengths: setting)
        document.addWindowController(controller)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func beats(_ score: ScoreViewController, bar: Int = 1, voice: Int = 0) -> [Beat] {
        score.song.tracks[0].measures[bar].voices[voice].beats
    }

    /// Bar 2's first melody note, a quaver.
    private let bar2 = TabCursor(bar: 1, tick: 0, string: 1, voice: 0, beat: 0)

    private func noteMenu() throws -> NSMenu {
        try #require(MainMenu.make().items.first { $0.title == "Note" }?.submenu)
    }

    // MARK: Keys

    @Test func optionDigitsSetTheLength() throws {
        defer { forget() }
        let (document, controller, window) = try window(try setting())
        defer { document.close() }
        let score = controller.score
        score.cursor = bar2
        for (key, duration, name) in [
            ("opt+1", -2, "Semibreve"), ("opt+2", -1, "Minim"), ("opt+3", 0, "Crotchet"),
            ("opt+4", 1, "Quaver"), ("opt+5", 2, "Semiquaver"), ("opt+6", 3, "Demisemiquaver"),
            ("opt+7", 4, "Hemidemisemiquaver"),
        ] {
            press(key, in: window)
            #expect(beats(score)[0].duration == Int8(duration))
            #expect(score.statusBar.stringValue.contains("· \(name) · Fret 3"))
        }
        #expect(score.cursor == bar2)
    }

    @Test func theOtherKeysEditTheBeat() throws {
        defer { forget() }
        let (document, controller, window) = try window(try setting())
        defer { document.close() }
        let score = controller.score
        let original = score.song
        let count = beats(score).count
        score.cursor = bar2
        press("]", in: window)
        #expect(beats(score)[0].duration == 0)
        press("[ [", in: window)
        #expect(beats(score)[0].duration == 2)
        press(".", in: window)
        #expect(beats(score)[0].isDotted)
        press("opt+t", in: window)
        #expect(beats(score)[0].tuplet == 3)
        press("i", in: window)
        #expect(beats(score).count == count + 1)
        #expect(beats(score)[0].status == 2)
        press("shift+delete", in: window)
        #expect(beats(score).count == count)
        press("r", in: window)
        #expect(beats(score)[0].status == 2)
        press("r", in: window)
        #expect(score.statusBar.stringValue == "This beat is already a rest.")
        for _ in 0..<8 { press("cmd+z", in: window) }
        #expect(score.song == original)
        #expect(score.cursor == bar2)
    }

    // MARK: The Note menu

    @Test func theNoteMenuListsEverythingWithItsKey() throws {
        let menu = try noteMenu()
        #expect(
            menu.items.map(\.title) == [
                "Semibreve", "Minim", "Crotchet", "Quaver", "Semiquaver", "Demisemiquaver",
                "Hemidemisemiquaver", "Shorter", "Longer", "", "Dotted", "Triplet", "Tuplet", "",
                "Rest", "Insert Beat", "Delete Beat", "", "Melody Voice", "Thumb Voice",
                "Other Voice", "", "Chord Name…", "Convert Text Chords", "Lyrics",
            ])
        #expect(
            menu.items.map(\.keyEquivalent) == [
                "1", "2", "3", "4", "5", "6", "7", "[", "]", "", ".", "t", "", "", "r", "i",
                "\u{8}", "", "\u{F700}", "\u{F701}", "\t", "", "c", "", "l",
            ])
        #expect(menu.items.prefix(7).allSatisfy { $0.keyEquivalentModifierMask == .option })
        #expect(menu.item(withTitle: "Delete Beat")?.keyEquivalentModifierMask == .shift)
        let tuplets = try #require(menu.item(withTitle: "Tuplet")?.submenu)
        #expect(
            tuplets.items.map(\.title) == [
                "None", "3 in the time of 2", "5 in the time of 4", "6 in the time of 4",
                "7 in the time of 4", "9 in the time of 8", "10 in the time of 8",
                "11 in the time of 8", "12 in the time of 8", "13 in the time of 8",
            ])
    }

    @Test func menuItemsEditAndAreTickedForTheBeat() throws {
        defer { forget() }
        let (document, controller, _) = try window(try setting())
        defer { document.close() }
        let score = controller.score
        score.cursor = bar2
        let menu = try noteMenu()
        func item(_ title: String) throws -> NSMenuItem {
            try #require(
                menu.item(withTitle: title)
                    ?? menu.item(withTitle: "Tuplet")?.submenu?.item(withTitle: title))
        }
        func choose(_ title: String) throws {
            let item = try item(title)
            #expect(NSApp.sendAction(try #require(item.action), to: score, from: item))
        }
        func isTicked(_ title: String) throws -> Bool {
            let item = try item(title)
            #expect(score.validateMenuItem(item))
            return item.state == .on
        }
        #expect(try isTicked("Quaver") && !isTicked("Crotchet"))
        try choose("Crotchet")
        #expect(try isTicked("Crotchet") && !isTicked("Quaver"))
        try choose("Dotted")
        #expect(try isTicked("Dotted"))
        try choose("7 in the time of 4")
        #expect(try isTicked("7 in the time of 4") && !isTicked("Triplet") && !isTicked("None"))
        try choose("Triplet")
        #expect(try isTicked("Triplet") && isTicked("3 in the time of 2"))
        try choose("None")
        #expect(try isTicked("None"))
        #expect(score.validateMenuItem(try item("Rest")))
        try choose("Rest")
        #expect(!score.validateMenuItem(try item("Rest")))
        // Nothing to change in an empty voice, but a beat can be added.
        while !beats(score).isEmpty { try choose("Delete Beat") }
        #expect(!score.validateMenuItem(try item("Quaver")))
        #expect(!score.validateMenuItem(try item("Delete Beat")))
        #expect(score.validateMenuItem(try item("Insert Beat")))
    }

    /// R, I, [ ] and . are menu shortcuts without ⌘: they must not swallow what is typed in
    /// the Go to box.
    @Test func theGoToBoxKeepsItsLetters() throws {
        defer { forget() }
        let (document, controller, window) = try window(try setting())
        defer { document.close() }
        let score = controller.score
        let original = score.song
        press("cmd+f", in: window)
        #expect(score.goTo.isOpen)
        for title in ["Rest", "Insert Beat", "Dotted", "Shorter", "Longer", "Delete Beat"] {
            let item = try #require(try noteMenu().item(withTitle: title))
            #expect(!score.validateMenuItem(item), "\(title)")
        }
        press("r i", in: window)
        #expect(score.goTo.field.currentEditor()?.string == "ri")
        #expect(score.song == original)
    }

    /// What macOS does with a key: it offers it to the menu, then to the focused field.
    @Test func menuShortcutsWaitWhileSomethingElseIsTypedIn() throws {
        defer { forget() }
        let (document, controller, window) = try window(try setting())
        defer { document.close() }
        let score = controller.score
        let original = score.song
        // The whole menu bar, as macOS asks it.
        let bar = MainMenu.make()
        let menu = try #require(bar.items.first { $0.title == "Note" }?.submenu)
        for item in menu.items where item.action != nil { item.target = score }
        let r = try #require(KeyStroke(name: "r")?.event(in: window))
        score.goTo.open()
        #expect(!bar.performKeyEquivalent(with: r))
        score.goTo.close()
        // A sheet, such as Save As, with a name being typed.
        let sheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 80), styleMask: [.titled],
            backing: .buffered, defer: true)
        window.beginSheet(sheet)
        #expect(!bar.performKeyEquivalent(with: r))
        window.endSheet(sheet)
        #expect(score.song == original)
        // The menu only shows its keys. The tab takes them, when it has the keyboard.
        for item in menu.items where !item.keyEquivalent.isEmpty {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: item.keyEquivalentModifierMask,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: item.keyEquivalent,
                    charactersIgnoringModifiers: item.keyEquivalent, isARepeat: false, keyCode: 0))
            #expect(!bar.performKeyEquivalent(with: event), "\(item.title)")
        }
        press("r", in: window)
        #expect(score.song != original)
    }

    // MARK: Bars that don't add up

    @Test func quietTintsTheBarAndSaysWhatIsWrong() throws {
        defer { forget() }
        let (document, controller, window) = try window(try setting())
        defer { document.close() }
        let score = controller.score
        #expect(score.scoreView.barFlags.isEmpty)
        score.cursor = bar2
        let height = score.scoreView.layout.height
        press("opt+3", in: window)
        #expect(score.statusBar.stringValue.hasSuffix("· This bar: ½ beat too long"))
        let flag = try #require(score.scoreView.barFlags.first)
        #expect(score.scoreView.barFlags.count == 1)
        #expect(flag.problem.bar == 1 && flag.problem.isTooLong)
        #expect(flag.text == "½ beat too long · melody")
        // The words fit inside their bar, in room of their own.
        let bar = try #require(score.scoreView.layout.lines[0].bars.first { $0.index == 1 })
        #expect(flag.frame.minX >= bar.left && flag.frame.maxX <= bar.right)
        let row = try #require(score.scoreView.layout.lines[0].warningRow)
        #expect(flag.frame.minY >= row.lowerBound && flag.frame.maxY <= row.upperBound)
        #expect(score.scoreView.barRuler == nil)
        // A quaver again: it adds up, and the room goes.
        press("opt+4", in: window)
        #expect(score.scoreView.barFlags.isEmpty)
        #expect(score.scoreView.layout.height == height)
        // The thumb's voice, too short.
        press("opt+down shift+delete", in: window)
        #expect(score.scoreView.barFlags.map(\.text) == ["½ beat missing · thumb"])
        #expect(score.scoreView.barFlags.first?.problem.isTooLong == false)
    }

    @Test func theRulerShowsTheCursorsVoiceAndMarksOtherBars() throws {
        defer { forget() }
        let setting = try setting()
        setting.style = .ruler
        let (document, controller, window) = try window(setting)
        defer { document.close() }
        let view = controller.score.scoreView
        controller.score.cursor = bar2
        var ruler = try #require(view.barRuler)
        #expect(ruler.pieces.count == beats(controller.score).count)
        #expect(ruler.current == 0)
        #expect(ruler.missing == nil && ruler.text == "melody: full")
        #expect(abs((ruler.pieces.last?.maxX ?? 0) - ruler.post) < 0.01)
        press("opt+3", in: window)
        ruler = try #require(view.barRuler)
        #expect(ruler.text == "½ beat too long")
        #expect((ruler.pieces.last?.maxX ?? 0) > ruler.post + 1)
        #expect(view.barFlags.isEmpty)  // the ruler says it
        // Moving within the line doesn't move the tab; the wrong bar keeps a small mark.
        let height = view.layout.height
        press("opt+right", in: window)
        #expect(view.layout.height == height)
        #expect(view.barFlags.map(\.text) == ["+½"])
        #expect(view.barRuler?.bar == 2)
        // Too short: a gap up to the end post.
        press("opt+4", in: window)
        ruler = try #require(view.barRuler)
        let gap = try #require(ruler.missing)
        #expect(abs(gap.maxX - ruler.post) < 0.01 && gap.width > 1)
        // Every ruler stays on the page, also for a line's last bar.
        press("cmd+right opt+1", in: window)
        ruler = try #require(view.barRuler)
        #expect((ruler.pieces.last?.maxX ?? 0) <= view.layout.width)
    }

    @Test func theViewMenuSwitchesEveryWindowAndIsRemembered() throws {
        defer { forget() }
        let setting = try setting()
        #expect(setting.style == .quiet)
        let (documentOne, one, _) = try window(setting)
        let (documentTwo, two, _) = try window(setting)
        defer {
            documentOne.close()
            documentTwo.close()
        }
        let view = try #require(MainMenu.make().items.first { $0.title == "View" }?.submenu)
        #expect(view.item(withTitle: "Bar Lengths")?.isSectionHeader == true)
        let quiet = try #require(view.item(withTitle: "Quiet"))
        let ruler = try #require(view.item(withTitle: "Beat Ruler"))
        #expect(one.validateMenuItem(quiet) && quiet.state == .on)
        #expect(one.validateMenuItem(ruler) && ruler.state == .off)
        #expect(NSApp.sendAction(try #require(ruler.action), to: one, from: ruler))
        #expect(one.score.scoreView.barLengths == .ruler)
        #expect(two.score.scoreView.barLengths == .ruler)
        #expect(two.validateMenuItem(ruler) && ruler.state == .on)
        #expect(try self.setting().style == .ruler)
        #expect(NSApp.sendAction(try #require(quiet.action), to: two, from: quiet))
        #expect(one.score.scoreView.barLengths == .quiet)
    }
}
