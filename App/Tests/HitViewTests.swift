import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Knock, golpe and nail snare in the app (S8.3): ⇧W then a letter, the menu, the panel, and the
/// look chosen in Settings.
@MainActor
@Suite struct HitViewTests {
    private let suite = "TabEditorTests-\(UUID().uuidString)"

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

    private func hits(_ controller: DocumentWindowController) -> [[GuitarHit]] {
        controller.score.song.tracks[0].measures[0].voices[0].beats.map(\.hits)
    }

    private func status(_ controller: DocumentWindowController) -> String {
        controller.score.statusBar.stringValue
    }

    @Test func shiftWThenALetterPutsOneOnAndTakesItOff() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        for (key, hit, name) in [
            ("k", GuitarHit.knock, "Knock"), ("g", .golpe, "Golpe"),
            ("n", .nailSnare, "Nail snare"),
        ] {
            press("shift+w", in: window)
            #expect(
                status(controller) == "Hit? K knock, G golpe or N nail snare · Esc cancels")
            #expect(controller.score.song == before)
            press(key, in: window)
            #expect(hits(controller) == [[], [hit], [], []])
            #expect(status(controller).hasSuffix("Fret 5 · Loudness f · \(name)"))
            press("shift+w \(key)", in: window)
            #expect(controller.score.song == before)
        }
        press("w shift+w n shift+w k", in: window)
        #expect(hits(controller)[1] == [.thump, .knock, .nailSnare])
        #expect(status(controller).hasSuffix("Wrist thump · Knock · Nail snare"))
        press("w", in: window)
        #expect(hits(controller)[1] == [.knock, .nailSnare])
    }

    /// A slip while a hit is asked for never changes a note.
    @Test func otherKeysWhileAskingDoNothingOrCancel() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        press("shift+w 7 t x a", in: window)
        #expect(controller.score.song == before && status(controller).hasPrefix("Hit?"))
        press("esc", in: window)
        #expect(!status(controller).hasPrefix("Hit?"))
        press("shift+w shift+w", in: window)
        #expect(!status(controller).hasPrefix("Hit?"))
        press("shift+w right", in: window)
        #expect(controller.score.cursor.tick == 1920 && !status(controller).hasPrefix("Hit?"))
        // The keys that ask for a finger take over, and the other way round.
        press("left shift+w f", in: window)
        #expect(controller.score.song == before && status(controller).hasPrefix("Hit?"))
        press("esc f shift+w", in: window)
        #expect(status(controller).hasPrefix("Fretting finger?"))
        press("esc g", in: window)
        #expect(controller.score.song != before && hits(controller)[1].isEmpty)  // a ghost note
    }

    @Test func everySelectedBeatGetsOneAndStaysSelected() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        let before = controller.score.song
        press("shift+right shift+w", in: window)
        let selection = try #require(controller.score.selection)
        press("k", in: window)
        #expect(hits(controller) == [[], [.knock], [.knock], []])
        #expect(controller.score.selection == selection)
        press("cmd+z", in: window)
        #expect(controller.score.song == before)
    }

    @Test func theyFollowTheWristThumpInTheMenu() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        _ = window
        let menu = try #require(MainMenu.make().items.first { $0.title == "Technique" }?.submenu)
        let first = menu.indexOfItem(withTitle: "Wrist thump")
        try #require(first > 0 && menu.numberOfItems > first + 3)
        let items = (1...3).compactMap { menu.item(at: first + $0) }
        #expect(items.map(\.title) == ["Knock (⇧W K)", "Golpe (⇧W G)", "Nail snare (⇧W N)"])
        let score = controller.score
        for (item, hit) in zip(items, [GuitarHit.knock, .golpe, .nailSnare]) {
            #expect(score.validateMenuItem(item) && item.state == .off)
            _ = NSApp.sendAction(try #require(item.action), to: score, from: item)
            #expect(hits(controller)[1].contains(hit))
            #expect(score.validateMenuItem(item) && item.state == .on)
        }
        #expect(hits(controller)[1] == [.knock, .golpe, .nailSnare])
        score.goTo.open()
        #expect(!score.validateMenuItem(items[0]))
    }

    @Test func theyFollowTheWristThumpInThePanel() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        controller.toggleSidePanel(nil)
        let panel = controller.sidePanel
        panel.onTab?(.right)
        window.layoutIfNeeded()
        var above = try #require(panel.techniques.hitButtons[.thump])
        for (hit, name, key) in [
            (GuitarHit.knock, "Knock", "⇧W K"), (.golpe, "Golpe", "⇧W G"),
            (.nailSnare, "Nail snare", "⇧W N"),
        ] {
            let button = try #require(panel.techniques.hitButtons[hit])
            #expect(!button.isHiddenOrHasHiddenAncestor && button.shownWords == [name, key])
            #expect(button.toolTip == "\(name) (\(key))")
            #expect(button.frame.minX == above.frame.minX && button.frame.minY == above.frame.maxY)
            button.performClick(nil)
            #expect(hits(controller)[1].contains(hit) && button.state == .on)
            above = button
        }
        #expect(window.firstResponder === controller.score.scoreView)
        press("right", in: window)
        #expect(panel.techniques.hitButtons.values.allSatisfy { $0.state == .off })
        for width in stride(from: SidePanelViewController.narrowest, through: 340, by: 16) {
            controller.setPanelWidth(width)
            window.layoutIfNeeded()
            for button in panel.techniques.hitButtons.values {
                #expect(!button.isHiddenOrHasHiddenAncestor)
                #expect(button.neededWidth <= button.bounds.width + 0.5, "\(width)")
            }
        }
    }

    @Test func theLookIsRememberedForEveryWindow() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let setting = TechniqueSetting(defaults: defaults)
        #expect(setting.hitLook == .letters && setting.style.hitLook == .letters)
        let song = Song.sample()
        let windows = (0..<2).map { _ in
            DocumentWindowController(
                song: song, overview: SongOverview(song, fileName: ""), fileName: "",
                techniques: setting)
        }
        defer { for window in windows { window.close() } }
        for (look, words) in [
            (HitLook.words, ["Thump", "Knock", "Golpe", "Nail"]), (.shapes, []),
            (.letters, ["W", "K", "G", "N"]),
        ] {
            setting.hitLook = look
            for window in windows {
                let hits = window.score.scoreView.layout.lines.flatMap(\.techniques.hits)
                #expect(hits.count == 4 && hits.compactMap(\.text) == words)
                #expect(window.score.song == song)
            }
            #expect(TechniqueSetting(defaults: defaults).hitLook == look)
        }
        // Something else written there by mistake: as it starts.
        defaults.set("bubbles", forKey: "hitLook")
        #expect(TechniqueSetting(defaults: defaults).hitLook == .letters)
    }

    /// The cursor's bracket ends above all of them.
    @Test func theCursorsBracketClearsAStack() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("r w shift+w k shift+w n", in: window)
        let view = controller.score.scoreView
        let signs = view.layout.lines[0].techniques.hits.map(\.frame)
        try #require(signs.count == 3)
        let top = view.tabOrigin.y + (signs.map(\.minY).min() ?? 0) * view.zoom
        #expect(try #require(view.cursorBracketFrame).minY < top - 3.5 * view.zoom)
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let (document, controller, window) = try window()
        defer { document.close() }
        press("shift+w k w right shift+w n right shift+w g left left", in: window)
        controller.toggleSidePanel(nil)
        controller.sidePanel.onTab?(.right)
        for (width, name) in [(CGFloat(244), "panel"), (52, "panel-narrow")] {
            controller.setPanelWidth(width)
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                controller.score.scoreView.isActive = true
                window.layoutIfNeeded()
                try WindowSnapshot.write(
                    window, to: TestFiles.url("out/s83/app/\(name)-\(look).png"))
            }
        }
    }
}
