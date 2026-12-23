import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// View › New Sections (S7.3: A, 1a): start on a new line, or run on in the same line. Each test
/// has its own settings store, never the app's real one.
@MainActor
@Suite struct NewSectionsTests {
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suiteName))
    }

    private func forget() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private func window(
        _ url: URL = TestFiles.noPunctuation, setting: TechniqueSetting
    ) throws -> (TabDocument, DocumentWindowController) {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        let controller = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: url.lastPathComponent, rhythm: RhythmSetting(defaults: try defaults()),
            techniques: setting)
        document.addWindowController(controller)
        controller.window?.layoutIfNeeded()
        controller.score.animatesScrolling = false
        return (document, controller)
    }

    private func items() throws -> [NSMenuItem] {
        let view = try #require(MainMenu.make().item(withTitle: "View")?.submenu)
        let header = try #require(view.items.firstIndex { $0.title == "New Sections" })
        try #require(view.items.count > header + 3)
        return Array(view.items[(header - 2)...(header + 3)])
    }

    /// Chooses an item of the menu (0 on a new line, 1 running on), as a click does.
    private func choose(_ index: Int, in controller: DocumentWindowController) throws {
        let item = try items()[3 + index]
        #expect(controller.validateMenuItem(item))
        #expect(NSApp.sendAction(try #require(item.action), to: controller, from: item))
    }

    private func ticks(_ controller: DocumentWindowController) throws -> [Bool] {
        try items()[3...4].map {
            _ = controller.validateMenuItem($0)
            return $0.state == .on
        }
    }

    /// The bars (0-based) that start a section but not a line.
    private func inside(_ controller: DocumentWindowController) -> [Int] {
        let layout = controller.score.scoreView.layout
        let starts = Set(layout.lines.compactMap(\.bars.first?.index))
        return SongOverview(controller.score.song, fileName: "").sections.map { $0.bar - 1 }
            .filter { !starts.contains($0) }
    }

    @Test func theMenuHasBothChoicesUnderAHeadingAfterRhythm() throws {
        let items = try items()
        #expect(
            items.map(\.title) == [
                "Rhythm", "", "New Sections", "Start on a new line", "Run on in the same line", "",
            ])
        #expect(items[2].isSectionHeader)
    }

    @Test func theChoiceIsForEveryOpenSongAndRemembered() throws {
        defer { forget() }
        let setting = TechniqueSetting(defaults: try defaults())
        let (first, one) = try window(setting: setting)
        let (second, two) = try window(TestFiles.softSpot, setting: setting)
        defer {
            first.close()
            second.close()
        }
        #expect(inside(one).isEmpty && inside(two).isEmpty)
        #expect(try ticks(one) == [true, false])
        let (song, lines) = (one.score.song, one.score.scoreView.layout.lines.count)
        try choose(1, in: one)
        #expect(!inside(one).isEmpty && !inside(two).isEmpty)
        #expect(one.score.scoreView.layout.lines.count < lines)
        #expect(try ticks(one) == [false, true] && ticks(two) == [false, true])
        #expect(TechniqueSetting(defaults: try defaults()).sectionsRunOn)
        #expect(one.score.song == song && !first.isDocumentEdited)
        try choose(0, in: two)
        #expect(inside(one).isEmpty && one.score.scoreView.layout.lines.count == lines)
        #expect(!TechniqueSetting(defaults: try defaults()).sectionsRunOn)
    }

    @Test func theCursorStaysOnItsNote() throws {
        defer { forget() }
        let (document, controller) = try window(setting: TechniqueSetting(defaults: try defaults()))
        defer { document.close() }
        let cursor = controller.score.cursorMap.moved(controller.score.cursor, .nextMoment)
        controller.score.cursor = cursor
        try choose(1, in: controller)
        #expect(controller.score.cursor == cursor)
    }

    /// Clicking a section in the middle of a line marks that section, not the one before it.
    @Test func theSidebarMarksTheSectionThatWasClicked() throws {
        defer { forget() }
        let (document, controller) = try window(setting: TechniqueSetting(defaults: try defaults()))
        defer { document.close() }
        try choose(1, in: controller)
        let (score, table) = (controller.score, controller.sidebar.sectionsTable)
        let layout = score.scoreView.layout
        let bar = try #require(
            inside(controller).first { (layout.lineIndex(ofBar: $0) ?? 0) >= 2 })
        let line = try #require(layout.lineIndex(ofBar: bar))
        try #require(line + 6 < layout.lines.count)  // the page can scroll to it
        let row = try #require(
            SongOverview(score.song, fileName: "").sections.firstIndex { $0.bar - 1 == bar })
        table.selectRowIndexes([row], byExtendingSelection: false)
        #expect(score.topBar == bar && table.selectedRow == row)
        // Scrolled away and back by hand, it is the section at the top again.
        let clip = try #require(score.scoreView.enclosingScrollView?.contentView)
        let place = clip.bounds.origin
        clip.scroll(to: .zero)
        #expect(table.selectedRow == 0)
        clip.scroll(to: place)
        #expect(score.topBar == layout.lines[line].bars.first?.index)
        #expect(table.selectedRow == row - 1)
    }

    @Test func switchingThereAndBackKeepsThePlace() throws {
        defer { forget() }
        let (document, controller) = try window(setting: TechniqueSetting(defaults: try defaults()))
        defer { document.close() }
        try choose(1, in: controller)
        let bar = try #require(
            inside(controller).first {
                (controller.score.scoreView.layout.lineIndex(ofBar: $0) ?? 0) >= 2
            })
        try choose(0, in: controller)
        controller.score.jump(toBar: bar)
        let clip = try #require(controller.score.scoreView.enclosingScrollView?.contentView)
        let (place, row) = (clip.bounds.origin, controller.sidebar.sectionsTable.selectedRow)
        for choice in [1, 0, 1, 0] {
            try choose(choice, in: controller)
            #expect(controller.score.topBar == bar)
            #expect(controller.sidebar.sectionsTable.selectedRow == row)
        }
        #expect(clip.bounds.origin == place)
    }

    @Test func aNameInsideALineCanBeDoubleClicked() throws {
        defer { forget() }
        let (document, controller) = try window(setting: TechniqueSetting(defaults: try defaults()))
        defer { document.close() }
        try choose(1, in: controller)
        let view = controller.score.scoreView
        let bar = try #require(inside(controller).first)
        let line = try #require(view.layout.lineIndex(ofBar: bar).map { view.layout.lines[$0] })
        let name = SongOverview(controller.score.song, fileName: "").sections.first {
            $0.bar - 1 == bar
        }?.name
        let label = try #require(
            line.labels.first { $0.kind == .sectionName && $0.text == name }
        ).frame
        let place = CGPoint(
            x: view.tabOrigin.x + label.midX * view.zoom,
            y: view.tabOrigin.y + label.midY * view.zoom)
        view.mouseDown(
            with: try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: view.convert(place, to: nil),
                    modifierFlags: [], timestamp: 0,
                    windowNumber: controller.window?.windowNumber ?? 0, context: nil,
                    eventNumber: 0, clickCount: 2, pressure: 1)))
        #expect(controller.isBarPanelOpen && controller.score.cursor.bar == bar)
        #expect(controller.barPanel.nameField.stringValue == name)
    }
}
