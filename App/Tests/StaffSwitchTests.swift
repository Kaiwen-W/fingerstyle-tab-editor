import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Tab or Staff + Tab (S6.3, 3a): the toolbar, View › Show Staff Above Tab, every open window,
/// and the choice remembered. Each test has its own settings store, never the app's real one.
@MainActor
@Suite struct StaffSwitchTests {
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suiteName))
    }

    private func forget() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private func window(
        _ url: URL = TestFiles.softSpot, setting: TechniqueSetting
    ) throws -> (TabDocument, DocumentWindowController) {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        let controller = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: url.lastPathComponent, rhythm: RhythmSetting(defaults: try defaults()),
            techniques: setting)
        document.addWindowController(controller)
        controller.window?.layoutIfNeeded()
        return (document, controller)
    }

    private func viewItem(_ title: String) throws -> NSMenuItem {
        let menu = try #require(MainMenu.make().item(withTitle: "View")?.submenu)
        return try #require(menu.item(withTitle: title))
    }

    private func showsStaff(_ controller: DocumentWindowController) -> Bool {
        let lines = controller.score.scoreView.layout.lines
        return !lines.isEmpty && lines.allSatisfy { $0.staff != nil }
    }

    @Test func startsWithTheTabAlone() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        #expect(!setting.showStaff)
        let (document, controller) = try window(setting: setting)
        defer { document.close() }
        #expect(controller.score.scoreView.layout.lines.allSatisfy { $0.staff == nil })
        #expect(controller.staffControl.selectedSegment == 0)
        #expect(controller.rhythmControl.isEnabled)
    }

    @Test func theToolbarSwitchesAndItIsRemembered() throws {
        defer { forget() }
        let (document, controller) = try window(
            setting: TechniqueSetting(defaults: try defaults()))
        defer { document.close() }
        let toolbar = try #require(controller.window?.toolbar)
        #expect(controller.toolbarDefaultItemIdentifiers(toolbar).contains(.staff))
        let item = try #require(
            controller.toolbar(
                toolbar, itemForItemIdentifier: .staff, willBeInsertedIntoToolbar: true))
        let control = try #require(item.view as? NSSegmentedControl)
        #expect(
            (0..<control.segmentCount).map { control.label(forSegment: $0) } == [
                "Tab", "Staff + Tab",
            ])
        control.selectedSegment = 1
        control.sendAction(control.action, to: control.target)
        #expect(showsStaff(controller))
        #expect(TechniqueSetting(defaults: try defaults()).showStaff)
        control.selectedSegment = 0
        control.sendAction(control.action, to: control.target)
        #expect(!showsStaff(controller))
        #expect(!TechniqueSetting(defaults: try defaults()).showStaff)
    }

    @Test func theMenuSwitchesEveryOpenWindow() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        let (first, one) = try window(setting: setting)
        let (second, two) = try window(TestFiles.noPunctuation, setting: setting)
        defer {
            first.close()
            second.close()
        }
        let item = try viewItem("Show Staff Above Tab")
        #expect(item.keyEquivalent == "n" && item.keyEquivalentModifierMask == [.shift, .command])
        #expect(one.validateMenuItem(item) && item.state == .off)
        #expect(NSApp.sendAction(try #require(item.action), to: one, from: item))
        #expect(showsStaff(one) && showsStaff(two))
        #expect(two.staffControl.selectedSegment == 1)
        #expect(two.validateMenuItem(item) && item.state == .on)
    }

    /// The staff shows the rhythm, so the tab's rhythm styles have nothing to do; the choice is
    /// kept for the tab alone.
    @Test func theRhythmStylesAreOffWhileTheStaffShows() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        let (document, controller) = try window(setting: setting)
        defer { document.close() }
        let menu = try #require(try viewItem("Rhythm").submenu)
        let style = try #require(menu.items.first)
        #expect(controller.validateMenuItem(style))
        setting.showStaff = true
        #expect(!controller.rhythmControl.isEnabled)
        #expect(!controller.validateMenuItem(style))
        #expect(controller.rhythmControl.selectedSegment == 1)
        setting.showStaff = false
        #expect(controller.rhythmControl.isEnabled)
        #expect(controller.validateMenuItem(style))
        #expect(controller.score.scoreView.layout.lines[0].rhythm.stems.contains { $0.voice == 1 })
    }

    @Test func switchingKeepsTheSameBarsInView() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        let (document, controller) = try window(setting: setting)
        defer { document.close() }
        controller.score.animatesScrolling = false
        controller.score.jump(toBar: 56)
        setting.showStaff = true
        #expect(controller.score.topBar == 56)
    }

    /// Show Fingering on Tab changes the tab only (S2.7).
    @Test func tabFingeringLeavesTheStaffAlone() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        setting.showStaff = true
        let (document, controller) = try window(
            TestFiles.url("Fixtures/generated/techniques.gp5"), setting: setting)
        defer { document.close() }
        func fingers() -> (staff: [String], tab: [String]) {
            let lines = controller.score.scoreView.layout.lines
            return (
                lines.compactMap(\.staff).flatMap(\.techniques.fingers).map(\.text).sorted(),
                lines.flatMap(\.techniques.fingers).map(\.text)
            )
        }
        #expect(fingers().staff == ["1", "m"] && fingers().tab.isEmpty)
        setting.showTabFingering = true
        #expect(fingers().staff == ["1", "m"] && fingers().tab == ["1", "m"])
    }

    /// Clicking and typing still work on the tab, and the staff follows.
    @Test func typingOnTheTabChangesTheStaff() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        setting.showStaff = true
        let (document, controller) = try window(setting: setting)
        defer { document.close() }
        let view = controller.score.scoreView
        let line = try #require(view.layout.lines.first)
        let moment = try #require(line.bars.first?.moments.first)
        let hit = try #require(
            view.layout.target(at: CGPoint(x: moment.x, y: line.stringYs[2])))
        #expect(hit.string == 3 && hit.bar == 0 && hit.tick == moment.tick)
        let before = try #require(line.staff?.heads)
        controller.window?.makeFirstResponder(view)
        KeyReplay.press([try #require(KeyStroke(name: "7"))], in: try #require(controller.window))
        let after = try #require(view.layout.lines.first?.staff?.heads)
        #expect(after != before)
    }

    /// The cursor's bracket has the space between the staff and the strings to itself.
    @Test func theCursorsBracketStaysClearOfTheStaff() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        setting.showStaff = true
        for url in [TestFiles.softSpot, TestFiles.noPunctuation] {
            let (document, controller) = try window(url, setting: setting)
            defer { document.close() }
            let view = controller.score.scoreView
            for line in view.layout.lines {
                let staff = try #require(line.staff)
                for moment in line.bars.flatMap({ bar in bar.moments.map { (bar.index, $0) } }) {
                    view.cursor = TabCursor(
                        bar: moment.0, tick: moment.1.tick, string: 1, voice: 0, beat: 0)
                    let bracket = try #require(view.cursorBracketFrame)
                    let stems = staff.rhythm.stems.map {
                        CGRect(
                            x: view.tabOrigin.x + $0.frame.minX * view.zoom,
                            y: view.tabOrigin.y + $0.frame.minY * view.zoom,
                            width: $0.frame.width * view.zoom,
                            height: $0.frame.height * view.zoom)
                    }
                    #expect(!stems.contains { $0.insetBy(dx: 0, dy: -1).intersects(bracket) })
                    #expect(bracket.height >= 4 * view.zoom)
                    view.cursor?.voice = 1
                    let below = try #require(view.cursorBracketFrame)
                    let end = view.tabOrigin.y + (line.top + line.height) * view.zoom
                    #expect(below.maxY <= end + 0.01 && below.height >= 4 * view.zoom)
                }
            }
        }
    }

    /// In the narrowest window the buttons that were there before stay; the switch goes into the
    /// toolbar's » menu, where it still works.
    @Test func theNarrowestWindowKeepsTheOtherButtons() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        let (document, controller) = try window(setting: setting)
        defer { document.close() }
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: window.minSize.width, height: 500))
        window.layoutIfNeeded()
        let toolbar = try #require(window.toolbar)
        let shown = (toolbar.visibleItems ?? []).map(\.itemIdentifier)
        #expect([.rhythm, .zoom, .sidePanel].allSatisfy(shown.contains))
        let item = try #require(toolbar.items.first { $0.itemIdentifier == .staff })
        let command = try #require(item.menuFormRepresentation)
        #expect(NSApp.sendAction(try #require(command.action), to: command.target, from: command))
        #expect(setting.showStaff)
    }
}
