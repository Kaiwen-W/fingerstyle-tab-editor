import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Dynamics in the app (S8.1: A, 1a 2a 3b): the keys, the menu, the panel, a selection, and the
/// Show Dynamics setting.
@MainActor
@Suite struct DynamicsViewTests {
    private let suite = "TabEditorTests-\(UUID().uuidString)"

    /// A new song's window with 3 5 7 5 on the B string, all f, the cursor on the first 5.
    private func window() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(type: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        press("down 3 opt+3 right 5 right 7 right 5 left left", in: window)
        try #require(controller.score.cursor.tick == 960 && levels(controller) == [6, 6, 6, 6])
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    /// A typed note in a new song stores nothing, which plays as f (6).
    private func levels(_ controller: DocumentWindowController) -> [Int8] {
        controller.score.song.tracks[0].measures[0].voices[0].beats.flatMap(\.notes)
            .map { $0.dynamic ?? 6 }
    }

    private func letters(_ controller: DocumentWindowController) -> [Dynamic] {
        controller.score.scoreView.layout.lines.flatMap(\.dynamics).map(\.level)
    }

    private func status(_ controller: DocumentWindowController) -> String {
        controller.score.statusBar.stringValue
    }

    private func menu(_ title: String) throws -> NSMenu {
        try #require(MainMenu.make().items.first { $0.title == title }?.submenu)
    }

    @Test func theKeysMakeTheBeatLouderAndSofter() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        #expect(letters(controller) == [.f])
        press("shift+,", in: window)
        #expect(levels(controller) == [6, 7, 6, 6])
        #expect(status(controller).hasSuffix("Fret 5 · Loudness ff"))
        press("shift+. shift+.", in: window)
        #expect(levels(controller) == [6, 5, 6, 6])
        press("cmd+z cmd+z cmd+z", in: window)
        #expect(levels(controller) == [6, 6, 6, 6])
        // A real keyboard sends < and > with Shift down.
        #expect(controller.score.handle(KeyStroke(.character("<"), .shift)))
        #expect(levels(controller) == [6, 7, 6, 6])
        #expect(controller.score.handle(KeyStroke(.character(">"), .shift)))
        #expect(levels(controller) == [6, 6, 6, 6])
        // The full stop alone still makes the note dotted.
        press(".", in: window)
        #expect(levels(controller) == [6, 6, 6, 6])
        #expect(status(controller).contains("Dotted crotchet"))
    }

