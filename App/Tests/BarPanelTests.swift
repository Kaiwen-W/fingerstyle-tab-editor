import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The Bar menu, its keys, and the bar panel (S3.5, option B).
@MainActor
@Suite struct BarPanelTests {
    private func window() throws -> (TabDocument, DocumentWindowController, NSWindow) {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(
            document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        controller.score.cursor = start(ofBar: 4)
        return (document, controller, window)
    }

    private func start(ofBar bar: Int) -> TabCursor {
        TabCursor(bar: bar, tick: 0, string: 1, voice: 0, beat: 0)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func signature(_ song: Song, _ bar: Int) -> String {
        let signature = song.timeSignature(ofBar: bar)
        return "\(signature.numerator)/\(signature.denominator)"
    }

    private func barMenu() throws -> NSMenu {
        try #require(MainMenu.make().items.first { $0.title == "Bar" }?.submenu)
    }

    // MARK: Keys and menu

    @Test func theKeysThatNeedNoValueActAtOnce() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        press("cmd+return", in: window)
        #expect(score.song.measureHeaders.count == 90)
        #expect(score.cursor.bar == 5)
        #expect(score.statusBar.stringValue == "Inserted bar 6. ⌘Z takes it out.")
        press("shift+cmd+return", in: window)
        #expect(score.song.measureHeaders.count == 91 && score.cursor.bar == 5)
        press("cmd+delete", in: window)
        #expect(score.song.measureHeaders.count == 90)
        #expect(score.statusBar.stringValue == "Deleted bar 6. ⌘Z brings it back.")
        press("cmd+z cmd+z cmd+z", in: window)
        #expect(score.song.measureHeaders.count == 89 && !document.isDocumentEdited)
        press("cmd+[ cmd+] shift+cmd+d", in: window)
        let header = score.song.measureHeaders[score.cursor.bar]
        #expect(header.isRepeatOpen && header.repeatClose == 2 && header.hasDoubleBar)
        press("cmd+[ cmd+] shift+cmd+d", in: window)
        let after = score.song.measureHeaders[score.cursor.bar]
        #expect(!after.isRepeatOpen && after.repeatClose == nil && !after.hasDoubleBar)
        #expect(!controller.isBarPanelOpen)
    }

    @Test func theBarMenuListsEverythingWithItsKey() throws {
        let menu = try barMenu()
        #expect(
            menu.items.map(\.title) == [
                "Insert Bar After", "Insert Bar Before", "Delete Bar", "", "Bar Text…",
                "Time Signature…", "Key Signature…", "Tempo…", "Feel…", "", "Repeat Start",
                "Repeat End",
                "Repeat End with Count…", "1st/2nd Ending…", "", "Directions…", "Double Bar", "",
                "Show Bar Panel",
            ])
        let keys = menu.items.filter { !$0.keyEquivalent.isEmpty }.map { item in
            (item.keyEquivalentModifierMask.contains(.option) ? "⌥" : "")
                + (item.keyEquivalentModifierMask.contains(.shift) ? "⇧" : "")
                + (item.keyEquivalentModifierMask.contains(.command) ? "⌘" : "")
                + ["\r": "↩", "\u{8}": "⌫"][item.keyEquivalent, default: item.keyEquivalent]
        }
        #expect(
            keys == [
                "⌘↩", "⇧⌘↩", "⌘⌫", "⌥b", "⌘t", "⌘k", "⇧⌘t", "⌘[", "⌘]", "⇧⌘]", "⌘e", "⌘d", "⇧⌘d",
            ])
    }

    @Test func theMenuTicksWhatTheBarHasAndActs() throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        let score = controller.score
        func item(_ title: String) throws -> NSMenuItem {
            try #require(try barMenu().item(withTitle: title))
        }
        func choose(_ title: String) throws {
            let item = try item(title)
            _ = NSApp.sendAction(try #require(item.action), to: score, from: item)
        }
        let repeatStart = try item("Repeat Start")
        #expect(score.validateMenuItem(repeatStart) && repeatStart.state == .off)
        try choose("Repeat Start")
        #expect(score.validateMenuItem(repeatStart) && repeatStart.state == .on)
        let show = try item("Show Bar Panel")
        try choose("Show Bar Panel")
        #expect(controller.isBarPanelOpen)
        #expect(score.validateMenuItem(show) && show.title == "Hide Bar Panel")
        try choose("Show Bar Panel")
        #expect(!controller.isBarPanelOpen)
        // A song's only bar can't go.
        let new = try TabDocument(type: TabDocument.typeIdentifier)
        new.makeWindowControllers()
        defer { new.close() }
        let blank = try #require(new.windowControllers.first as? DocumentWindowController)
        #expect(!blank.score.validateMenuItem(try item("Delete Bar")))
    }

    /// A menu would take ⌘⌫ away from the text being typed; the tab handles the keys itself.
    @Test func theMenuLeavesTheKeysToTheTab() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let menu = try barMenu()
        #expect(!menu.items.isEmpty)
        for item in menu.items where item.action != nil { item.target = controller.score }
        let delete = try #require(KeyStroke(name: "cmd+delete")?.event(in: window))
        #expect(!menu.performKeyEquivalent(with: delete))
        controller.score.goTo.open()
        #expect(
            !controller.score.validateMenuItem(
                try #require(menu.item(withTitle: "Insert Bar After"))))
        press("cmd+t", in: window)
        #expect(!controller.isBarPanelOpen)
        #expect(controller.score.song.measureHeaders.count == 89)
    }

    // MARK: The panel

    @Test func eachValueKeyOpensThePanelAtItsRow() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let panel = controller.barPanel
        #expect(!controller.isBarPanelOpen)
        for (key, row) in [
            ("cmd+t", BarPanelViewController.Row.timeSignature), ("cmd+k", .key),
            ("shift+cmd+t", .tempo), ("shift+cmd+]", .repeats), ("cmd+e", .endings),
            ("cmd+d", .directions),
        ] {
            press(key, in: window)  // also from one row to the next
            #expect(controller.isBarPanelOpen)
            #expect(panel.focusedRow == row, "\(key)")
        }
        press("esc", in: window)
        #expect(panel.focusedRow == nil && window.firstResponder === controller.score.scoreView)
        #expect(controller.isBarPanelOpen)  // Esc goes back to the tab; the panel stays
        panel.closeButton.performClick(nil)
        #expect(!controller.isBarPanelOpen)
    }

    /// With ⇧ held, a real keyboard sends } for ].
    @Test func shiftedBracketsWorkAsTheKeyboardSendsThem() throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        #expect(controller.score.handle(KeyStroke(.character("}"), [.shift, .command])))
        #expect(controller.barPanel.focusedRow == .repeats)
    }

    @Test func aTimeSignatureIsTypedAndReturnGoesBackToTheTab() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        press("cmd+t 3 return", in: window)
        #expect(signature(score.song, 4) == "3/4" && signature(score.song, 88) == "3/4")
        #expect(signature(score.song, 3) == "4/4")
        #expect(window.firstResponder === score.scoreView)
        #expect(controller.barPanel.signatureNote.stringValue == "changes here")
        press("cmd+t 6 tab 8 return", in: window)  // one edit, not two
        #expect(signature(score.song, 4) == "6/8")
        press("cmd+z", in: window)
        #expect(signature(score.song, 4) == "3/4")
        press("cmd+t 2 / 4 return", in: window)
        #expect(signature(score.song, 4) == "2/4")
        press("cmd+t 7 esc", in: window)
        #expect(signature(score.song, 4) == "2/4")
        #expect(controller.barPanel.beatsField.stringValue == "2")
    }

    @Test func anImpossibleValueIsExplainedAndCanBeCorrected() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        press("cmd+t 4 tab 5 return", in: window)
        #expect(score.statusBar.stringValue.hasPrefix("A time signature is 1 to 32"))
        #expect(controller.barPanel.focusedRow == .timeSignature)
        press("8 return", in: window)
        #expect(signature(score.song, 4) == "4/8")
        press("shift+cmd+t 5 return", in: window)
        #expect(score.statusBar.stringValue == "A tempo is from 20 to 400.")
        press("9 0 return", in: window)
        #expect(controller.barPanel.tempoField.stringValue == "90")
        #expect(controller.barPanel.tempoNote.stringValue == "changes here")
        press("shift+cmd+t delete return", in: window)  // emptied: no change here
        #expect(controller.barPanel.tempoField.stringValue == "106")
        #expect(controller.barPanel.tempoNote.stringValue == "no change")
    }

    @Test func thePanelFollowsTheCursorAndTheSong() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let panel = controller.barPanel
        press("cmd+t esc", in: window)
        #expect(panel.titleLabel.stringValue == "Bar 5")
        #expect(panel.detailLabel.stringValue == "of 89")
        #expect(panel.beatsField.stringValue == "4" && panel.unitField.stringValue == "4")
        #expect(panel.keyPopUp.titleOfSelectedItem == "G major")
        #expect(panel.signatureNote.stringValue == "no change")
        press("opt+right", in: window)
        #expect(panel.titleLabel.stringValue == "Bar 6")
        press("cmd+up", in: window)
        #expect(panel.signatureNote.stringValue == "start of the song")
        press("cmd+return", in: window)
        #expect(panel.titleLabel.stringValue == "Bar 2")
        #expect(panel.detailLabel.stringValue == "of 90")
        press("cmd+z", in: window)
        #expect(panel.detailLabel.stringValue == "of 89")
    }

    /// Clicking in the tab finishes what was being typed, for the bar it was typed for.
    @Test func leavingAFieldAppliesItToItsOwnBar() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("cmd+t 3", in: window)
        window.makeFirstResponder(controller.score.scoreView)
        controller.score.cursor = start(ofBar: 9)
        #expect(controller.score.song.measureHeaders[4].numerator == 3)
        #expect(controller.score.song.measureHeaders[9].numerator == nil)
    }

    @Test func theOtherRowsSetTheBar() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let panel = controller.barPanel
        func header() -> MeasureHeader { score.song.measureHeaders[score.cursor.bar] }
        press("shift+cmd+] 3 return", in: window)
        #expect(header().repeatClose == 3 && panel.repeatEndBox.state == .on)
        press("shift+cmd+] return", in: window)
        #expect(header().repeatClose == 3)
        panel.repeatEndBox.performClick(nil)
        #expect(header().repeatClose == nil)
        press("shift+cmd+] return", in: window)  // 2 times unless told otherwise
        #expect(header().repeatClose == 2)
        panel.repeatStartBox.performClick(nil)
        #expect(header().isRepeatOpen)
        press("cmd+e 2 3", in: window)
        #expect(header().repeatAlternative == 6)
        #expect(panel.endingBoxes.map(\.state) == [.off, .on, .on])
        press("3 return", in: window)
        #expect(header().repeatAlternative == 2)
        #expect(window.firstResponder === score.scoreView)
        panel.doubleBarBox.performClick(nil)
        #expect(header().hasDoubleBar)
        panel.keyPopUp.selectItem(withTitle: "E minor")
        _ = NSApp.sendAction(
            try #require(panel.keyPopUp.action), to: panel.keyPopUp.target, from: panel.keyPopUp)
        #expect(header().keyChange?.root == 1 && header().keyChange?.type == 1)
        #expect(panel.keyPopUp.numberOfItems >= 30)
    }

    @Test func directionsAreChosenFromButtons() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let panel = controller.barPanel
        press("cmd+d", in: window)
        #expect(SongDirection.allCases.allSatisfy { panel.directionButtons[$0] != nil })
        let segno = try #require(panel.directionButtons[.segno])
        segno.performClick(nil)
        #expect(score.song.header.directions[SongDirection.segno.rawValue] == 5)
        #expect(panel.directionsButton.title.contains("Segno") && segno.state == .on)
        #expect(segno.title == "✓ Segno")
        // Pictures for review (out/ is not in git).
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: look)
            score.scoreView.isActive = true
            try WindowSnapshot.write(
                window, to: TestFiles.url("out/s35/directions-\(name).png"))
        }
        score.cursor = start(ofBar: 7)
        #expect(panel.directionsButton.title.contains("None") && segno.state == .off)
        segno.performClick(nil)
        #expect(score.statusBar.stringValue == "Segno moved here from bar 5.")
    }

    @Test func thePanelsButtonsInsertAndDelete() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        press("cmd+t esc", in: window)
        controller.barPanel.insertAfterButton.performClick(nil)
        #expect(score.song.measureHeaders.count == 90 && score.cursor.bar == 5)
        controller.barPanel.insertBeforeButton.performClick(nil)
        #expect(score.song.measureHeaders.count == 91 && score.cursor.bar == 5)
        controller.barPanel.deleteButton.performClick(nil)
        #expect(score.song.measureHeaders.count == 90)
    }

    /// Undo and the Note and Bar menus still reach the tab while the panel has the keyboard.
    @Test func menusReachTheTabFromThePanel() throws {
        let (document, controller, _) = try window()
        defer { document.close() }
        for action in [
            #selector(ScoreViewController.undoEdit(_:)),
            #selector(ScoreViewController.makeRest(_:)),
        ] {
            #expect(
                controller.supplementalTarget(forAction: action, sender: nil) as AnyObject?
                    === controller.score)
        }
    }

    // MARK: The rest of the window

    @Test func theSidebarTheHeaderAndGoToKeepUp() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let score = controller.score
        let sidebar = controller.sidebar
        func bar(ofRow row: Int) -> String? {
            (sidebar.sectionsTable.view(atColumn: 0, row: row, makeIfNecessary: true)
                as? SectionCellView)?.barLabel.stringValue
        }
        #expect(bar(ofRow: 1) == "bar 9")
        press("cmd+return", in: window)
        #expect(bar(ofRow: 1) == "bar 10")
        #expect(sidebar.summary.stringValue.hasPrefix("90 bars · 4/4"))
        press("cmd+t 3 return", in: window)
        #expect(sidebar.summary.stringValue.hasPrefix("90 bars · 4/4, 3/4"))
        press("cmd+up shift+cmd+t 9 6 return", in: window)
        #expect(score.tempoLabel.stringValue == "♩ = 96  Relaxed · G major")
        #expect(score.goTo.search?.search("verse 1", in: .all).results.first?.bar == 10)
        press("cmd+z cmd+z cmd+z", in: window)
        #expect(bar(ofRow: 1) == "bar 9")
        #expect(score.tempoLabel.stringValue == "♩ = 106  Relaxed · G major")
    }

    /// At the window's smallest size everything still fits: the tab keeps some room, and the panel
    /// scrolls to the setting asked for.
    @Test func thePanelFitsTheSmallestWindow() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        window.setContentSize(window.minSize)
        press("cmd+d", in: window)
        window.layoutIfNeeded()
        let panel = controller.barPanel
        #expect(window.frame.width <= 760)
        #expect(controller.score.view.frame.width >= 240)
        #expect(panel.view.frame.width == BarPanelViewController.width)
        let segno = try #require(panel.directionButtons[.segno])
        #expect(segno.visibleRect.height > 10)
        try WindowSnapshot.write(window, to: TestFiles.url("out/s35/smallest-light.png"))
    }

    @Test func theToolbarHasADividerOnlyWhileThePanelIsOpen() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        func dividers() -> Int {
            window.toolbar?.items.filter { $0.itemIdentifier == .barPanelSeparator }.count ?? -1
        }
        #expect(dividers() == 0)
        press("cmd+t cmd+k", in: window)
        #expect(dividers() == 1)
        // Another song's window is left alone.
        let (other, otherController, _) = try self.window()
        defer { other.close() }
        #expect(
            otherController.window?.toolbar?.items.contains {
                $0.itemIdentifier == .barPanelSeparator
            } == false)
        controller.barPanel.closeButton.performClick(nil)
        #expect(dividers() == 0)
    }

    @Test func deletingTheLastBarsIsDrawn() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("cmd+down cmd+delete cmd+delete", in: window)
        #expect(controller.score.cursor.bar == 86)
        #expect(controller.score.scoreView.layout.lineIndex(ofBar: 87) == nil)
        press("cmd+z", in: window)
        #expect(controller.score.cursor.bar == 87)
    }
}
