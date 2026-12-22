import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The box for the tuning and capo, opened from the tuning line in the sidebar or the menu (S3.8,
/// 1a 2a).
@MainActor
@Suite struct TuningBoxTests {
    private func window() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(type: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        press("3", in: window)
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func settings(_ controller: DocumentWindowController) -> TrackSettings {
        controller.score.editor.trackSettings
    }

    @Test func theTuningLineOpensItAndClosesIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let box = controller.score.tuningBox
        let button = controller.sidebar.tuningButton
        #expect(!box.isOpen && button.toolTip == "Change the tuning and capo")
        let line = controller.sidebar.trackDetail
        #expect(button.frame.contains(line.frame))
        button.performClick(nil)
        window.layoutIfNeeded()
        #expect(box.isOpen && !box.isHiddenOrHasHiddenAncestor && window.firstResponder === box)
        // Beside the line, over the tab.
        let place = box.convert(box.bounds, to: nil)
        let lineFrame = line.convert(line.bounds, to: nil)
        #expect(place.minX >= lineFrame.maxX && place.maxY >= lineFrame.midY)
        button.performClick(nil)
        #expect(!box.isOpen && window.firstResponder === controller.score.scoreView)
        // Esc, and a click in the tab, close it too.
        button.performClick(nil)
        press("esc", in: window)
        #expect(!box.isOpen && window.firstResponder === controller.score.scoreView)
        button.performClick(nil)
        window.makeFirstResponder(controller.score.scoreView)
        #expect(!box.isOpen)
    }

    @Test func presetsChangeTheTuningAndKeepTheFrets() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        controller.sidebar.tuningButton.performClick(nil)
        let box = controller.score.tuningBox
        #expect(box.presetButtons.map(\.title) == TuningPreset.all.map(\.name))
        try #require(box.presetButtons.count == 7)
        #expect(
            box.presetButtons.map { $0.state == .on } == [true] + Array(repeating: false, count: 6))
        box.presetButtons[3].performClick(nil)
        #expect(settings(controller).pitches == [38, 45, 50, 55, 57, 62])
        #expect(box.presetButtons.firstIndex { $0.state == .on } == 3)
        #expect((1...6).map { box.valueLabels[$0]?.stringValue } == ["D", "A", "G", "D", "A", "D"])
        // Everything that names the tuning follows: sidebar, song header, status bar.
        #expect(controller.sidebar.trackDetail.stringValue == "6 strings · D A D G A D")
        #expect(controller.score.tuningLabel.stringValue == "Tuning D A D G A D")
        #expect(controller.score.statusBar.stringValue.contains("High d string"))
        #expect(
            controller.score.song.tracks[0].measures[0].voices[0].beats[0].notes[0].value?.fret == 3
        )
        // One undo step, also while the box has the keyboard; the box follows.
        press("cmd+z", in: window)
        #expect(box.isOpen && settings(controller).pitches == [40, 45, 50, 55, 59, 64])
        #expect(box.presetButtons[0].state == .on)
        #expect(controller.sidebar.trackDetail.stringValue == "6 strings · E A D G B E")
    }

    @Test func everyStringAndTheCapoCanBeStepped() throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        controller.sidebar.tuningButton.performClick(nil)
        let box = controller.score.tuningBox
        for string in 1...6 {
            let before = settings(controller).pitches[6 - string]
            try #require(box.minusButtons[string]).performClick(nil)
            #expect(settings(controller).pitches[6 - string] == before - 1)
            try #require(box.plusButtons[string]).performClick(nil)
            try #require(box.plusButtons[string]).performClick(nil)
            #expect(settings(controller).pitches[6 - string] == before + 1)
        }
        #expect(box.presetButtons.allSatisfy { $0.state == .off })
        #expect(box.valueLabels[6]?.stringValue == "F")
        let capo = TuningBox.capoRow
        let (minus, plus) = (
            try #require(box.minusButtons[capo]), try #require(box.plusButtons[capo])
        )
        #expect(box.valueLabels[capo]?.stringValue == "none" && !minus.isEnabled)
        for _ in 0..<12 { plus.performClick(nil) }
        #expect(settings(controller).capo == 12 && box.valueLabels[capo]?.stringValue == "12")
        #expect(!plus.isEnabled && minus.isEnabled)
        #expect(controller.sidebar.trackDetail.stringValue.hasSuffix("· capo 12"))
    }

    @Test func theMenuOpensItAndTheArrowsWorkIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let menu = try #require(MainMenu.make().items.first { $0.title == "Technique" }?.submenu)
        let box = controller.score.tuningBox
        func choose(_ title: String) throws {
            let item = try #require(menu.item(withTitle: title))
            #expect(controller.score.validateMenuItem(item))
            _ = NSApp.sendAction(try #require(item.action), to: controller.score, from: item)
        }
        try choose("Capo…")
        #expect(box.isOpen && box.selectedRow == TuningBox.capoRow)
        press("right right right left", in: window)
        #expect(settings(controller).capo == 2)
        press("esc", in: window)
        try choose("Tuning…")
        #expect(box.isOpen && box.selectedRow == 6)
        press("left left", in: window)
        #expect(settings(controller).pitches == [38, 45, 50, 55, 59, 64])
        #expect(box.presetButtons[1].state == .on)  // Drop D
        press("down right", in: window)
        #expect(settings(controller).pitches[1] == 46)
        // Letters and numbers go nowhere while it is open.
        let song = controller.score.song
        press("m 5 x", in: window)
        #expect(controller.score.song == song && box.isOpen)
        press("return", in: window)
        #expect(!box.isOpen)
    }

    @Test func itFitsTheSmallestWindow() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        for size in [NSSize(width: 720, height: 420), NSSize(width: 1300, height: 800)] {
            window.setFrame(NSRect(origin: .zero, size: size), display: false)
            window.layoutIfNeeded()
            controller.score.openTuningBox(at: 6)
            window.layoutIfNeeded()
            let box = controller.score.tuningBox
            #expect(controller.score.scrollView.frame.contains(box.frame))
            for view in box.subviews where !view.isHidden {
                #expect(box.bounds.contains(view.frame))
            }
            press("esc", in: window)
        }
    }
}
