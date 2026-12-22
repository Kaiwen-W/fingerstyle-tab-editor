import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Naming sections in the bar panel (S4.2, choices C 1a 2a 3a).
@MainActor
@Suite struct SectionNameTests {
    private func window() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(
            document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        controller.score.cursor = start(ofBar: 2)
        return (document, controller, window)
    }

    private func start(ofBar bar: Int) -> TabCursor {
        TabCursor(bar: bar, tick: 0, string: 1, voice: 0, beat: 0)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    /// Types over what is selected in the field that has the keyboard.
    private func type(_ text: String, in window: NSWindow) throws {
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    private func name(_ controller: DocumentWindowController, _ bar: Int) -> String? {
        controller.score.song.measureHeaders[bar].marker?.title
    }

    @Test func theKeyOpensThePanelAtTheNameAndReturnSavesIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let (score, panel) = (controller.score, controller.barPanel)
        press("opt+b", in: window)
        #expect(controller.isBarPanelOpen && panel.focusedRow == .sectionName)
        try #require(panel.nameField.currentEditor() != nil)
        #expect(panel.nameField.stringValue.isEmpty && panel.nameField.placeholderString == "None")
        try type("Verse 2", in: window)
        press("return", in: window)
        #expect(name(controller, 2) == "Verse 2" && window.firstResponder === score.scoreView)
        #expect(controller.isBarPanelOpen && score.cursor.bar == 2)
        #expect(panel.nameField.stringValue == "Verse 2")
        let cell =
            controller.sidebar.sectionsTable.view(atColumn: 0, row: 1, makeIfNecessary: true)
            as? SectionCellView
        #expect(cell?.barLabel.stringValue == "bar 3")
        #expect(score.goTo.search?.search("verse 2", in: .all).results.first?.bar == 3)
        // Again: the name is selected, so typing replaces it; emptied, it goes.
        press("opt+b", in: window)
        try type("Solo", in: window)
        press("return", in: window)
        #expect(name(controller, 2) == "Solo")
        press("opt+b delete return", in: window)
        #expect(name(controller, 2) == nil)
        press("cmd+z cmd+z cmd+z", in: window)
        #expect(name(controller, 2) == nil && !document.isDocumentEdited)
    }

    @Test func escAndClickingElsewhereChangeNothing() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let (score, panel) = (controller.score, controller.barPanel)
        press("opt+b", in: window)
        try #require(panel.nameField.currentEditor() != nil)
        try type("Verse 2", in: window)
        press("esc", in: window)
        #expect(name(controller, 2) == nil && window.firstResponder === score.scoreView)
        #expect(panel.nameField.stringValue.isEmpty && controller.isBarPanelOpen)
        press("opt+b", in: window)
        try type("Verse 2", in: window)
        window.makeFirstResponder(score.scoreView)
        #expect(name(controller, 2) == nil && panel.nameField.stringValue.isEmpty)
        #expect(!document.isDocumentEdited)
    }

    /// Tab goes on to the next setting, as from the other fields, and keeps what was typed.
    @Test func tabSavesAndGoesOn() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("opt+b", in: window)
        try #require(controller.barPanel.nameField.currentEditor() != nil)
        try type("Verse 2", in: window)
        press("tab", in: window)
        #expect(name(controller, 2) == "Verse 2")
        #expect(controller.barPanel.beatsField.currentEditor() != nil)
    }

    @Test func aNameTheFileCannotHoldStaysToBeCorrected() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("opt+b", in: window)
        try #require(controller.barPanel.nameField.currentEditor() != nil)
        try type("副歌", in: window)
        press("return", in: window)
        #expect(controller.score.statusBar.stringValue.hasPrefix("“副” can't be saved"))
        #expect(controller.barPanel.focusedRow == .sectionName)
        #expect(controller.barPanel.nameField.currentEditor()?.string == "副歌")
        try type("Chorus", in: window)
        press("return", in: window)
        #expect(name(controller, 2) == "Chorus")
    }

    @Test func thePanelShowsTheNameOfTheCursorsBar() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("opt+b esc cmd+up", in: window)
        #expect(controller.barPanel.nameField.stringValue == "Intro")
        press("opt+right", in: window)
        #expect(controller.barPanel.nameField.stringValue.isEmpty)
    }

    /// 3a. The first click of the two has already put the cursor there.
    @Test func doubleClickingANameOpensIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let view = controller.score.scoreView
        func click(_ point: CGPoint, _ count: Int) throws {
            let place = CGPoint(
                x: view.tabOrigin.x + point.x * view.zoom, y: view.tabOrigin.y + point.y * view.zoom
            )
            view.mouseDown(
                with: try #require(
                    NSEvent.mouseEvent(
                        with: .leftMouseDown, location: view.convert(place, to: nil),
                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: count, pressure: 1)))
        }
        let line = try #require(view.layout.lineIndex(ofBar: 8).map { view.layout.lines[$0] })
        let label = try #require(line.labels.first { $0.kind == .sectionName }).frame
        let middle = CGPoint(x: label.midX, y: label.midY)
        try click(middle, 1)
        #expect(!controller.isBarPanelOpen)
        try click(middle, 2)
        #expect(controller.isBarPanelOpen && controller.score.cursor.bar == 8)
        #expect(controller.barPanel.focusedRow == .sectionName)
        #expect(controller.barPanel.nameField.stringValue == "Verse 1")
        // Anywhere else a double click is two clicks.
        press("esc", in: window)
        controller.barPanel.closeButton.performClick(nil)
        window.layoutIfNeeded()
        try click(CGPoint(x: 300, y: view.layout.lines[0].stringYs[2]), 2)
        #expect(!controller.isBarPanelOpen)
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("opt+b", in: window)
        try #require(controller.barPanel.nameField.currentEditor() != nil)
        try type("Verse 2", in: window)
        func shoot(_ name: String) throws {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s42/\(name)-\(look).png"))
            }
        }
        try shoot("typing")
        press("return", in: window)
        try shoot("saved")
        controller.setPanelWidth(52)
        try shoot("narrow")
        controller.setPanelWidth(150)
        try shoot("medium")
    }
}
