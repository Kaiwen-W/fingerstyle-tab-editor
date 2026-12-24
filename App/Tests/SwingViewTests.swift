import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Swing in the window (S8.2: B, 1a 2b): the Feel row in the Bar panel and the Swing slider.
@MainActor
@Suite struct SwingViewTests {
    private typealias Window = PlaybackCursorTests.Window

    /// Soft Spot with the cursor in bar 9, where Verse 1 starts; Pre-chorus 1 starts at bar 17.
    private func open() throws -> Window {
        let it = try PlaybackCursorTests().open(TestFiles.softSpot)
        it.score.cursor = start(ofBar: 8)
        return it
    }

    private func start(ofBar bar: Int) -> TabCursor {
        TabCursor(bar: bar, tick: 0, string: 1, voice: 0, beat: 0)
    }

    private func swung(_ it: Window) -> [Int] {
        it.score.song.measureHeaders.indices.filter { it.score.song.feel(ofBar: $0) != .straight }
    }

    private func menu() throws -> NSMenu {
        try #require(MainMenu.make().items.first { $0.title == "Bar" }?.submenu)
    }

    private func openRow(_ it: Window) throws {
        let item = try #require(menu().item(withTitle: "Feel…"))
        #expect(it.score.validateMenuItem(item) && item.keyEquivalent.isEmpty)
        _ = NSApp.sendAction(try #require(item.action), to: it.score, from: item)
        it.window.layoutIfNeeded()
    }

    private func press(_ feel: Feel, _ it: Window) throws {
        try #require(it.controller.barPanel.feelButtons[feel]).performClick(nil)
    }

    private func choose(_ reach: FeelReach, _ it: Window) {
        let list = it.controller.barPanel.reachPopUp
        list.selectItem(withTag: reach.rawValue)
        _ = list.sendAction(list.action, to: list.target)
    }

    private func signs(_ it: Window) -> [TabLayout.Marks.Symbol.Kind] {
        it.score.scoreView.layout.lines.flatMap(\.marks.symbols).map(\.kind)
            .filter { [.swingEighths, .swingSixteenths, .straight].contains($0) }
    }

    // MARK: The Bar panel

    @Test func theFeelRowOpensFromTheMenu() throws {
        let it = try open()
        defer { it.document.close() }
        try openRow(it)
        let panel = it.controller.barPanel
        #expect(it.controller.isBarPanelOpen && panel.focusedRow == .feel)
        let buttons = Feel.allCases.compactMap { panel.feelButtons[$0] }
        try #require(buttons.count == 3)
        #expect(
            buttons.map { $0.accessibilityLabel() ?? "" }
                == ["Straight", "Swung quavers", "Swung semiquavers"])
        #expect(buttons.map(\.toolTip) == ["Straight", "Swung quavers", "Swung semiquavers"])
        #expect(buttons.map { $0.state == .on } == [true, false, false])
        #expect(panel.feelNote.stringValue == "Straight, no change")
        #expect(
            panel.reachPopUp.itemTitles
                == ["Until the next change", "To the end of the section", "This bar only"])
        #expect(panel.reachPopUp.titleOfSelectedItem == "Until the next change")
        // All in the panel, none on another.
        for (index, button) in buttons.enumerated() {
            let frame = button.convert(button.bounds, to: panel.view)
            #expect(panel.view.bounds.contains(frame) && button.image != nil)
            if index > 0 {
                let before = buttons[index - 1].convert(buttons[index - 1].bounds, to: panel.view)
                #expect(before.maxX <= frame.minX + 1)
            }
        }
        #expect(Set(buttons.map(\.frame.width)).count == 1)
        for label in [panel.feelNote, panel.reachLabel] {
            #expect(label.frame.width >= label.intrinsicContentSize.width, "\(label.stringValue)")
        }
        it.press("esc")
        #expect(it.window.firstResponder === it.score.scoreView)
    }

    @Test func aSectionSwingsInOneStep() throws {
        let it = try open()
        defer { it.document.close() }
        let before = it.score.song
        try openRow(it)
        choose(.endOfSection, it)
        #expect(it.score.song == before)  // it is for the next sign chosen
        try press(.swungQuavers, it)
        #expect(swung(it) == Array(8..<16) && signs(it) == [.swingEighths, .straight])
        let panel = it.controller.barPanel
        #expect(panel.feelButtons[.swungQuavers]?.state == .on)
        #expect(panel.feelButtons[.straight]?.state == .off)
        #expect(panel.feelNote.stringValue == "Swung quavers, changes here")
        #expect(panel.reachPopUp.titleOfSelectedItem == "To the end of the section")
        // The one that is on stays on.
        try press(.swungQuavers, it)
        #expect(panel.feelButtons[.swungQuavers]?.state == .on && swung(it) == Array(8..<16))
        // It follows the cursor.
        it.score.cursor = start(ofBar: 9)
        #expect(panel.feelNote.stringValue == "Swung quavers, no change")
        it.score.cursor = start(ofBar: 16)
        #expect(panel.feelNote.stringValue == "Straight, changes here")
        it.score.cursor = start(ofBar: 0)
        #expect(panel.feelNote.stringValue == "Straight, start of the song")
        it.press("esc cmd+z")
        #expect(it.score.song == before && signs(it).isEmpty)
    }

    @Test func withBarsSelectedHowFarIsGreyAndOnlyTheyChange() throws {
        let it = try open()
        defer { it.document.close() }
        try openRow(it)
        it.press("esc")
        let panel = it.controller.barPanel
        #expect(panel.reachPopUp.isEnabled)
        let bars = TabSelection(
            anchor: start(ofBar: 8), head: start(ofBar: 10), isWholeBars: true)
        it.score.select(bars)
        #expect(!panel.reachPopUp.isEnabled)
        #expect(panel.feelNote.stringValue == "Bars 9 to 11: straight")
        try press(.swungSemiquavers, it)
        #expect(swung(it) == [8, 9, 10] && signs(it) == [.swingSixteenths, .straight])
        #expect(it.score.selection == bars)  // so another can be tried
        try press(.swungQuavers, it)
        #expect(swung(it) == [8, 9, 10] && signs(it) == [.swingEighths, .straight])
        it.score.select(nil)
        #expect(panel.reachPopUp.isEnabled)
    }

    // MARK: The slider

    @Test func theSliderIsThereOnlyInASongThatSwings() throws {
        let it = try open()
        defer { it.document.close() }
        it.bar.practiceButton.performClick(nil)
        it.window.layoutIfNeeded()
        let strip = it.score.practiceStrip
        #expect(strip.swingSlider.isHidden)
        try openRow(it)
        try press(.swungQuavers, it)
        it.window.layoutIfNeeded()
        #expect(!strip.swingSlider.isHidden && strip.swingSlider.superview === strip)
        #expect(strip.swingSlider.doubleValue == 100 && !it.bar.isPracticing)
        it.press("esc cmd+z")
        it.window.layoutIfNeeded()
        #expect(strip.swingSlider.isHidden)
    }

    @Test func theSliderFitsAtEveryWidth() throws {
        let strip = PracticeStripView(frame: NSRect(x: 0, y: 0, width: 900, height: 36))
        strip.state.swing = 100
        for width in stride(from: 1000.0, through: 260, by: -20) {
            strip.frame = NSRect(
                x: 0, y: 0, width: width, height: strip.height(forWidth: width))
            strip.layoutSubtreeIfNeeded()
            let shown = strip.subviews.filter { !$0.isHidden }
            #expect(shown.contains(strip.swingSlider))
            for (index, view) in shown.enumerated() {
                #expect(strip.bounds.contains(view.frame), "\(width)")
                for other in shown.dropFirst(index + 1) {
                    #expect(!view.frame.intersects(other.frame), "\(width)")
                }
            }
        }
    }

    @Test func theSliderChangesWhatIsHeardButNotTheSong() throws {
        let it = try open()
        defer { it.document.close() }
        try openRow(it)
        try press(.swungQuavers, it)
        let song = it.score.song
        let strip = it.score.practiceStrip
        strip.swingSlider.doubleValue = 50
        _ = strip.swingSlider.sendAction(strip.swingSlider.action, to: strip.swingSlider.target)
        #expect(it.playback.practice.swing == 50 && it.bar.isPracticing)
        #expect(it.score.song == song)
        it.press("esc space")
        #expect(it.player.performance == PlaybackPerformance(song: song, track: 0, swing: 50))
        #expect(it.player.performance != PlaybackPerformance(song: song, track: 0))
        // While it plays: the music goes on from the same place on the tab.
        let time = try it.time(bar: 9) + 0.4
        it.reach(time)
        let place = try #require(it.playback.events.place(at: time))
        strip.swingSlider.doubleValue = 100
        _ = strip.swingSlider.sendAction(strip.swingSlider.action, to: strip.swingSlider.target)
        #expect(it.playback.isPlaying && it.player.starts.count == 1)
        #expect(it.player.performance == PlaybackPerformance(song: song, track: 0))
        let after = try #require(it.playback.events.place(at: it.player.position))
        #expect(after.bar == place.bar && abs(after.tick - place.tick) < 0.01)
        #expect(it.player.shifts.count == 1 && it.player.shifts != [0])
        #expect(!it.bar.isPracticing)
    }

    @Test func aLoopSwingsToo() throws {
        let it = try open()
        defer { it.document.close() }
        try openRow(it)
        try press(.swungQuavers, it)
        it.playback.set(swing: 60)
        it.press("esc cmd+l space")
        #expect(
            it.player.performance
                == PlaybackPerformance(song: it.score.song, track: 0, bars: 8...8, swing: 60))
    }

    // MARK: Pictures for review (out/ is not in git)

    @Test func pictures() throws {
        let it = try open()
        defer { it.document.close() }
        try openRow(it)
        choose(.endOfSection, it)
        try press(.swungQuavers, it)
        it.bar.practiceButton.performClick(nil)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            it.window.appearance = NSAppearance(named: look)
            it.window.layoutIfNeeded()
            try WindowSnapshot.write(it.window, to: TestFiles.url("out/s82/app-\(name).png"))
        }
        it.score.select(
            TabSelection(anchor: start(ofBar: 8), head: start(ofBar: 9), isWholeBars: true))
        it.window.layoutIfNeeded()
        try WindowSnapshot.write(it.window, to: TestFiles.url("out/s82/app-selected.png"))
        it.controller.barPanel.closeButton.performClick(nil)
        it.window.layoutIfNeeded()
        try WindowSnapshot.write(it.window, to: TestFiles.url("out/s82/app-wide.png"))
    }
}