    @Test func atTheEndOfTheScaleTheStatusBarSaysWhy() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("shift+, shift+, shift+,", in: window)
        #expect(levels(controller) == [6, 8, 6, 6])
        #expect(status(controller) == "This is already as loud as it goes (fff).")
    }

    @Test func aSelectionMovesTogetherAndStaysSelected() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("shift+, cmd+b", in: window)
        let selection = try #require(controller.score.selection)
        controller.score.useDynamic(.p)
        #expect(levels(controller) == [3, 4, 3, 3] && letters(controller) == [.p])
        #expect(controller.score.selection == selection)
        press("shift+.", in: window)
        #expect(levels(controller) == [2, 3, 2, 2] && controller.score.selection == selection)
        controller.score.useDynamic(.f)
        press("cmd+b", in: window)
        controller.score.useDynamic(.pp)
        press("shift+. shift+.", in: window)
        #expect(levels(controller) == [1, 1, 1, 1])
        #expect(
            status(controller) == "Some notes went only as far as ppp, the softest there is.")
        #expect(controller.score.selection != nil)
    }

    @Test func theMenuHasThemAndTicksTheNotesOwn() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let dynamics = try #require(menu("Technique").item(withTitle: "Dynamics")?.submenu)
        #expect(
            dynamics.items.map(\.title)
                == ["pp", "p", "mp", "mf", "f", "ff", "", "Louder", "Softer"])
        let louder = try #require(dynamics.item(withTitle: "Louder"))
        let softer = try #require(dynamics.item(withTitle: "Softer"))
        #expect(louder.keyEquivalent == "," && louder.keyEquivalentModifierMask == .shift)
        #expect(softer.keyEquivalent == "." && softer.keyEquivalentModifierMask == .shift)
        let score = controller.score
        func ticked() -> [String] {
            dynamics.items.filter { score.validateMenuItem($0) && $0.state == .on }.map(\.title)
        }
        #expect(ticked() == ["f"])
        let mp = try #require(dynamics.item(withTitle: "mp"))
        _ = NSApp.sendAction(try #require(mp.action), to: score, from: mp)
        #expect(levels(controller) == [6, 4, 6, 6] && ticked() == ["mp"])
        _ = NSApp.sendAction(try #require(louder.action), to: score, from: louder)
        #expect(levels(controller) == [6, 5, 6, 6])
        // The menu shows its keys but leaves them to the tab.
        let key = try #require(KeyStroke(name: "shift+,")?.event(in: window))
        #expect(!dynamics.performKeyEquivalent(with: key))
    }

    @Test func thePanelHasThemInTheRightHandsList() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        controller.score.toggleTechniquePanel(nil)
        let panel = controller.sidePanel.techniques
        panel.hand = .right
        window.layoutIfNeeded()
        let buttons = Dynamic.offered.compactMap { panel.dynamicButtons[$0] }
        #expect(buttons.map(\.title) == ["pp", "p", "mp", "mf", "f", "ff"])
        try #require(buttons.count == 6)
        #expect(buttons.filter(\.isHidden).isEmpty)
        #expect(buttons.map { $0.state == .on } == [false, false, false, false, true, false])
        buttons[0].performClick(nil)
        #expect(levels(controller) == [6, 2, 6, 6] && buttons[0].state == .on)
        #expect(window.firstResponder === controller.score.scoreView)
        // On an empty string it shows the beat's; on a rest, none.
        press("up", in: window)
        #expect(buttons[0].state == .on)
        press("down r", in: window)
        #expect(buttons.filter { $0.state == .on }.isEmpty)
        // Still there as symbols, and not in the left hand's list.
        panel.detail = .symbols
        panel.view.layoutSubtreeIfNeeded()
        #expect(buttons.filter(\.isHidden).isEmpty)
        panel.hand = .left
        panel.view.layoutSubtreeIfNeeded()
        #expect(buttons.filter { !$0.isHidden }.isEmpty)
    }

    @Test func showDynamicsIsOnAndRememberedForEveryWindow() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let setting = TechniqueSetting(defaults: defaults)
        #expect(setting.showDynamics && setting.style.showDynamics)
        let song = try GP5.read(Array(Data(contentsOf: TestFiles.softSpot)))
        let windows = (0..<2).map { _ in
            DocumentWindowController(
                song: song, overview: SongOverview(song, fileName: ""), fileName: "",
                techniques: setting)
        }
        defer { for window in windows { window.close() } }
        #expect(windows.map(letters) == [[.mf, .mp, .mf, .f, .mf], [.mf, .mp, .mf, .f, .mf]])
        let item = try #require(menu("View").item(withTitle: "Show Dynamics"))
        #expect(windows[0].validateMenuItem(item) && item.state == .on)
        let action = try #require(item.action)
        _ = NSApp.sendAction(action, to: windows[0], from: item)
        #expect(windows.map(letters) == [[], []])
        #expect(windows[1].validateMenuItem(item) && item.state == .off)
        #expect(!TechniqueSetting(defaults: defaults).showDynamics)
        #expect(windows[0].score.song == song)
        // The status bar still names the loudness, here of the 12 on the B string.
        windows[0].score.cursor.string = 2
        #expect(status(windows[0]).hasSuffix("· Fret 12 · Loudness f"))
        _ = NSApp.sendAction(action, to: windows[1], from: item)
        #expect(windows.map { letters($0).count } == [5, 5])
        #expect(TechniqueSetting(defaults: defaults).showDynamics)
    }
}
