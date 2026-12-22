import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Selecting with the keyboard and the mouse, and copying, cutting and pasting (S3.9: C, 1a 2a 3a
/// 4a).
@MainActor
@Suite struct SelectionViewTests {
    /// Soft Spot, changed in memory only, with a clipboard of its own.
    private func window(
        clipboard: TabClipboard = TabClipboard()
    ) throws -> (DocumentWindowController, NSWindow) {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        let song = try #require(document.song)
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "soft-spot"),
            fileName: "soft-spot.gp5")
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        controller.score.clipboard = clipboard
        window.makeFirstResponder(controller.score.scoreView)
        return (controller, window)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func status(_ controller: DocumentWindowController) -> String {
        controller.score.statusBar.stringValue
    }

    private func measures(_ controller: DocumentWindowController) -> [Measure] {
        controller.score.song.tracks[0].measures
    }

    /// A mouse event over a moment of the tab.
    private func mouse(
        _ type: NSEvent.EventType, bar: Int, tick: Int, string: Int,
        in controller: DocumentWindowController, flags: NSEvent.ModifierFlags = []
    ) throws {
        let view = controller.score.scoreView
        let line = try #require(view.layout.lineIndex(ofBar: bar).map { view.layout.lines[$0] })
        let placed = try #require(line.bars.first { $0.index == bar })
        let point = CGPoint(
            x: view.tabOrigin.x + placed.x(atTick: tick) * view.zoom,
            y: view.tabOrigin.y + line.stringYs[string - 1] * view.zoom)
        let number = try #require(view.window).windowNumber
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: flags,
                timestamp: 0, windowNumber: number, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        default: view.mouseUp(with: event)
        }
    }

    // MARK: Selecting

    @Test func shiftAndTheArrowsSelect() throws {
        let (controller, window) = try window()
        defer { controller.close() }
        let score = controller.score
        press("opt+right shift+right", in: window)
        #expect(status(controller) == "Bar 2 · 2 beats selected · melody")
        #expect(score.cursor.bar == 1 && score.cursor == score.selection?.head)
        try #require(score.scoreView.selectionFrames.count == 1)
        let block = score.scoreView.selectionFrames[0]
        let cursor = try #require(score.scoreView.cursorFrame)
        #expect(block.minX < cursor.minX && block.maxX > cursor.maxX)
        press("shift+opt+right", in: window)
        #expect(status(controller) == "Bars 2–3 selected · both voices")
        // One block for each line of tab.
        press("shift+opt+right shift+opt+right", in: window)
        #expect(status(controller) == "Bars 2–5 selected · both voices")
        #expect(score.scoreView.selectionFrames.count == 2)
        press("esc", in: window)
        #expect(score.selection == nil && score.scoreView.selectionFrames.isEmpty)
        #expect(status(controller).hasPrefix("Bar 5 of 89"))
        press("shift+cmd+left", in: window)
        #expect(status(controller).contains("selected · melody"))
        press("shift+cmd+up", in: window)
        #expect(status(controller).hasPrefix("Bars 1–5 · "))
        press("shift+cmd+down", in: window)
        #expect(status(controller).hasPrefix("Bars 5–89 · "))
        // A plain arrow clears it, even where the cursor can go no further.
        press("cmd+up shift+down up up up", in: window)
        #expect(score.selection == nil && score.cursor.string == 1)
        press("shift+down up shift+down", in: window)
        #expect(status(controller).hasSuffix("· high e and B strings"))
        press("shift+cmd+right right", in: window)
        #expect(score.selection == nil)
    }

    @Test func theBarAndTheWholeSongAreSelectedWithoutMoving() throws {
        let (controller, window) = try window()
        defer { controller.close() }
        let score = controller.score
        press("opt+right right", in: window)
        let cursor = score.cursor
        press("cmd+b", in: window)
        #expect(status(controller) == "Bar 2 selected · both voices" && score.cursor == cursor)
        let scrolled = score.scrollView.documentVisibleRect.minY
        press("cmd+a", in: window)
        #expect(status(controller) == "Bars 1–89 selected · both voices")
        #expect(score.cursor == cursor)
        #expect(score.scrollView.documentVisibleRect.minY == scrolled)
        #expect(score.scoreView.selectionFrames.count == score.scoreView.layout.lines.count)
    }

    @Test func theMouseSelects() throws {
        let (controller, _) = try window()
        defer { controller.close() }
        let score = controller.score
        try mouse(.leftMouseDown, bar: 1, tick: 960, string: 1, in: controller)
        let start = score.cursor
        #expect(score.selection == nil)
        // A press that trembles selects nothing.
        try mouse(.leftMouseDragged, bar: 1, tick: 960, string: 1, in: controller)
        #expect(score.selection == nil)
        try mouse(.leftMouseDragged, bar: 2, tick: 0, string: 3, in: controller)
        #expect(score.selection?.anchor.bar == 1 && score.selection?.head.bar == 2)
        #expect(score.cursor.string == start.string && score.cursor.voice == start.voice)
        #expect(status(controller).hasPrefix("Bars 2–3 · "))
        try mouse(.leftMouseUp, bar: 2, tick: 0, string: 3, in: controller)
        #expect(score.selection != nil)
        try mouse(.leftMouseDown, bar: 1, tick: 0, string: 1, in: controller, flags: .shift)
        #expect(status(controller).hasPrefix("Bar 2 · "))
        try mouse(.leftMouseDown, bar: 1, tick: 0, string: 1, in: controller)
        #expect(score.selection == nil)
        try mouse(.leftMouseDown, bar: 3, tick: 0, string: 1, in: controller, flags: .shift)
        #expect(status(controller).hasPrefix("Bars 2–4 · "))
    }

    // MARK: Copy, cut and paste

    @Test func copiedBarsArePastedAndUndone() throws {
        let (controller, window) = try window()
        defer { controller.close() }
        let before = measures(controller)
        press("opt+right cmd+b cmd+c", in: window)
        #expect(status(controller) == "Copied bar 2." && controller.score.selection != nil)
        press("opt+right opt+right cmd+v", in: window)
        #expect(measures(controller).count == 90)
        #expect(controller.score.cursor.bar == 4 && controller.score.selection == nil)
        #expect(status(controller) == "Pasted bar 4. ⌘Z takes it out.")
        #expect(controller.sidebar.summary.stringValue.hasPrefix("90 bars"))
        press("cmd+z", in: window)
        #expect(measures(controller) == before && controller.score.cursor.bar == 3)
        // Over a selection, they go in at its start.
        press("cmd+up opt+right shift+opt+right shift+opt+right cmd+v", in: window)
        #expect(status(controller) == "Pasted bar 2. ⌘Z takes it out.")
        press("cmd+z cmd+up cmd+b cmd+x", in: window)
        #expect(measures(controller).count == 88 && status(controller).hasPrefix("Cut bar 1."))
        press("cmd+z", in: window)
        #expect(measures(controller) == before)
    }

    @Test func cutBeatsLeaveRestsAndAreRemovedByDelete() throws {
        let (controller, window) = try window()
        defer { controller.close() }
        let score = controller.score
        let before = measures(controller)
        press("opt+right shift+right", in: window)
        let first = try #require(score.selection?.anchor)
        press("cmd+x", in: window)
        let index = try #require(first.beat)
        #expect(measures(controller)[1].voices[0].beats[index].status == 2)
        #expect(measures(controller)[1].voices[1] == before[1].voices[1])
        #expect(score.selection == nil && score.cursor.tick == first.tick)
        press("cmd+v", in: window)
        #expect(
            measures(controller)[1].voices[0].beats[index].notes.map(\.string)
                == before[1].voices[0].beats[index].notes.map(\.string))
        press("cmd+z cmd+z cmd+up opt+right shift+right delete", in: window)
        #expect(measures(controller)[1].voices[0].beats[index].status == 2)
        press("cmd+z", in: window)
        #expect(measures(controller) == before)
    }

    @Test func typingActsAtTheCursorAndClearsTheSelection() throws {
        let (controller, window) = try window()
        defer { controller.close() }
        let before = measures(controller)
        press("opt+right shift+right shift+right 7", in: window)
        let cursor = controller.score.cursor
        #expect(controller.score.selection == nil)
        let changed = zip(before, measures(controller)).filter { $0 != $1 }.count
        #expect(changed == 1)
        #expect(controller.score.song.tracks[0].resolvedFrets()[1][0].joined().contains(7))
        press("cmd+z", in: window)
        #expect(measures(controller) == before && controller.score.cursor == cursor)
    }

    @Test func anotherSongTakesWhatWasCopied() throws {
        let clipboard = TabClipboard()
        let (first, firstWindow) = try window(clipboard: clipboard)
        defer { first.close() }
        let (second, secondWindow) = try window(clipboard: clipboard)
        defer { second.close() }
        press("cmd+v", in: secondWindow)
        #expect(status(second) == "There is nothing to paste. Copy something first.")
        press("cmd+c", in: firstWindow)
        #expect(status(first).hasPrefix("Nothing is selected."))
        press("opt+right cmd+b cmd+c", in: firstWindow)
        press("cmd+v", in: secondWindow)
        #expect(measures(second).count == 90 && measures(first).count == 89)
        #expect(measures(second)[0].voices[1] == measures(first)[1].voices[1])
    }

    @Test func theEditMenuWorksOnTheTab() throws {
        let (controller, window) = try window()
        defer { controller.close() }
        let score = controller.score
        let menu = try #require(MainMenu.make().items.first { $0.title == "Edit" }?.submenu)
        func choose(_ title: String) throws {
            let item = try #require(menu.item(withTitle: title))
            #expect(score.validateMenuItem(item))
            #expect(NSApp.sendAction(try #require(item.action), to: score, from: item))
        }
        try choose("Select Bar")
        try choose("Copy")
        try choose("Paste")
        #expect(measures(controller).count == 90)
        try choose("Select All")
        #expect(status(controller) == "Bars 1–90 selected · both voices")
        // While a word is typed in the Go to box they are the box's.
        press("cmd+f a", in: window)
        let copy = try #require(menu.item(withTitle: "Copy"))
        #expect(!score.validateMenuItem(copy))
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let (controller, window) = try window()
            defer { controller.close() }
            window.appearance = NSAppearance(named: appearance)
            controller.score.scoreView.isActive = true
            func write(_ name: String) throws {
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s39/\(name)-\(look).png"))
            }
            press("opt+right opt+right opt+right right right", in: window)
            for _ in 0..<7 { press("shift+right", in: window) }
            try write("beats")
            press("esc cmd+up opt+right shift+opt+right cmd+c", in: window)
            press("shift+opt+right", in: window)
            try write("bars")
            press(
                "esc cmd+up opt+right opt+down down down shift+down shift+right shift+right shift+right",
                in: window)
            try write("strings")
        }
    }
}
