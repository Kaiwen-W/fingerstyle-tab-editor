import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Writing the words in a box over the page (S4.4, choices B 1a 2a 3a).
@MainActor
@Suite struct LyricsBoxTests {
    private typealias Window = (TabDocument, DocumentWindowController, NSWindow)

    private func window(for document: TabDocument) throws -> Window {
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller, window)
    }

    private func window(_ url: URL) throws -> Window {
        try window(for: TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier))
    }

    /// A new song with four crotchets on the B string.
    private func newWindow() throws -> Window {
        let new = try window(for: TabDocument(type: TabDocument.typeIdentifier))
        press("down opt+3 3 right 5 right 7 right 5 cmd+up", in: new.2)
        try #require(new.1.score.song.lyricNotes(track: 0).count == 4)
        return new
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func type(_ text: String, in window: NSWindow) throws {
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    /// macOS makes one undo step of all that happens in one event, and starts another for the
    /// next one. Tests have no events.
    private func endOfEvent(_ box: LyricsBox) {
        guard let typing = box.textView.undoManager else { return }
        while typing.groupingLevel > 0 { typing.endUndoGrouping() }
        typing.beginUndoGrouping()
    }

    private func drawn(_ controller: DocumentWindowController) -> [String] {
        controller.score.scoreView.layout.lines.flatMap { $0.lyrics.words.map(\.text) }
    }

    private func stored(_ controller: DocumentWindowController) -> String {
        controller.score.song.header.lyrics.lines[0].text
    }

    private func status(_ controller: DocumentWindowController) -> String {
        controller.score.statusBar.stringValue
    }

    @Test func wordsAppearAsTheyAreTypedAndDoneIsOneStep() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        let box = score.lyricsBox
        press("right opt+l", in: window)
        try #require(box.isOpen && window.firstResponder === box.textView)
        #expect(status(controller) == "Writing lyrics · Done saves · Cancel changes nothing")
        #expect(
            box.textView.string == " "
                && box.place.stringValue == "The text cursor is at bar 1, beat 2.")
        try type("qui-et", in: window)
        #expect(drawn(controller) == ["qui", "et"] && stored(controller).isEmpty)
        #expect(score.cursor.tick == 1920 && score.scoreView.writtenWord?.tick == 1920)
        #expect(box.place.stringValue == "“et” is at bar 1, beat 3.")
        try type(" hill and far", in: window)
        #expect(
            box.place.stringValue
                == "There is no melody note left for this place. "
                + "2 words have no note, so they aren’t shown on the tab.")
        press("delete delete delete delete", in: window)
        #expect(
            box.place.stringValue.hasSuffix("1 word has no note, so it isn’t shown on the tab."))
        press("cmd+return", in: window)
        #expect(!box.isOpen && window.firstResponder === score.scoreView)
        #expect(
            stored(controller) == " qui-et hill and" && drawn(controller) == ["qui", "et", "hill"])
        #expect(score.editor.undoName == "Add Lyrics" && score.scoreView.writtenWord == nil)
        press("cmd+z", in: window)
        #expect(stored(controller).isEmpty && drawn(controller).isEmpty && score.cursor.tick == 960)
        press("shift+cmd+z", in: window)
        #expect(drawn(controller) == ["qui", "et", "hill"])
    }

    @Test func cancelChangesNothing() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        let name = score.editor.undoName
        for cancel in [
            { press("esc", in: window) }, { score.lyricsBox.cancelButton.performClick(nil) },
        ] {
            press("opt+l", in: window)
            try type("one two", in: window)
            try #require(drawn(controller) == ["one", "two"] && score.cursor.tick == 960)
            cancel()
            #expect(!score.lyricsBox.isOpen && drawn(controller).isEmpty)
            #expect(score.cursor.tick == 0 && score.editor.undoName == name)
            #expect(document.song == score.song && window.firstResponder === score.scoreView)
        }
    }

    @Test func clickingANoteGoesToItsWord() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("opt+l", in: window)
        try type("one two", in: window)
        score.scoreView.onClick?(.init(bar: 0, tick: 0, string: 2, voice: nil))
        #expect(score.lyricsBox.textView.selectedRange() == NSRange(location: 0, length: 0))
        #expect(score.cursor.tick == 0 && window.firstResponder === score.lyricsBox.textView)
        // Past the last word: spaces lead there.
        score.scoreView.onClick?(.init(bar: 0, tick: 2880, string: 2, voice: 1))
        try type("four", in: window)
        #expect(score.lyricsBox.textView.string == "one two  four")
        #expect(score.cursor.tick == 2880 && score.lyricsBox.isOpen)
    }

    @Test func lettersThatCannotBeStoredKeepTheBoxOpen() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let box = controller.score.lyricsBox
        press("opt+l", in: window)
        try type("one 和", in: window)
        box.doneButton.performClick(nil)
        #expect(box.isOpen && box.textView.string == "one 和" && stored(controller).isEmpty)
        #expect(box.place.stringValue == "A GP5 file can’t store “和”. Take it out to press Done.")
        #expect(throws: (any Error).self) { try document.data(ofType: TabDocument.typeIdentifier) }
        press("delete", in: window)
        #expect(!box.place.stringValue.contains("GP5"))
        press("cmd+return", in: window)
        #expect(!box.isOpen && stored(controller) == "one")
    }

    @Test func undoInTheBoxTakesBackTyping() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        let before = score.song
        press("opt+l", in: window)
        try type("one", in: window)
        score.lyricsBox.textView.breakUndoCoalescing()
        endOfEvent(score.lyricsBox)
        try type(" two", in: window)
        press("cmd+z", in: window)
        #expect(score.lyricsBox.textView.string == "one" && drawn(controller) == ["one"])
        press("shift+cmd+z", in: window)
        #expect(score.lyricsBox.textView.string == "one two")
        press("cmd+z cmd+z cmd+z cmd+z", in: window)
        #expect(score.lyricsBox.isOpen && score.song == before)
        // The menu's Undo does the same.
        #expect(score.lyricsBox.textView.string.isEmpty)
        score.redoEdit(nil)
        #expect(score.lyricsBox.textView.string == "one")
    }

    /// ⌘S, closing the window and crash recovery all use the document's song.
    @Test func wordsBeingTypedAreNotLost() async throws {
        let folder = try TestFiles.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        press("opt+l", in: window)
        try type("one two", in: window)
        #expect(document.isDocumentEdited)
        let file = folder.appendingPathComponent("words.gp5")
        try await document.save(to: file, ofType: TabDocument.typeIdentifier, for: .saveAsOperation)
        let saved = try GP5.read(Array(Data(contentsOf: file)))
        #expect(saved.header.lyrics.lines[0].text == "one two")
        #expect(controller.score.lyricsBox.isOpen && !document.isDocumentEdited)
        press("esc", in: window)
        #expect(document.isDocumentEdited && document.song?.header.lyrics.lines[0].text == "")
    }

    /// Using a panel is another edit: the words are saved first, as Done does.
    @Test func otherControlsSaveTheWordsFirst() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("opt+l", in: window)
        try type("one", in: window)
        controller.sidePanel.techniques.onUse?(.palmMute)
        #expect(!score.lyricsBox.isOpen && stored(controller) == "one")
        #expect(score.editor.undoName != "Add Lyrics")
        press("cmd+z", in: window)
        #expect(score.editor.undoName == "Add Lyrics")
        // Not while there is a letter that can't be saved.
        press("opt+l", in: window)
        try type("和", in: window)
        let song = score.song
        controller.sidePanel.techniques.onUse?(.palmMute)
        #expect(score.lyricsBox.isOpen && score.song == song)
    }

    @Test func pastedTextIsTidiedButOwnTextIsNot() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let view = controller.score.lyricsBox.textView
        press("opt+l", in: window)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("  one\t two\r\n\r\nthree ", forType: .string)
        #expect(view.readSelection(from: pasteboard, type: .string))
        #expect(view.string == "one two\nthree")
        // Copied in the box, an extra space still skips a note.
        view.string = "a  b"
        view.selectAll(nil)
        #expect(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
        view.setSelectedRange(NSRange(location: 4, length: 0))
        #expect(view.readSelection(from: pasteboard, type: .string))
        #expect(view.string == "a  ba  b")
    }

    @Test func theNoteStaysVisibleAboveTheBox() throws {
        let (document, controller, window) = try window(TestFiles.softSpot)
        defer { document.close() }
        let score = controller.score
        for bar in [0, 20, 60] {
            score.cursor = score.cursorMap.moved(score.cursor, .firstMoment(ofBar: bar))
            press("opt+l", in: window)
            try #require(score.lyricsBox.isOpen)
            try type("word", in: window)
            window.layoutIfNeeded()
            let line = try #require(score.scoreView.cursorLineFrame())
            let shown = score.view.convert(line, from: score.scoreView)
            #expect(shown.minY >= score.lyricsBox.frame.maxY, "bar \(bar)")
            #expect(shown.maxY <= score.scrollView.frame.maxY, "bar \(bar)")
            press("esc", in: window)
            #expect(score.scrollView.contentInsets.bottom == 0)
        }
    }

    @Test func wordsNeedAMelodyNote() throws {
        let (document, controller, window) = try window(
            for: TabDocument(type: TabDocument.typeIdentifier))
        defer { document.close() }
        press("opt+l", in: window)
        #expect(!controller.score.lyricsBox.isOpen)
        #expect(status(controller) == "There are no melody notes to put words under yet.")
    }

    @Test func theNoteMenuOpensItAndIsGreyWhileItIsOpen() throws {
        let (document, controller, _) = try newWindow()
        defer { document.close() }
        let score = controller.score
        let item = try #require(NoteMenu.make().item(withTitle: "Lyrics"))
        #expect(item.keyEquivalent == "l" && item.keyEquivalentModifierMask == .option)
        #expect(score.validateMenuItem(item))
        NSApp.sendAction(try #require(item.action), to: score, from: item)
        #expect(score.lyricsBox.isOpen && !score.validateMenuItem(item))
    }

    @Test func goToFindsAWordAndItsNote() throws {
        let (document, controller, window) = try newWindow()
        defer { document.close() }
        let score = controller.score
        press("opt+l", in: window)
        try type("one two three", in: window)
        press("cmd+return cmd+up cmd+f cmd+l", in: window)
        try #require(score.goTo.isOpen && score.goTo.kind == .lyrics)
        try type("thr", in: window)
        #expect(score.goTo.outcome.results.map(\.title) == ["three"])
        press("return", in: window)
        #expect(score.cursor.tick == 1920 && score.cursor.voice == 0 && score.cursor.string == 2)
        // The words moved with an edit: so does what Go to finds.
        press("cmd+up shift+delete cmd+f cmd+l", in: window)
        #expect(score.goTo.outcome.results.first?.note?.tick == 960)
    }

    @Test func pictures() throws {
        let (document, controller, window) = try window(TestFiles.softSpot)
        defer { document.close() }
        func shoot(_ name: String) throws {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s44/\(name)-\(look).png"))
            }
        }
        let score = controller.score
        score.cursor = score.cursorMap.moved(score.cursor, .firstMoment(ofBar: 9))
        press("opt+l", in: window)
        try #require(score.lyricsBox.isOpen)
        try type("Morn-ing light on the qui-et hill, the wind is call-ing still", in: window)
        try shoot("box")
        try type(" 和", in: window)
        score.lyricsBox.doneButton.performClick(nil)
        try shoot("refused")
        press("delete delete cmd+return", in: window)
        try shoot("done")
        press("cmd+f cmd+l", in: window)
        try type("the", in: window)
        try shoot("goto")
    }
}
