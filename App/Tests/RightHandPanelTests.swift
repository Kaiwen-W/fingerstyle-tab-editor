import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The right hand's techniques, both hands' fingers and the panel's Left | Right | Bar (S3.8,
/// look B with 3a 4a).
@MainActor
@Suite struct RightHandPanelTests {
    private let suite = "TabEditorTests-\(UUID().uuidString)"

    /// A new song's window with a 3 on the A string and 1 on the B string in the first beat, then
    /// 3 and 5 on the B string; the cursor on the 1. Its display settings are its own.
    private func window() throws -> (DocumentWindowController, NSWindow, TechniqueSetting) {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let setting = TechniqueSetting(defaults: defaults)
        let song = Song.blank()
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "Untitled"), fileName: "Untitled",
            techniques: setting)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        window.makeFirstResponder(controller.score.scoreView)
        press("down 1 opt+3 down down down 3 up up up right 3 right 5 left left", in: window)
        try #require(controller.score.cursor.tick == 0 && controller.score.cursor.string == 2)
        try #require(beat(controller).notes.count == 2)
        return (controller, window, setting)
    }

    private func close(_ controller: DocumentWindowController) {
        controller.close()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func beat(_ controller: DocumentWindowController, _ index: Int = 0) -> Beat {
        controller.score.song.tracks[0].measures[0].voices[0].beats[index]
    }

    private func on(_ controller: DocumentWindowController) -> Set<Technique> {
        controller.score.editor.techniques(at: controller.score.cursor)?.on ?? []
    }

    private func fingers(_ controller: DocumentWindowController) -> [String] {
        let marked = controller.score.editor.techniques(at: controller.score.cursor)?.fingers ?? [:]
        return Technique.Hand.allCases.compactMap { marked[$0]?.label }
    }

    private func open(
        _ controller: DocumentWindowController, _ tab: SidePanelViewController.Tab
    ) {
        if !controller.isPanelOpen { controller.toggleSidePanel(nil) }
        controller.sidePanel.onTab?(tab)
        controller.window?.layoutIfNeeded()
    }

    // MARK: Keys and menu

    /// Every key of plan.md §5, S3.8.
    @Test func everyKeyPutsItsTechniqueOnAndTakesItOff() throws {
        let (controller, window, _) = try window()
        defer { close(controller) }
        let keys: [(String, Technique, String)] = [
            ("m", .palmMute, "M"), ("l", .letRing, "L"), ("shift+t", .tap, "⇧T"),
            ("opt+s", .slap, "⌥S"), ("p", .pop, "P"), ("d", .brushDown, "D"),
            ("u", .brushUp, "U"), ("shift+d", .rolledDown, "⇧D"), ("shift+u", .rolledUp, "⇧U"),
            ("opt+r", .rasgueado, "⌥R"),
        ]
        let before = controller.score.song
        for (key, technique, label) in keys {
            #expect(technique.keyLabel == label)
            press(key, in: window)
            #expect(on(controller) == [technique], "\(key)")
            press(key, in: window)
            #expect(on(controller) == [], "\(key)")
            press("cmd+z cmd+z", in: window)
            #expect(controller.score.song == before)
        }
        #expect(Set(keys.map(\.1)) == Set(Technique.allCases.filter(\.isForWholeBeat)))
        // No two techniques share a key.
        #expect(Set(Technique.allCases.map(\.keyLabel)).count == Technique.allCases.count)
    }

    @Test func theTechniqueMenuHasFingersTuningAndCapo() throws {
        let (controller, _, _) = try window()
        defer { close(controller) }
        let score = controller.score
        let menu = try #require(MainMenu.make().items.first { $0.title == "Technique" }?.submenu)
        for (title, names) in [
            ("Fretting Finger (F)", ["1", "2", "3", "4", "T (thumb)"]),
            ("Picking Finger (⇧F)", ["p (thumb)", "i (index)", "m (middle)", "a (ring)"]),
        ] {
            let items = try #require(menu.item(withTitle: title)?.submenu?.items)
            #expect(items.map(\.title) == names)
            let second = items[1]
            _ = NSApp.sendAction(try #require(second.action), to: score, from: second)
            #expect(score.validateMenuItem(second) && second.state == .on)
            #expect(score.validateMenuItem(items[0]) && items[0].state == .off)
        }
        #expect(fingers(controller) == ["2", "i"])
        #expect(menu.item(withTitle: "Tuning…") != nil && menu.item(withTitle: "Capo…") != nil)
    }

    // MARK: Fingers (4a)

    @Test func fThenAFingerMarksOneNote() throws {
        let (controller, window, setting) = try window()
        defer { close(controller) }
        #expect(!setting.showTabFingering)
        press("f", in: window)
        #expect(
            controller.score.statusBar.stringValue == "Fretting finger? 1 2 3 4 or T · Esc cancels")
        press("2", in: window)
        #expect(fingers(controller) == ["2"])
        #expect(controller.score.cursor.tick == 0)
        // The tab shows it, though fingerings were hidden.
        #expect(setting.showTabFingering)
        let drawn = controller.score.scoreView.layout.lines[0].techniques.fingers.map(\.text)
        #expect(drawn == ["2"])
        press("shift+f", in: window)
        #expect(
            controller.score.statusBar.stringValue == "Picking finger? P I M or A · Esc cancels")
        press("m", in: window)
        #expect(fingers(controller) == ["2", "m"])
        #expect(on(controller) == [])  // M was the finger, not palm mute
        press("f 4", in: window)
        #expect(fingers(controller) == ["4", "m"])
        press("f 4 shift+f m", in: window)
        #expect(fingers(controller) == [])
        press("f t shift+f shift+a", in: window)
        #expect(fingers(controller) == ["T", "a"])
        // Then numbers are frets again.
        press("7", in: window)
        #expect(beat(controller).notes.first?.value?.fret == 7)
        #expect(fingers(controller) == ["T", "a"])
    }

    @Test func aFingerCanBeCancelledAndNothingElseIsTypedMeanwhile() throws {
        let (controller, window, setting) = try window()
        defer { close(controller) }
        let before = controller.score.song
        press("f esc", in: window)
        #expect(controller.score.waitingHand == nil)
        #expect(controller.score.statusBar.stringValue.contains("· Fret 1"))
        // Not a finger: still waiting, and no fret or technique is written by mistake.
        press("f 7 x", in: window)
        #expect(controller.score.waitingHand == .left && controller.score.song == before)
        #expect(controller.score.statusBar.stringValue.hasPrefix("Fretting finger?"))
        press("f", in: window)  // F again: never mind
        #expect(controller.score.waitingHand == nil)
        press("f right", in: window)  // moving on does the same
        #expect(controller.score.waitingHand == nil && controller.score.cursor.tick == 960)
        #expect(controller.score.song == before && !setting.showTabFingering)
        press("left up f", in: window)
        #expect(controller.score.waitingHand == nil)
        #expect(controller.score.statusBar.stringValue == "There is no note here.")
    }

    // MARK: Left | Right | Bar

    @Test func eachHandHasItsOwnList() throws {
        let (controller, window, _) = try window()
        defer { close(controller) }
        open(controller, .left)
        let panel = controller.sidePanel
        #expect((0..<3).map { panel.tabSwitch.label(forSegment: $0) } == ["Left", "Right", "Bar"])
        func shown() -> Set<Technique> {
            Set(
                panel.techniques.buttons.filter { !$0.value.isHiddenOrHasHiddenAncestor }
                    .map(\.key))
        }
        for (segment, hand) in [(1, Technique.Hand.right), (0, .left), (1, .right)] {
            panel.tabSwitch.selectedSegment = segment
            panel.tabSwitch.sendAction(panel.tabSwitch.action, to: panel.tabSwitch.target)
            window.layoutIfNeeded()
            let own = Technique.groups(of: hand).flatMap(\.techniques)
            #expect(shown() == Set(own))
            for each in Technique.Hand.allCases {
                #expect(
                    panel.techniques.fingerRows[each]?.isHiddenOrHasHiddenAncestor == (each != hand)
                )
            }
            // All of it can be seen without scrolling, and nothing overlaps.
            let rows =
                (own.compactMap { panel.techniques.buttons[$0] }
                    + Finger.all(of: hand).compactMap { panel.techniques.fingerButtons[$0] })
            #expect(rows.count == own.count + Finger.all(of: hand).count)
            for row in rows {
                let page = try #require(row.enclosingScrollView).documentVisibleRect
                #expect(!row.isHidden && page.contains(row.frame), "\(row.title)")
            }
            for (index, one) in rows.enumerated() {
                for other in rows[(index + 1)...] {
                    #expect(!one.frame.insetBy(dx: 0.5, dy: 0.5).intersects(other.frame))
                }
            }
        }
        #expect(shown().isSuperset(of: [.accent, .heavyAccent, .staccato, .palmMute, .rolledUp]))
        press("cmd+t", in: window)
        #expect(panel.tab == .bar && shown().isEmpty)
    }

    @Test func thePanelsButtonsDoWhatTheKeysDo() throws {
        let (controller, window, setting) = try window()
        defer { close(controller) }
        open(controller, .right)
        let panel = controller.sidePanel.techniques
        for technique in Technique.allCases where technique.isForWholeBeat {
            let button = try #require(panel.buttons[technique])
            button.performClick(nil)
            #expect(on(controller) == [technique] && button.state == .on)
            #expect(button.toolTip == "\(technique.title) (\(technique.keyLabel))")
            button.performClick(nil)
            #expect(on(controller) == [] && button.state == .off)
        }
        let index = Finger(hand: .right, value: 1)
        let chip = try #require(panel.fingerButtons[index])
        chip.performClick(nil)
        #expect(fingers(controller) == ["i"] && chip.state == .on && setting.showTabFingering)
        #expect(panel.fingerRows[.right]?.state == .on)
        chip.performClick(nil)
        #expect(fingers(controller) == [] && chip.state == .off)
        // The row asks, as its key does.
        try #require(panel.fingerRows[.right]).performClick(nil)
        #expect(controller.score.waitingHand == .right)
        #expect(window.firstResponder === controller.score.scoreView)
        press("a", in: window)
        #expect(fingers(controller) == ["a"])
    }

    @Test func narrowItIsSymbolsForTheRightHandToo() throws {
        let (controller, window, _) = try window()
        defer { close(controller) }
        open(controller, .right)
        controller.setPanelWidth(SidePanelViewController.narrowest)
        window.layoutIfNeeded()
        let panel = controller.sidePanel
        #expect(panel.tabSwitch.isHiddenOrHasHiddenAncestor)
        let chips = panel.techniques.fingerButtons.values
        #expect(chips.count == 9 && chips.allSatisfy { $0.isHiddenOrHasHiddenAncestor })
        let row = try #require(panel.techniques.fingerRows[.right])
        #expect(!row.isHiddenOrHasHiddenAncestor && row.shownWords == [])
        row.performClick(nil)
        press("i", in: window)
        #expect(fingers(controller) == ["i"] && row.state == .on)
    }

    @Test func showTechniquePanelTurnsToTheHandShownLast() throws {
        let (controller, _, _) = try window()
        defer { close(controller) }
        open(controller, .right)
        controller.score.toggleBarPanel(nil)
        #expect(controller.sidePanel.tab == .bar && !controller.isTechniquePanelOpen)
        controller.score.toggleTechniquePanel(nil)
        #expect(controller.sidePanel.tab == .right && controller.isTechniquePanelOpen)
        controller.score.toggleTechniquePanel(nil)
        #expect(!controller.isPanelOpen)
    }

    // MARK: The cursor

    /// Its outline goes round the small numbers beside a fret, never across them.
    @Test func theCursorGoesRoundFingersGraceNotesAndHarmonics() throws {
        let (controller, window, _) = try window()
        defer { close(controller) }
        let view = controller.score.scoreView
        let plain = try #require(view.cursorFrame)
        press("f 2 shift+f m", in: window)
        func checkOutline(_ count: Int) throws {
            let outline = try #require(view.cursorFrame).insetBy(dx: 0.8, dy: 0)
            let line = view.layout.lines[0]
            let small =
                line.techniques.fingers.filter { $0.string == 2 }.map(\.frame)
                + line.bars[0].notes.filter { $0.kind != .fret && $0.string == 2 }.map(\.frame)
            #expect(small.count == count)
            for frame in small {
                let left = view.tabOrigin.x + frame.minX * view.zoom
                let right = view.tabOrigin.x + frame.maxX * view.zoom
                #expect(left >= outline.minX && right <= outline.maxX)
            }
        }
        try checkOutline(2)
        controller.score.edit(
            controller.score.editor.setGrace(fret: 3, join: .slide, at: controller.score.cursor))
        press("shift+n", in: window)
        try checkOutline(4)
        press("right", in: window)
        #expect(try #require(view.cursorFrame).width == plain.width)
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let (controller, window, _) = try window()
        defer { close(controller) }
        func write(_ name: String) throws {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(window, to: TestFiles.url("out/s38/\(name)-\(look).png"))
            }
        }
        press("d l f 1 shift+f i", in: window)
        open(controller, .right)
        try write("right")
        controller.setPanelWidth(180)
        try write("right-medium")
        controller.setPanelWidth(52)
        try write("right-narrow")
        controller.setPanelWidth(BarPanelViewController.width)
        press("right m opt+s right shift+u m left left", in: window)
        open(controller, .left)
        press("f", in: window)
        try write("left-asking")
        press("esc shift+g 3 return shift+n", in: window)
        controller.score.zoom = 2
        try write("outline")
    }

    /// A real song, changed in memory only.
    @Test func picturesOfTheTuningBox() throws {
        let document = try TabDocument(
            contentsOf: TestFiles.softSpot, ofType: TabDocument.typeIdentifier)
        let song = try #require(document.song)
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "soft-spot"),
            fileName: "soft-spot.gp5")
        defer { controller.close() }
        let window = try #require(controller.window)
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            controller.score.scoreView.isActive = true
            window.layoutIfNeeded()
            if look == "light" {
                controller.sidebar.tuningButton.performClick(nil)
                let box = controller.score.tuningBox
                try #require(box.presetButtons.count > 1)
                box.presetButtons[1].performClick(nil)
            }
            window.layoutIfNeeded()
            try WindowSnapshot.write(window, to: TestFiles.url("out/s38/tuning-\(look).png"))
        }
    }
}
