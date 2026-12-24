import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The Technique menu, its keys, the panel shared with the bar settings, and the grace note box
/// (S3.7, look B with 1a 2a 3b 4a and a panel that can be made narrow).
@MainActor
@Suite struct TechniquePanelTests {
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

    private func on(_ controller: DocumentWindowController) -> Set<Technique> {
        controller.score.editor.techniques(at: controller.score.cursor)?.on ?? []
    }

    /// The panel open on Note at `width`.
    private func open(_ controller: DocumentWindowController, width: CGFloat? = nil) throws {
        controller.toggleSidePanel(nil)
        try #require(controller.isPanelOpen)
        if let width { controller.setPanelWidth(width) }
        controller.window?.layoutIfNeeded()
    }

    private func techniqueMenu() throws -> NSMenu {
        try #require(MainMenu.make().items.first { $0.title == "Technique" }?.submenu)
    }

    // MARK: Keys and menu

    /// Every key of plan.md §5, S3.7: on, off again, and the song as it was.
    @Test func everyKeyPutsItsTechniqueOnAndTakesItOff() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let keys: [(String, Technique)] = [
            ("h", .hammer), ("s", .legatoSlide), ("shift+s", .shiftSlide),
            ("opt+/", .slideInFromBelow), ("opt+\\", .slideInFromAbove), ("/", .slideOutUp),
            ("\\", .slideOutDown), ("shift+b", .bendRelease), ("v", .vibrato),
            ("shift+v", .wideVibrato), ("x", .dead), ("g", .ghost), ("n", .naturalHarmonic),
            ("shift+n", .artificialHarmonic), ("opt+n", .tappedHarmonic), ("a", .accent),
            ("shift+a", .heavyAccent), ("k", .staccato), ("t", .tie),
        ]
        for (key, technique) in keys {
            let before = controller.score.song
            press(key, in: window)
            #expect(on(controller) == [technique], "\(key)")
            press("cmd+z", in: window)
            #expect(controller.score.song == before)
            press("shift+cmd+z", in: window)
            press(key, in: window)
            #expect(on(controller) == [], "\(key)")
            press("cmd+z cmd+z", in: window)
        }
        var sizes: [Int?] = []
        for _ in 0..<4 {
            press("b", in: window)
            sizes.append(
                controller.score.editor.techniques(at: controller.score.cursor)?.bendQuarterTones)
        }
        #expect(sizes == [2, 4, 6, nil])
        // The right hand's are in `RightHandPanelTests`.
        let others = Technique.allCases.filter { !$0.isForWholeBeat }
        #expect(Set(keys.map(\.1)).union([.bend, .grace]) == Set(others))
    }

    @Test func theStatusBarSaysWhatTheNoteHasAndWhyNothingHappened() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("h b", in: window)
        #expect(
            controller.score.statusBar.stringValue.hasSuffix(
                "· Fret 5 · Loudness f · Hammer-on, ½ bend"))
        press("up v", in: window)
        #expect(controller.score.statusBar.stringValue == "There is no note here.")
        press("shift+g", in: window)
        #expect(controller.score.statusBar.stringValue == "There is no note here.")
        #expect(!controller.score.graceBox.isOpen)
    }

    @Test func theTechniqueMenuHasEveryNameAndKeyAndTicksThem() throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        let menu = try techniqueMenu()
        let score = controller.score
        for technique in Technique.allCases {
            let item = try #require(menu.item(withTitle: technique.title), "\(technique)")
            #expect(!item.keyEquivalent.isEmpty)
            #expect(score.validateMenuItem(item) && item.state == .off)
            guard technique != .grace else { continue }
            _ = NSApp.sendAction(try #require(item.action), to: score, from: item)
            #expect(on(controller) == [technique])
            #expect(score.validateMenuItem(item) && item.state == .on)
            score.undoEdit(nil)
        }
        let sizes = try #require(menu.item(withTitle: "Bend Size")?.submenu)
        #expect(sizes.items.map(\.title) == ["¼", "½", "full", "1½", "2", "2½", "3"])
        let two = try #require(sizes.item(withTitle: "2"))
        _ = NSApp.sendAction(try #require(two.action), to: score, from: two)
        #expect(score.editor.techniques(at: score.cursor)?.bendQuarterTones == 8)
        #expect(score.validateMenuItem(two) && two.state == .on)
        let places = try #require(menu.item(withTitle: "Harmonic Touched")?.submenu)
        #expect(places.items.filter { !$0.isSeparatorItem }.count == 6)
        // Shown, but left to the tab: a plain letter would be taken from anything being typed.
        for item in menu.items where item.action != nil { item.target = score }
        let window = try #require(controller.window)
        let letter = try #require(KeyStroke(name: "h")?.event(in: window))
        #expect(!menu.performKeyEquivalent(with: letter))
        score.goTo.open()
        #expect(!score.validateMenuItem(try #require(menu.item(withTitle: "Accent"))))
    }

    @Test func lettersTypedInGoToAreNotTechniques() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        press("cmd+f h a v x", in: window)
        #expect(controller.score.song == before)
        #expect(controller.score.goTo.field.currentEditor()?.string == "havx")
    }

    // MARK: The panel

    @Test func thePanelShowsEveryTechniqueWithItsNameAndKey() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        #expect(!controller.isPanelOpen)
        try open(controller)
        let panel = controller.sidePanel
        #expect(panel.view.frame.width == BarPanelViewController.width)
        #expect(panel.tab == .left)
        #expect(panel.techniques.titleLabel.stringValue == "Fret 5 on the B string")
        for technique in Technique.allCases {
            // In its hand's list (S3.8).
            let isRight = Technique.groups(of: .right).contains {
                $0.techniques.contains(technique)
            }
            panel.onTab?(isRight ? .right : .left)
            window.layoutIfNeeded()
            let button = try #require(panel.techniques.buttons[technique])
            #expect(!button.isHiddenOrHasHiddenAncestor)
            #expect(button.shownWords == [technique.title, technique.keyLabel])
            #expect(!technique.keyLabel.isEmpty)
            #expect(button.toolTip == "\(technique.title) (\(technique.keyLabel))")
            #expect(button.frame.width > 200 && button.isDescendant(of: panel.view))
        }
        press("h a", in: window)
        let filled = panel.techniques.buttons.filter { $0.value.state == .on }.map(\.key)
        #expect(Set(filled) == [.hammer, .accent])
        press("up", in: window)
        #expect(panel.techniques.titleLabel.stringValue == "No note on the high e string")
        #expect(panel.techniques.buttons.values.allSatisfy { $0.state == .off })
        panel.closeButton.performClick(nil)
        #expect(!controller.isPanelOpen)
    }

    @Test func clickingARowIsTheSameAsItsKeyAndLeavesTheKeyboardOnTheTab() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        let before = controller.score.song
        for technique in Technique.allCases where ![.bend, .grace].contains(technique) {
            let button = try #require(controller.sidePanel.techniques.buttons[technique])
            button.performClick(nil)
            #expect(on(controller) == [technique])
            #expect(button.state == .on)
            button.performClick(nil)
            #expect(on(controller) == [] && button.state == .off)
            press("cmd+z cmd+z", in: window)
        }
        #expect(controller.score.song == before)
        #expect(window.firstResponder === controller.score.scoreView)
        // Refused: the row stays empty and the status bar says why.
        press("right right", in: window)
        let hammer = try #require(controller.sidePanel.techniques.buttons[.hammer])
        hammer.performClick(nil)
        #expect(hammer.state == .off)
        #expect(
            controller.score.statusBar.stringValue
                == "There is no note after this one on this string to join to.")
    }

    @Test func sizesAppearUnderABendAndPlacesUnderAHarmonic() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        let panel = controller.sidePanel.techniques
        #expect(panel.bendButtons.count == 7 && panel.harmonicButtons.count == 3)
        #expect(panel.bendButtons.values.allSatisfy { $0.isHidden })
        #expect(panel.harmonicButtons.values.allSatisfy { $0.isHidden })
        press("b", in: window)
        window.layoutIfNeeded()
        let bend = try #require(panel.buttons[.bend])
        let half = try #require(panel.bendButtons[2])
        #expect(!half.isHidden && half.state == .on && half.frame.minY >= bend.frame.maxY)
        let quarter = try #require(panel.bendButtons[1])
        quarter.performClick(nil)
        #expect(quarter.state == .on && half.state == .off)
        #expect(
            controller.score.editor.techniques(at: controller.score.cursor)?.bendQuarterTones == 1)
        press("shift+n", in: window)
        window.layoutIfNeeded()
        let seven = try #require(panel.harmonicButtons[7])
        #expect(!seven.isHidden && panel.harmonicButtons[12]?.state == .on)
        seven.performClick(nil)
        #expect(seven.state == .on)
        #expect(on(controller) == [.bend, .artificialHarmonic])
        // None of the rows overlap.
        window.layoutIfNeeded()
        let shown =
            Array(panel.buttons.values) + panel.bendButtons.values + panel.harmonicButtons.values
        for (index, one) in shown.enumerated() where !one.isHidden {
            for other in shown[(index + 1)...] where !other.isHidden {
                #expect(!one.frame.insetBy(dx: 0.5, dy: 0.5).intersects(other.frame))
            }
        }
    }

    // MARK: Sharing the place with the bar settings

    @Test func noteAndBarShareThePanel() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        let panel = controller.sidePanel
        #expect(!controller.isBarPanelOpen)
        press("cmd+t", in: window)
        #expect(panel.tab == .bar && controller.isBarPanelOpen)
        #expect(controller.barPanel.focusedRow == .timeSignature)
        press("esc", in: window)
        panel.tabSwitch.selectedSegment = 0
        panel.tabSwitch.sendAction(panel.tabSwitch.action, to: panel.tabSwitch.target)
        #expect(panel.tab == .left && !controller.isBarPanelOpen && controller.isPanelOpen)
        #expect(controller.barPanel.view.isHiddenOrHasHiddenAncestor)
        #expect(!panel.techniques.view.isHiddenOrHasHiddenAncestor)
        // Show Bar Panel turns to it; Show Technique Panel turns back, and then hides it.
        controller.score.toggleBarPanel(nil)
        #expect(controller.isBarPanelOpen)
        let item = try #require(try techniqueMenu().item(withTitle: "Show Technique Panel"))
        let action = try #require(item.action)
        #expect(controller.score.validateMenuItem(item) && item.title == "Show Technique Panel")
        _ = NSApp.sendAction(action, to: controller.score, from: item)
        #expect(panel.tab == .left && controller.isPanelOpen)
        #expect(controller.score.validateMenuItem(item) && item.title == "Hide Technique Panel")
        _ = NSApp.sendAction(action, to: controller.score, from: item)
        #expect(!controller.isPanelOpen)
    }

    @Test func theToolbarHasAButtonForThePanel() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let item = try #require(
            window.toolbar?.items.first { $0.itemIdentifier.rawValue == "sidePanel" })
        _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        #expect(controller.isPanelOpen)
        _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        #expect(!controller.isPanelOpen)
    }

    // MARK: Making it wider and narrower

    @Test func thePanelCanBeDraggedWiderAndNarrower() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        let score = controller.score.view.frame.width
        controller.setPanelWidth(320)
        window.layoutIfNeeded()
        #expect(abs(controller.sidePanel.view.frame.width - 320) < 1)
        #expect(controller.score.view.frame.width < score)
        controller.setPanelWidth(900)
        window.layoutIfNeeded()
        #expect(controller.sidePanel.view.frame.width <= SidePanelViewController.widest)
        controller.setPanelWidth(SidePanelViewController.narrowest)
        window.layoutIfNeeded()
        #expect(abs(controller.sidePanel.view.frame.width - 52) < 1)
        #expect(controller.score.view.frame.width > score)
        // The tab takes up a bigger or smaller window; closed and opened again, it is as it was.
        window.setContentSize(NSSize(width: 1200, height: 680))
        window.layoutIfNeeded()
        #expect(abs(controller.sidePanel.view.frame.width - 52) < 1)
        controller.toggleSidePanel(nil)
        controller.toggleSidePanel(nil)
        window.layoutIfNeeded()
        #expect(abs(controller.sidePanel.view.frame.width - 52) < 1)
    }

    @Test func asItNarrowsTheKeysGoThenAllTheText() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        let panel = controller.sidePanel
        press("b", in: window)
        func words(_ width: CGFloat) throws -> [String] {
            controller.setPanelWidth(width)
            window.layoutIfNeeded()
            return try #require(panel.techniques.buttons[.vibrato]).shownWords
        }
        #expect(try words(244) == ["Vibrato", "V"])
        #expect(try words(180) == ["Vibrato"])
        #expect(try words(100) == [])
        #expect(try words(52) == [])
        // Only symbols: no words at all are left in the panel, and none is cut off.
        #expect(panel.techniques.titleLabel.isHiddenOrHasHiddenAncestor)
        #expect(panel.tabSwitch.isHiddenOrHasHiddenAncestor)
        #expect(panel.techniques.bendButtons.values.allSatisfy { $0.isHidden })
        for button in panel.techniques.buttons.values {
            let frame = button.convert(button.bounds, to: panel.view)
            #expect(frame.minX >= 0 && frame.maxX <= 52)
            #expect(button.toolTip?.isEmpty == false)
        }
        // They still work and still show what the note has.
        let ghost = try #require(panel.techniques.buttons[.ghost])
        ghost.performClick(nil)
        #expect(on(controller) == [.bend, .ghost] && ghost.state == .on)
        #expect(try words(244) == ["Vibrato", "V"])
        #expect(!panel.techniques.titleLabel.isHiddenOrHasHiddenAncestor)
    }

    @Test func aNarrowBarPanelShowsSymbolsThatOpenItWide() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller, width: 52)
        let panel = controller.sidePanel
        controller.score.toggleBarPanel(nil)
        window.layoutIfNeeded()
        #expect(abs(panel.view.frame.width - 52) < 1)
        #expect(controller.barPanel.view.isHiddenOrHasHiddenAncestor)
        for row in BarPanelViewController.Row.allCases {
            let symbol = try #require(panel.barSymbols[row])
            #expect(!symbol.isHiddenOrHasHiddenAncestor && symbol.shownWords == [])
        }
        let tempo = try #require(panel.barSymbols[.tempo])
        tempo.performClick(nil)
        window.layoutIfNeeded()
        #expect(panel.view.frame.width >= 240)
        #expect(!controller.barPanel.view.isHiddenOrHasHiddenAncestor)
        #expect(controller.barPanel.focusedRow == .tempo)
        // A key does the same.
        press("esc", in: window)
        controller.setPanelWidth(52)
        window.layoutIfNeeded()
        press("cmd+k", in: window)
        #expect(controller.barPanel.focusedRow == .key && panel.view.frame.width >= 240)
    }

    /// Dragged past its narrowest, a panel closes: the toolbar's divider goes with it.
    @Test func thePanelClosedByDraggingIsClosed() async throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        let split = try #require(window.contentViewController as? NSSplitViewController)
        let item = try #require(split.splitViewItems.last)
        item.isCollapsed = true
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!controller.isPanelOpen)
        #expect(window.toolbar?.items.contains { $0.itemIdentifier == .barPanelSeparator } == false)
    }

    /// Names are shown in full or not at all, at every width the panel can be dragged to.
    @Test func noNameIsCutOffAtAnyWidth() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        press("b", in: window)  // the bend sizes show too
        let panel = controller.sidePanel
        for width in stride(from: SidePanelViewController.narrowest, through: 340, by: 16) {
            controller.setPanelWidth(width)
            let techniques = panel.techniques
            var buttons: [PanelButton] = []
            for tab in [SidePanelViewController.Tab.left, .right] {
                panel.onTab?(tab)
                window.layoutIfNeeded()
                buttons +=
                    (Array(techniques.buttons.values) + techniques.bendButtons.values
                    + techniques.fingerRows.values + techniques.fingerButtons.values)
                    .filter { !$0.isHiddenOrHasHiddenAncestor }
            }
            try #require(buttons.count >= Technique.allCases.count + 2)
            for button in buttons {
                #expect(
                    button.neededWidth <= button.bounds.width + 0.5,
                    "\(button.title) at \(width): \(button.neededWidth) in \(button.bounds.width)")
            }
        }
    }

    // MARK: The grace note box (3b)

    @Test func aBoxAsksForTheGraceNote() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let box = controller.score.graceBox
        func grace() -> Grace? {
            controller.score.song.tracks[0].measures[0].voices[0].beats[1].notes.first?.effects?
                .grace
        }
        press("shift+g", in: window)
        #expect(box.isOpen && !box.isHiddenOrHasHiddenAncestor)
        #expect(box.fretField.currentEditor() != nil)
        press("3 return", in: window)
        #expect(!box.isOpen && window.firstResponder === controller.score.scoreView)
        #expect(grace()?.fret == 3 && grace()?.transition == 3)
        #expect(controller.score.editor.undoName == "Grace note")
        press("shift+g", in: window)  // it has one: taken off, without asking
        #expect(!box.isOpen && grace() == nil)
        press("shift+g 4 down return", in: window)
        #expect(grace()?.fret == 4 && grace()?.transition == 1)
        press("shift+g shift+g 1 2 down down", in: window)
        #expect(box.joinSwitch.selectedSegment == 2)
        box.addButton.performClick(nil)
        #expect(!box.isOpen && grace()?.fret == 12 && grace()?.transition == 0)
    }

    @Test func theBoxCanBeCancelledAndExplainsAnImpossibleFret() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let before = score.song
        press("shift+g 3 esc", in: window)
        #expect(!score.graceBox.isOpen && score.song == before)
        #expect(window.firstResponder === score.scoreView)
        press("shift+g", in: window)
        #expect(score.graceBox.fretField.stringValue == "")
        press("return", in: window)
        #expect(score.graceBox.isOpen)
        #expect(score.statusBar.stringValue == "Type the grace note’s fret.")
        press("9 9 return", in: window)
        #expect(score.graceBox.isOpen && score.statusBar.stringValue.contains("Fret 99 is above"))
        press("2 return", in: window)
        #expect(!score.graceBox.isOpen && score.song != before)
        // Clicking in the tab closes it without adding anything.
        press("shift+g", in: window)
        let after = score.song
        press("shift+g 5", in: window)
        #expect(score.graceBox.isOpen)
        window.makeFirstResponder(score.scoreView)
        #expect(!score.graceBox.isOpen && score.song == after)
    }

    @Test func theBoxStaysOnThePageByItsNote() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        for size in [NSSize(width: 720, height: 420), NSSize(width: 1300, height: 800)] {
            window.setContentSize(size)
            for move in ["cmd+left", "cmd+right"] {
                press("\(move) shift+g", in: window)
                window.layoutIfNeeded()
                let box = controller.score.graceBox
                try #require(box.isOpen)
                #expect(controller.score.view.bounds.contains(box.frame))
                // The strings it belongs to can still be read.
                let score = controller.score.scoreView
                let layoutLine = try #require(score.cursorStaffFrame)
                let strings = controller.score.view.convert(layoutLine, from: score)
                #expect(!box.frame.intersects(strings))
                press("esc", in: window)
            }
        }
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        try open(controller)
        press("h b a", in: window)
        func write(_ name: String) throws {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s37/\(name)-\(look).png"))
            }
        }
        try write("panel")
        controller.setPanelWidth(180)
        try write("panel-medium")
        controller.setPanelWidth(52)
        try write("panel-narrow")
        controller.score.toggleBarPanel(nil)
        try write("bar-narrow")
        controller.setPanelWidth(BarPanelViewController.width)
        try write("bar")
        controller.toggleSidePanel(nil)
        press("right shift+g 5", in: window)
        try write("grace-box")
        press("return", in: window)
        press("shift+n", in: window)
        try write("grace-added")
    }
}
