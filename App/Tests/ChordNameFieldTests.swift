import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Typing chord names on the page (S4.3, choices A 1a 2a 3b).
@MainActor
@Suite struct ChordNameFieldTests {
    private func window(
        _ url: URL = TestFiles.softSpot
    ) throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(
            document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller, window)
    }

    /// A new song with four crotchets on the B string.
    private func newWindow() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(type: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(
            document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        press("down opt+3 3 right 5 right 7 right 5 cmd+up", in: window)
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func type(_ text: String, in window: NSWindow) throws {
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    private func names(_ controller: DocumentWindowController) -> [String?] {
        controller.score.song.tracks[0].measures[0].voices[0].beats.map(\.chordName)
    }

    private func status(_ controller: DocumentWindowController) -> String {
        controller.score.statusBar.stringValue
    }

    @Test func cOpensAFieldAboveTheBeatAndReturnSaves() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        try #require(names(controller) == [nil, nil, nil, nil])
        press("right c", in: window)
        let field = score.chordField
        try #require(field.isOpen && field.field.currentEditor() != nil)
        #expect(
            status(controller)
                == "Chord name for bar 1, beat 2 · Return saves · Tab saves and goes on · Esc changes nothing"
        )
        let line = score.scoreView.layout.lines[0]
        let zoom = score.scoreView.zoom
        let x = score.scoreView.tabOrigin.x + line.bars[0].x(atTick: 960) * zoom
        #expect(abs(field.frame.midX - x) < 1)
        try type("Am7", in: window)
        press("return", in: window)
        #expect(names(controller) == [nil, "Am7", nil, nil])
        #expect(!field.isOpen && window.firstResponder === score.scoreView)
        #expect(score.cursor.tick == 960)
        // Again: the name is selected, so typing replaces it; emptied, it goes.
        press("c", in: window)
        #expect(field.field.stringValue == "Am7" && field.suggestions.isEmpty)
        try type("D/F#", in: window)
        press("return c", in: window)
        #expect(names(controller)[1] == "D/F#")
        press("delete return", in: window)
        #expect(names(controller)[1] == nil)
        press("cmd+z cmd+z", in: window)
        #expect(names(controller)[1] == "Am7")
    }

    /// The field's letters lie where the name is drawn after Return.
    @Test func theFieldIsWhereTheNameWillBe() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let view = controller.score.scoreView
        for zoom in [1, 1.5] as [CGFloat] {
            controller.score.zoom = zoom
            press("c", in: window)
            let field = controller.score.chordField
            try #require(field.isOpen)
            #expect(field.field.font?.pointSize == view.layout.style.sectionFontSize * zoom)
            press("esc", in: window)
            let baseline = view.tabOrigin.y + view.layout.lines[0].chordBaseline * zoom
            #expect(abs(field.frame.minY + field.baseline - baseline) < 1)
        }
    }

    @Test func tabSavesAndGoesOnAndShiftTabGoesBack() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("c", in: window)
        try #require(score.chordField.isOpen)
        try type("G", in: window)
        press("tab", in: window)
        try #require(score.chordField.isOpen && score.cursor.tick == 960)
        press("tab", in: window)  // nothing here
        try type("C", in: window)
        press("tab", in: window)
        try type("D7", in: window)
        press("shift+tab", in: window)
        #expect(score.cursor.tick == 1920 && score.chordField.field.stringValue == "C")
        try type("Cm", in: window)
        press("return", in: window)
        #expect(names(controller) == ["G", nil, "Cm", "D7"])
        press("cmd+z", in: window)
        #expect(names(controller) == ["G", nil, "C", "D7"])
        // From the song's last beat there is nowhere to go on to.
        press("cmd+down c", in: window)
        try type("Em", in: window)
        press("tab", in: window)
        #expect(names(controller)[3] == "Em" && !score.chordField.isOpen)
        #expect(window.firstResponder === score.scoreView)
        press("cmd+up c shift+tab", in: window)
        #expect(!score.chordField.isOpen)
    }

    @Test func escAndClickingElsewhereChangeNothing() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        let before = score.song
        press("c", in: window)
        try #require(score.chordField.isOpen)
        try type("G", in: window)
        press("esc", in: window)
        #expect(!score.chordField.isOpen && window.firstResponder === score.scoreView)
        #expect(status(controller).hasPrefix("Bar 1 of 1"))
        press("c", in: window)
        try type("G", in: window)
        window.makeFirstResponder(score.scoreView)
        #expect(!score.chordField.isOpen && score.song == before)
        // Something else moved the cursor: the field doesn't stay behind.
        press("c", in: window)
        try type("G", in: window)
        score.cursor = TabCursor(bar: 0, tick: 1920, string: 2, voice: 0, beat: 2)
        #expect(!score.chordField.isOpen && score.song == before)
    }

    @Test func aRefusedNameStaysToBeCorrected() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("c", in: window)
        try #require(score.chordField.isOpen)
        try type("F♯m", in: window)
        press("tab", in: window)
        #expect(status(controller).hasPrefix("Type # for sharp"))
        #expect(score.chordField.isOpen && score.cursor.tick == 0)
        try type("F#m", in: window)
        press("return", in: window)
        #expect(names(controller)[0] == "F#m")
    }

    /// 3b.
    @Test func namesOfTheSongAreOfferedWhileTyping() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let field = score.chordField
        press("right c", in: window)
        try #require(field.isOpen)
        #expect(field.suggestions.isEmpty)
        try type("Em", in: window)
        #expect(field.suggestions == ["Em7", "Em9", "Em11"] && field.chosen == nil)
        press("down down", in: window)
        #expect(field.chosen == 1)
        press("down down up", in: window)
        #expect(field.chosen == 1)
        press("up up", in: window)
        #expect(field.chosen == nil)  // back in the field
        press("down return", in: window)
        #expect(score.editor.chordName(at: score.cursor) == "Em7" && !field.isOpen)
        // Return on its own keeps what was typed.
        press("c", in: window)
        try type("Em", in: window)
        press("return", in: window)
        #expect(score.editor.chordName(at: score.cursor) == "Em")
        // One clicked is saved.
        press("c", in: window)
        try type("Gm", in: window)
        #expect(field.suggestions == ["Gmaj7", "Gmaj9"])
        field.choose(1)
        #expect(score.editor.chordName(at: score.cursor) == "Gmaj9" && !field.isOpen)
        #expect(window.firstResponder === score.scoreView)
    }

    @Test func aRestIsWrittenOnlyWhenTheNameIsSaved() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("cmd+down shift+delete", in: window)
        press("cmd+down right", in: window)
        try #require(score.cursor.beat == nil && names(controller).count == 3)
        press("c esc", in: window)
        #expect(names(controller).count == 3)
        press("c", in: window)
        try type("C", in: window)
        press("return", in: window)
        #expect(names(controller) == [nil, nil, nil, "C"])
        press("cmd+z", in: window)
        #expect(names(controller).count == 3)
    }

    /// First what is being typed, then the names before it.
    @Test func undoWhileTyping() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("c", in: window)
        try #require(score.chordField.isOpen)
        try type("G", in: window)
        press("tab", in: window)
        try type("C", in: window)
        score.undoEdit(nil)
        #expect(score.chordField.isOpen && score.chordField.field.stringValue.isEmpty)
        #expect(names(controller)[0] == "G")
        score.undoEdit(nil)
        #expect(!score.chordField.isOpen && names(controller)[0] == nil)
        #expect(window.firstResponder === score.scoreView)
    }

    @Test func doubleClickingANameOpensIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let view = score.scoreView
        let chord = try #require(view.layout.lines[0].techniques.chords.last)
        let place = CGPoint(
            x: view.tabOrigin.x + chord.frame.midX * view.zoom,
            y: view.tabOrigin.y + chord.frame.midY * view.zoom)
        for count in [1, 2] {
            #expect(!score.chordField.isOpen)
            view.mouseDown(
                with: try #require(
                    NSEvent.mouseEvent(
                        with: .leftMouseDown, location: view.convert(place, to: nil),
                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: count, pressure: 1)))
        }
        #expect(score.chordField.isOpen && score.chordField.field.stringValue == chord.name)
        #expect(score.editor.chordName(at: score.cursor) == chord.name)
    }

    // MARK: The menu

    @Test func theMenuConvertsTextChords() throws {
        let (document, controller, window) = try window(
            TestFiles.url("gp5-examples/no-punctuation.gp5"))
        defer { document.close() }
        let score = controller.score
        let menu = try #require(MainMenu.make().items.first { $0.title == "Note" }?.submenu)
        let convert = try #require(menu.item(withTitle: "Convert Text Chords"))
        let name = try #require(menu.item(withTitle: "Chord Name…"))
        #expect(score.validateMenuItem(convert) && score.validateMenuItem(name))
        _ = NSApp.sendAction(try #require(convert.action), to: score, from: convert)
        #expect(
            status(controller) == "157 text chords are now chord names. ⌘Z turns them back.")
        #expect(!score.validateMenuItem(convert))
        press("cmd+z", in: window)
        #expect(score.validateMenuItem(convert) && !document.isDocumentEdited)
        _ = NSApp.sendAction(try #require(name.action), to: score, from: name)
        #expect(score.chordField.isOpen)
        #expect(!score.validateMenuItem(convert) && !score.validateMenuItem(name))
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        func shoot(_ name: String) throws {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s43/\(name)-\(look).png"))
            }
        }
        press("right right right c", in: window)
        try #require(controller.score.chordField.isOpen)
        try shoot("field")
        try type("Em", in: window)
        press("down", in: window)
        try shoot("typing")
        press("return", in: window)
        try shoot("saved")
    }
}
