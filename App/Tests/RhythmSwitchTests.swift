import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Switching between the three rhythm styles: toolbar, View › Rhythm, every open window, and
/// the choice remembered. Each test has its own settings store, never the app's real one.
@MainActor
@Suite struct RhythmSwitchTests {
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"

    private func setting() throws -> RhythmSetting {
        RhythmSetting(defaults: try #require(UserDefaults(suiteName: suiteName)))
    }

    private func forget() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    private func window(
        _ url: URL = TestFiles.softSpot, rhythm: RhythmSetting
    ) throws -> (TabDocument, DocumentWindowController) {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        let controller = DocumentWindowController(
            song: try #require(document.song), overview: try #require(document.overview),
            fileName: url.lastPathComponent, rhythm: rhythm)
        document.addWindowController(controller)
        controller.window?.layoutIfNeeded()
        return (document, controller)
    }

    private func control(_ controller: DocumentWindowController) throws -> NSSegmentedControl {
        let toolbar = try #require(controller.window?.toolbar)
        #expect(controller.toolbarDefaultItemIdentifiers(toolbar).contains(.rhythm))
        let item = try #require(
            controller.toolbar(
                toolbar, itemForItemIdentifier: .rhythm, willBeInsertedIntoToolbar: true))
        return try #require(item.view as? NSSegmentedControl)
    }

    @Test func startsWithMelodyAboveThumbBelow() throws {
        defer { forget() }
        let setting = try setting()
        #expect(setting.style == .aboveAndBelow)
        let (document, controller) = try window(rhythm: setting)
        defer { document.close() }
        #expect(controller.score.rhythm == .aboveAndBelow)
        let first = try #require(controller.score.scoreView.layout.lines.first)
        #expect(first.rhythm.stems.contains { $0.voice == 1 })
        #expect(try control(controller).selectedSegment == 1)
    }

    @Test func theToolbarSwitchesTheStyleAndItIsRemembered() throws {
        defer { forget() }
        let (document, controller) = try window(rhythm: try setting())
        defer { document.close() }
        let control = try control(controller)
        #expect(control.segmentCount == 3)
        #expect(control.target === controller)
        control.selectedSegment = 0
        control.sendAction(control.action, to: control.target)
        #expect(controller.score.rhythm == .underTab)
        #expect(controller.score.scoreView.layout.lines.first?.rhythm.stems.first?.voice == 0)
        // A new launch (a fresh setting on the same store) starts with the last choice.
        #expect(try setting().style == .underTab)
    }

    @Test func theMenuSwitchesEveryOpenWindow() throws {
        defer { forget() }
        let setting = try setting()
        let (first, one) = try window(rhythm: setting)
        let (second, two) = try window(TestFiles.noPunctuation, rhythm: setting)
        defer {
            first.close()
            second.close()
        }
        let item = NSMenuItem(
            title: "Stems on the Numbers",
            action: #selector(DocumentWindowController.setRhythmStyle(_:)), keyEquivalent: "3")
        item.tag = 2
        one.setRhythmStyle(item)
        #expect(one.score.rhythm == .onNumbers)
        #expect(two.score.rhythm == .onNumbers)
        #expect(try control(two).selectedSegment == 2)
        // The menu ticks the style in use.
        #expect(two.validateMenuItem(item))
        #expect(item.state == .on)
        item.tag = 0
        #expect(two.validateMenuItem(item))
        #expect(item.state == .off)
    }

    @Test func switchingKeepsTheSameBarsInView() throws {
        defer { forget() }
        let setting = try setting()
        let (document, controller) = try window(rhythm: setting)
        defer { document.close() }
        controller.score.animatesScrolling = false
        controller.score.jump(toBar: 56)
        setting.style = .underTab
        #expect(controller.score.topBar == 56)
    }
}
