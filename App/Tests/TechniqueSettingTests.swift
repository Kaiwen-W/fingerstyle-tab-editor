import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

@MainActor
@Suite struct TechniqueSettingTests {
    private let suite = "TabEditorTests-\(UUID().uuidString)"

    private func makeWindow(_ setting: TechniqueSetting) throws -> DocumentWindowController {
        let url = TestFiles.url("Fixtures/generated/techniques.gp5")
        let song = try GP5.read(Array(Data(contentsOf: url)))
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: url.lastPathComponent),
            fileName: url.lastPathComponent, techniques: setting)
        controller.window?.layoutIfNeeded()
        return controller
    }

    private func viewItem(_ title: String) throws -> NSMenuItem {
        let menu = try #require(MainMenu.make().item(withTitle: "View")?.submenu)
        return try #require(menu.item(withTitle: title))
    }

    @Test func tabFingeringIsOptionalAndIndependentOfHits() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let setting = TechniqueSetting(defaults: defaults)
        let one = try makeWindow(setting)
        let two = try makeWindow(setting)
        defer {
            one.close()
            two.close()
        }
        let item = try viewItem("Show Fingering on Tab")
        let action = try #require(item.action)
        func fingers(_ window: DocumentWindowController) -> [String] {
            window.score.scoreView.layout.lines.flatMap { $0.techniques.fingers }.map(\.text)
        }
        #expect(fingers(one).isEmpty && fingers(two).isEmpty)
        #expect(one.validateMenuItem(item) && item.state == .off)
        #expect(NSApp.sendAction(action, to: one, from: item))
        #expect(fingers(one) == ["1", "m"])
        #expect(fingers(two) == fingers(one))
        #expect(two.validateMenuItem(item) && item.state == .on)
        #expect(TechniqueSetting(defaults: defaults).showTabFingering)
        setting.boxedHits = true
        #expect(fingers(one) == ["1", "m"])
        #expect(NSApp.sendAction(action, to: two, from: item))
        #expect(fingers(one).isEmpty && fingers(two).isEmpty)
        #expect(!TechniqueSetting(defaults: defaults).showTabFingering)
        #expect(setting.boxedHits)
    }

    @Test func tabUsesSofterGreyInBothAppearances() throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        #expect(ScoreView.colors(for: light).fingering == TabColors.light.fingering)
        #expect(ScoreView.colors(for: dark).fingering == TabColors.dark.fingering)
    }

    @Test func hitsFollowTheMenuAcrossWindowsAndLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let setting = TechniqueSetting(defaults: defaults)
        let one = try makeWindow(setting)
        let two = try makeWindow(setting)
        defer {
            one.close()
            two.close()
        }
        let words = try viewItem("Full words")
        let initials = try viewItem("Boxed initials")
        func labels(_ window: DocumentWindowController) -> [String] {
            window.score.scoreView.layout.lines.flatMap { $0.techniques.texts }
                .filter { $0.kind == .hit }.map(\.text)
        }
        #expect(labels(one) == ["Tap", "Slap", "Pop"])
        #expect(one.validateMenuItem(words) && words.state == .on)
        let chooseInitials = try #require(initials.action)
        #expect(NSApp.sendAction(chooseInitials, to: one, from: initials))
        #expect(labels(one) == ["T", "S", "P"])
        #expect(labels(two) == labels(one))
        #expect(two.validateMenuItem(initials) && initials.state == .on)
        #expect(two.validateMenuItem(words) && words.state == .off)
        #expect(TechniqueSetting(defaults: defaults).boxedHits)
        let chooseWords = try #require(words.action)
        #expect(NSApp.sendAction(chooseWords, to: two, from: words))
        #expect(labels(one) == ["Tap", "Slap", "Pop"])
    }
}
