import AppKit
import Testing

@testable import TabEditor

/// The small window shown when the app starts without a file: recent songs, one click each, and
/// Open Other… for the rest.
@MainActor
@Suite struct RecentTabsTests {
    @Test func recentFilesShowSongAndFileName() {
        let tabs = RecentTab.list(from: [TestFiles.softSpot, TestFiles.noPunctuation])
        #expect(tabs.map(\.title) == ["Soft Spot — keshi", "No Punctuation — beabadoobee"])
        #expect(tabs.map(\.fileName) == ["soft-spot.gp5", "no-punctuation.gp5"])
        #expect(tabs.map(\.url) == [TestFiles.softSpot, TestFiles.noPunctuation])
    }

    @Test func missingFilesAreLeftOut() {
        let tabs = RecentTab.list(from: [TestFiles.url("nowhere/gone.gp5"), TestFiles.softSpot])
        #expect(tabs.map(\.fileName) == ["soft-spot.gp5"])
    }

    @Test func unreadableFilesShowTheirFileName() {
        let tabs = RecentTab.list(from: [TestFiles.url("Fixtures/broken/garbage.gp5")])
        #expect(tabs.map(\.title) == ["garbage"])
        #expect(tabs.map(\.fileName) == ["garbage.gp5"])
    }

    @Test func clickingASongOpensIt() {
        var opened: [URL] = []
        let controller = RecentTabsWindowController(
            tabs: RecentTab.list(from: [TestFiles.softSpot, TestFiles.noPunctuation]),
            open: { opened.append($0) }, openOther: {})
        _ = controller.window
        #expect(controller.table.numberOfRows == 2)
        #expect(controller.emptyLabel.isHidden)
        controller.openTab(at: 1)
        #expect(opened == [TestFiles.noPunctuation])
    }

    @Test func openOtherAsksForAFile() {
        var asked = false
        let controller = RecentTabsWindowController(
            tabs: [], open: { _ in }, openOther: { asked = true })
        _ = controller.window
        #expect(controller.openOtherButton.title == "Open Other…")
        controller.openOtherButton.performClick(nil)
        #expect(asked)
    }

    @Test func newSongMakesAnUntitledSong() throws {
        var made = 0
        let controller = RecentTabsWindowController(
            tabs: RecentTab.list(from: [TestFiles.softSpot]), open: { _ in }, openOther: {},
            newSong: { made += 1 })
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        let button = controller.newSongButton
        #expect(button.title == "New Song")
        // Beside Open Other…, on its left.
        let new = button.convert(button.bounds, to: nil)
        let other = controller.openOtherButton.convert(controller.openOtherButton.bounds, to: nil)
        #expect(new.maxX <= other.minX && abs(new.midY - other.midY) < 1)
        button.performClick(nil)
        #expect(made == 1)
    }

    @Test func theWindowCarriesTheAppsName() throws {
        let controller = RecentTabsWindowController(tabs: [], open: { _ in }, openOther: {})
        let window = try #require(controller.window)
        #expect(window.title == "Tirando")
        func labels(in view: NSView) -> [String] {
            ((view as? NSTextField).map { [$0.stringValue] } ?? [])
                + view.subviews.flatMap(labels(in:))
        }
        let content = try #require(window.contentView)
        #expect(labels(in: content).contains("Tirando"))
    }

    @Test func noRecentSongsSaysSo() {
        let controller = RecentTabsWindowController(tabs: [], open: { _ in }, openOther: {})
        _ = controller.window
        #expect(controller.table.numberOfRows == 0)
        #expect(!controller.emptyLabel.isHidden)
        #expect(controller.emptyLabel.stringValue == "No recent tabs yet")
    }
}
