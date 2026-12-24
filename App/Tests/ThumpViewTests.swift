import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Wrist thumps in the app: the W key, the menu, the panel and a selection (S4.1: A, 1a 2a 3b).
@MainActor
@Suite struct ThumpViewTests {
    /// A new song's window with 3 5 7 5 on the B string, the cursor on the first 5.
    private func window() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(type: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        press("down 3 opt+3 right 5 right 7 right 5 left left", in: window)
        try #require(controller.score.cursor.tick == 960 && controller.score.cursor.string == 2)
        return (document, controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    /// Which beats of the first bar's melody have one.
    private func thumps(_ controller: DocumentWindowController) -> [Bool] {
        controller.score.song.tracks[0].measures[0].voices[0].beats.map(\.hasThump)
    }

    private func status(_ controller: DocumentWindowController) -> String {
        controller.score.statusBar.stringValue
    }

    private func rings(_ controller: DocumentWindowController) -> Int {
        controller.score.scoreView.layout.lines.reduce(0) { $0 + $1.techniques.thumps.count }
    }

    @Test func wPutsOneOnAndTakesItOff() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        press("w", in: window)
        #expect(thumps(controller) == [false, true, false, false] && rings(controller) == 1)
        #expect(status(controller).hasSuffix("Fret 5 · Loudness f · Wrist thump"))
        press("w", in: window)
        #expect(controller.score.song == before && rings(controller) == 0)
        press("cmd+z cmd+z", in: window)
        #expect(controller.score.song == before)
        // ⇧W is kept for other hits (M8).
        press("shift+w", in: window)
        #expect(controller.score.song == before)
    }

    @Test func wInAFreePlaceWritesARest() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("right right shift+delete", in: window)
        try #require(thumps(controller).count == 3)
        press("right w", in: window)
        #expect(thumps(controller) == [false, false, false, true])
        #expect(status(controller).contains("Crotchet rest · Wrist thump"))
    }

    @Test func aWTypedInGoToIsNotAThump() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        press("cmd+f w", in: window)
        #expect(controller.score.song == before)
        #expect(controller.score.goTo.field.currentEditor()?.string == "w")
    }

    @Test func everySelectedBeatGetsOneAndStaysSelected() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        press("shift+right", in: window)
        let selection = try #require(controller.score.selection)
        let words = status(controller)
        press("w", in: window)
        #expect(thumps(controller) == [false, true, true, false])
        #expect(controller.score.selection == selection && status(controller) == words)
        press("w", in: window)
        #expect(controller.score.song == before && controller.score.selection == selection)
        press("w cmd+z", in: window)
        #expect(controller.score.song == before)
        // The other technique keys still act at the cursor only.
        press("shift+left a", in: window)
        #expect(controller.score.selection == nil)
    }

    @Test func theMenuHasItAfterPopAndTicksIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let menu = try #require(MainMenu.make().items.first { $0.title == "Technique" }?.submenu)
        let item = try #require(menu.item(withTitle: "Wrist thump"))
        #expect(item.keyEquivalent == "w" && item.keyEquivalentModifierMask == [])
        let index = menu.index(of: item)
        try #require(index > 0)
        #expect(menu.item(at: index - 1)?.title == "Pop")
        let score = controller.score
        #expect(score.validateMenuItem(item) && item.state == .off)
        _ = NSApp.sendAction(try #require(item.action), to: score, from: item)
        #expect(thumps(controller) == [false, true, false, false])
        #expect(score.validateMenuItem(item) && item.state == .on)
        item.target = score
        let letter = try #require(KeyStroke(name: "w")?.event(in: window))
        #expect(!menu.performKeyEquivalent(with: letter))
        score.goTo.open()
        #expect(!score.validateMenuItem(item))
    }

    @Test func thePanelsRightListHasIt() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        controller.toggleSidePanel(nil)
        let panel = controller.sidePanel
        panel.onTab?(.left)
        window.layoutIfNeeded()
        let button = try #require(panel.techniques.hitButtons[.thump])
        #expect(button.isHiddenOrHasHiddenAncestor)
        panel.onTab?(.right)
        window.layoutIfNeeded()
        #expect(!button.isHiddenOrHasHiddenAncestor)
        #expect(button.shownWords == ["Wrist thump", "W"])
        #expect(button.toolTip == "Wrist thump (W)")
        let pop = try #require(panel.techniques.buttons[.pop])
        #expect(button.frame.minX == pop.frame.minX && button.frame.minY == pop.frame.maxY)
        // Nothing is on top of it.
        for other in panel.techniques.buttons.values where !other.isHiddenOrHasHiddenAncestor {
            #expect(!other.frame.intersects(button.frame))
        }
        button.performClick(nil)
        #expect(thumps(controller) == [false, true, false, false] && button.state == .on)
        #expect(window.firstResponder === controller.score.scoreView)
        // On a rest too.
        press("delete", in: window)
        #expect(thumps(controller)[1] && button.state == .on)
        press("right", in: window)
        #expect(button.state == .off)
        for width in stride(from: SidePanelViewController.narrowest, through: 340, by: 16) {
            controller.setPanelWidth(width)
            window.layoutIfNeeded()
            #expect(!button.isHiddenOrHasHiddenAncestor)
            #expect(button.neededWidth <= button.bounds.width + 0.5, "\(width)")
        }
    }

    /// Where the melody has no stem at the cursor, its bracket is drawn next to the strings.
    @Test func theCursorsBracketDoesNotCrossTheRing() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let view = controller.score.scoreView
        // On a rest: a ring in the row; with a tapped beat in the thumb, one above the row.
        press("r w", in: window)
        for keys in ["", "opt+down down down down 3 shift+t opt+up"] {
            press(keys, in: window)
            let line = view.layout.lines[0]
            try #require(line.techniques.thumps.count == 1)
            let ring = line.techniques.thumps[0].frame
            let frame = CGRect(
                x: view.tabOrigin.x + ring.minX * view.zoom,
                y: view.tabOrigin.y + ring.minY * view.zoom, width: ring.width * view.zoom,
                height: ring.height * view.zoom)
            let bracket = try #require(view.cursorBracketFrame)
            #expect(bracket.minX < frame.midX && bracket.maxX > frame.midX)
            #expect(bracket.minY < frame.minY - 3.5 * view.zoom)  // its hooks end above the ring
            #expect(bracket.minY >= view.tabOrigin.y + line.top * view.zoom)
        }
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("a w right right w left w", in: window)
        controller.toggleSidePanel(nil)
        controller.sidePanel.onTab?(.right)
        for (width, name) in [(CGFloat(244), "panel"), (52, "panel-narrow")] {
            controller.setPanelWidth(width)
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s41/\(name)-\(look).png"))
            }
        }
    }
}
