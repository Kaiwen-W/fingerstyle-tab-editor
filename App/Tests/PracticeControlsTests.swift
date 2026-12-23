import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// The practice controls (S5.5: C with 1a + 1b, 2a, 3a + 3b): the strip, the loop's brackets,
/// tempo, metronome and count-in.
@MainActor
@Suite struct PracticeControlsTests {
    private typealias Window = PlaybackCursorTests.Window

    private func open(_ url: URL = TestFiles.softSpot) throws -> Window {
        try PlaybackCursorTests().open(url)
    }

    /// Six bars, played 1 2 3 2 4 5 6 2 4.
    private func openRepeats() throws -> Window {
        try open(TestFiles.url("Fixtures/generated/structure.gp5"))
    }

    private func isClose(_ a: Double?, _ b: Double, _ most: Double = 1e-6) -> Bool {
        a.map { abs($0 - b) < most } == true
    }

    private func enter(_ text: String, in field: NSTextField, of it: Window) {
        it.window.makeFirstResponder(field)
        field.stringValue = text
        field.currentEditor()?.string = text
        KeyReplay.press([KeyStroke(.returnKey)], in: it.window)
    }

    private func loopEvents(_ it: Window, _ bars: ClosedRange<Int>) -> PlaybackEvents {
        PlaybackEvents(song: it.score.song, track: 0, bars: bars)
    }

    // MARK: The strip

    @Test func thePracticeButtonOpensTheStrip() throws {
        let it = try open()
        defer { it.document.close() }
        let (strip, button) = (it.score.practiceStrip, it.bar.practiceButton)
        #expect(strip.isHidden && it.score.scrollView.frame.minY == it.bar.frame.maxY)
        #expect(button.frame.maxX > it.bar.bounds.maxX - 16 && !button.isHidden)
        #expect(it.bar.songLine.frame.maxX <= button.frame.minX)
        button.performClick(nil)
        it.window.layoutIfNeeded()
        #expect(!strip.isHidden && strip.frame.height >= 34)
        #expect(strip.frame.minY == it.bar.frame.maxY)
        #expect(it.score.scrollView.frame.minY == strip.frame.maxY)
        #expect(it.window.firstResponder === it.score.scoreView)
        button.performClick(nil)
        it.window.layoutIfNeeded()
        #expect(strip.isHidden && it.score.scrollView.frame.minY == it.bar.frame.maxY)
    }

    @Test func everythingInTheStripFits() throws {
        let strip = PracticeStripView(frame: NSRect(x: 0, y: 0, width: 900, height: 36))
        var heights: [CGFloat] = []
        for width in stride(from: 900.0, through: 260, by: -20) {
            let height = strip.height(forWidth: width)
            strip.frame = NSRect(x: 0, y: 0, width: width, height: height)
            strip.layoutSubtreeIfNeeded()
            let shown = strip.subviews.filter { !$0.isHidden }
            for (index, view) in shown.enumerated() {
                #expect(strip.bounds.contains(view.frame), "\(width)")
                for other in shown.dropFirst(index + 1) {
                    #expect(!view.frame.intersects(other.frame), "\(width)")
                }
            }
            let always = [
                strip.speedSlider, strip.percentField, strip.bpmField, strip.loopBox,
                strip.fromField, strip.toField, strip.metronomeBox, strip.countInBox,
            ]
            #expect(always.allSatisfy { !$0.isHidden })
            heights.append(height)
        }
        #expect(heights == heights.sorted() && heights[0] < 40)
        // The usual window with both side panels open keeps it on one row.
        #expect(strip.height(forWidth: 575) == heights[0])
    }

    @Test func aShortWindowDropsTheStripBeforeThePlayBar() throws {
        let it = try open()
        defer { it.document.close() }
        it.bar.practiceButton.performClick(nil)
        for (height, strip, bar) in [(800.0, true, true), (460, false, true), (420, false, false)] {
            it.window.setFrame(NSRect(x: 0, y: 0, width: 900, height: height), display: false)
            it.window.layoutIfNeeded()
            #expect(it.score.practiceStrip.isHidden == !strip && it.bar.isHidden == !bar)
        }
        it.window.setFrame(NSRect(x: 0, y: 0, width: 900, height: 800), display: false)
        it.window.layoutIfNeeded()
        #expect(!it.score.practiceStrip.isHidden)
    }

    @Test func aDotSaysThatSomethingIsOn() throws {
        let it = try open()
        defer { it.document.close() }
        #expect(!it.bar.isPracticing)
        for key in ["cmd+l", "opt+[", "opt+m", "opt+c"] {
            it.press(key)
            #expect(it.bar.isPracticing, "\(key)")
            it.press(key == "opt+[" ? "opt+0" : key)
            #expect(!it.bar.isPracticing, "\(key)")
        }
    }

    // MARK: Loops

    @Test func commandLLoopsTheCursorsBarOrTheSelection() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+right cmd+l")
        #expect(it.playback.loop == 2...2 && it.score.scoreView.loop == 2...2)
        let strip = it.score.practiceStrip
        #expect(strip.loopBox.state == .on)
        #expect(strip.fromField.stringValue == "3" && strip.toField.stringValue == "3")
        it.press("cmd+l")
        #expect(it.playback.loop == nil && it.score.scoreView.loop == nil)
        #expect(strip.loopBox.state == .off)
        it.press("shift+opt+right shift+opt+right cmd+l")
        #expect(it.playback.loop == 2...4 && it.score.selection == nil)
        // Other bars selected: those, instead of turning it off.
        it.press("cmd+down cmd+b cmd+l")
        #expect(it.playback.loop == 88...88)
    }

    @Test func aLoopPlaysItsBarsRoundAndRound() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+right shift+opt+right cmd+l opt+left right space")
        let events = loopEvents(it, 2...3)
        let length = events.seconds(at: events.length)
        // From the cursor, which is inside.
        let tick = it.score.cursor.tick
        #expect(it.score.cursor.bar == 2 && tick > 0)
        #expect(
            isClose(
                it.player.starts.last, try #require(events.seconds(ofBar: 2, tick: tick, near: 0))))
        #expect(isClose(it.player.loopLength, length))
        #expect(it.player.performance?.events == events)
        it.reach(length - 0.05)
        #expect(it.score.cursor.bar == 3)
        // The song's own time, not the loop's.
        #expect(
            isClose(
                it.bar.songLine.share.map { $0 * it.playback.length }, try it.time(bar: 4) - 0.05,
                0.001))
        it.reach(0.05)
        #expect(it.place == [2, 0] && it.playback.isPlaying)
        #expect(it.bar.barLabel.stringValue == "Bar 3 of 89")
        #expect(it.score.scoreView.playing?.sounding.isEmpty == false)
    }

    @Test func outsideTheLoopPlayStartsAtItsStart() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+right cmd+l cmd+up space")
        #expect(it.player.starts == [0] && it.place == [2, 0])
        #expect(it.playback.loop == 2...2)
    }

    @Test func backToStartIsTheLoopsStart() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right cmd+l right space")
        it.bar.startButton.performClick(nil)
        #expect(it.place == [1, 0] && it.player.starts.last == 0 && it.playback.isPlaying)
    }

    @Test func aLoopTurnedOnWhilePlayingCarriesOn() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        let (start, time) = (try it.time(bar: 1), try it.time(bar: 1) + 0.4)
        it.reach(time)
        it.press("cmd+l")
        #expect(it.playback.isPlaying && it.player.starts.count == 1)
        #expect(it.playback.loop == 1...1 && isClose(it.player.shifts.last, -start))
        #expect(isClose(it.player.position, 0.4) && it.score.cursor.bar == 1)
        // And off again: the song goes on.
        it.press("cmd+l")
        #expect(it.player.starts.count == 1 && isClose(it.player.position, time))
        #expect(it.player.loopLength == nil && it.playback.isPlaying)
        it.reach(try it.time(bar: 2) + 0.1)
        #expect(it.score.cursor.bar == 2)
    }

    @Test func aLoopSomewhereElseStartsThere() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.reach(1)
        let strip = it.score.practiceStrip
        enter("9", in: strip.fromField, of: it)
        #expect(it.playback.loop == 8...8 && it.player.starts == [0, 0])
        #expect(it.place == [8, 0] && it.playback.isPlaying)
    }

    @Test func aBeatOutsideTurnsTheLoopOff() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("shift+opt+right cmd+l cmd+up space")
        try it.click(bar: 1, tick: 960)
        #expect(it.playback.loop == 0...1)
        #expect(isClose(it.player.starts.last, try it.time(bar: 1, tick: 960)))
        try it.click(bar: 2, tick: 0)
        #expect(it.playback.loop == nil && it.playback.isPlaying)
        #expect(isClose(it.player.starts.last, try it.time(bar: 2)) && it.player.loopLength == nil)
    }

    @Test func aBarThatIsNeverPlayedCanBeLooped() throws {
        let it = try open(TestFiles.url("Fixtures/generated/structure.gp5"))
        defer { it.document.close() }
        // Bars 2–4 as they stand, though the song goes 2 3 2 4.
        it.press("opt+right shift+opt+right shift+opt+right cmd+l space")
        #expect(it.player.performance?.events.order == [1, 2, 3])
        #expect(it.playback.isPlaying)
    }

    @Test func theStripsFieldsSetTheLoop() throws {
        let it = try open()
        defer { it.document.close() }
        let strip = it.score.practiceStrip
        it.bar.practiceButton.performClick(nil)
        it.press("opt+right")
        // Before there is a loop they show the bar it would be.
        #expect(strip.fromField.stringValue == "2" && strip.toField.stringValue == "2")
        enter("8", in: strip.toField, of: it)
        #expect(it.playback.loop == 1...7 && strip.loopBox.state == .on)
        #expect(it.window.firstResponder === it.score.scoreView)
        enter("5", in: strip.fromField, of: it)
        #expect(it.playback.loop == 4...7)
        enter("20", in: strip.fromField, of: it)  // past its end
        #expect(it.playback.loop == 19...19 && strip.toField.stringValue == "20")
        enter("500", in: strip.toField, of: it)
        #expect(it.playback.loop == 19...88 && strip.toField.stringValue == "89")
        enter("x", in: strip.toField, of: it)
        #expect(it.playback.loop == 19...88 && strip.toField.stringValue == "89")
        // The box brings the same bars back.
        strip.loopBox.performClick(nil)
        #expect(it.playback.loop == nil && strip.toField.stringValue == "89")
        strip.loopBox.performClick(nil)
        #expect(it.playback.loop == 19...88)
    }

    @Test func theBracketsCanBeDragged() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right cmd+l")
        let view = it.score.scoreView
        func drag(_ end: ScoreView.LoopEnd, to bar: Int, side: CGFloat) throws {
            let frame = try #require(view.loopBracketFrame(end))
            let there = try #require(view.frame(ofBar: bar))
            let points = [
                CGPoint(x: frame.midX, y: frame.midY),
                CGPoint(x: there.minX + there.width * side, y: there.maxY - 20),
            ]
            let events = try zip([NSEvent.EventType.leftMouseDown, .leftMouseDragged], points).map {
                try #require(
                    NSEvent.mouseEvent(
                        with: $0, location: view.convert($1, to: nil), modifierFlags: [],
                        timestamp: 0, windowNumber: it.window.windowNumber, context: nil,
                        eventNumber: 0, clickCount: 1, pressure: 1))
            }
            view.mouseDown(with: events[0])
            view.mouseDragged(with: events[1])
            view.mouseUp(with: events[1])
        }
        let cursor = it.score.cursor
        try drag(.last, to: 6, side: 0.9)
        #expect(it.playback.loop == 1...6)
        try drag(.last, to: 6, side: 0.1)  // nearer to the end of the bar before
        #expect(it.playback.loop == 1...5)
        try drag(.first, to: 3, side: 0.1)
        #expect(it.playback.loop == 3...5)
        try drag(.first, to: 8, side: 0.1)  // not past the other end
        #expect(it.playback.loop == 5...5)
        #expect(it.score.cursor == cursor && it.score.selection == nil)
    }

    @Test func theSongLineShowsTheLoop() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+right shift+opt+right cmd+l")
        let part = try #require(it.bar.songLine.loop)
        #expect(isClose(part.lowerBound * it.playback.length, try it.time(bar: 2), 0.001))
        #expect(isClose(part.upperBound * it.playback.length, try it.time(bar: 4), 0.001))
        it.press("cmd+l")
        #expect(it.bar.songLine.loop == nil)
    }

    /// Bars put in or taken out before the loop move it with its music.
    @Test func theLoopStaysOnItsMusic() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+right opt+right shift+opt+right cmd+l cmd+up")
        #expect(it.playback.loop == 3...4)
        it.press("cmd+return")
        #expect(it.playback.loop == 4...5)
        it.press("cmd+z")
        #expect(it.playback.loop == 3...4)
        it.press("cmd+delete")
        #expect(it.playback.loop == 2...3)
        it.press("opt+right opt+right cmd+return")  // inside
        #expect(it.playback.loop == 2...4)
        it.press("cmd+z cmd+delete")
        #expect(it.playback.loop == 2...2)
        it.press("cmd+delete")
        #expect(it.playback.loop == nil)
    }

    // MARK: Tempo

    @Test func theTempoKeysGoInStepsOfFive() throws {
        let it = try open()
        defer { it.document.close() }
        let strip = it.score.practiceStrip
        #expect(strip.percentField.stringValue == "100" && strip.bpmField.stringValue == "106")
        it.press("opt+[ opt+[ space")
        #expect(isClose(it.playback.speed, 0.9) && isClose(it.player.speed, 0.9))
        #expect(strip.percentField.stringValue == "90" && strip.bpmField.stringValue == "95")
        #expect(isClose(strip.speedSlider.doubleValue, 90))
        it.press("opt+]")  // while playing
        #expect(isClose(it.player.speed, 0.95) && it.player.starts.count == 1)
        it.press("opt+0")
        #expect(it.player.speed == 1)
        for _ in 0..<20 { it.press("opt+[") }
        #expect(isClose(it.playback.speed, 0.25))
        for _ in 0..<40 { it.press("opt+]") }
        #expect(isClose(it.playback.speed, 1.5))
        // The time shown stays the song's.
        #expect(it.bar.timeLabel.stringValue.hasSuffix("/ 3:22"))
    }

    @Test func percentAndBpmCanBothBeTyped() throws {
        let it = try open()
        defer { it.document.close() }
        let strip = it.score.practiceStrip
        it.bar.practiceButton.performClick(nil)
        enter("80", in: strip.percentField, of: it)
        #expect(isClose(it.playback.speed, 0.8) && strip.bpmField.stringValue == "85")
        #expect(it.window.firstResponder === it.score.scoreView)
        enter("70 %", in: strip.percentField, of: it)
        #expect(isClose(it.playback.speed, 0.7))
        enter("90", in: strip.bpmField, of: it)
        #expect(isClose(it.playback.speed, 90.0 / 106))
        #expect(strip.bpmField.stringValue == "90" && strip.percentField.stringValue == "85")
        it.press("opt+[")  // to the next whole step
        #expect(isClose(it.playback.speed, 0.8))
        enter("fast", in: strip.bpmField, of: it)
        #expect(isClose(it.playback.speed, 0.8) && strip.bpmField.stringValue == "85")
        enter("1000", in: strip.bpmField, of: it)
        #expect(isClose(it.playback.speed, 1.5) && strip.bpmField.stringValue == "159")
        strip.speedSlider.doubleValue = 63
        strip.speedSlider.sendAction(strip.speedSlider.action, to: strip.speedSlider.target)
        #expect(isClose(it.playback.speed, 0.65))
        strip.normalButton.performClick(nil)
        #expect(it.playback.speed == 1)
    }

    @Test func theBpmIsThatOfThePlace() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("cmd+down")
        let events = it.playback.events
        let there = try #require(events.bpm(at: try it.time(bar: 88)))
        #expect(there != 106)
        let strip = it.score.practiceStrip
        #expect(strip.bpmField.stringValue == "\(there)")
        enter("\(there / 2)", in: strip.bpmField, of: it)
        #expect(isClose(it.playback.speed, Double(there / 2) / Double(there)))
        // While playing it follows the music.
        it.press("opt+0 cmd+up space")
        #expect(strip.bpmField.stringValue == "106")
        it.reach(try it.time(bar: 88) + 0.01)
        #expect(strip.bpmField.stringValue == "\(there)")
    }

    @Test func escapeLeavesAFieldAsItWas() throws {
        let it = try open()
        defer { it.document.close() }
        let strip = it.score.practiceStrip
        it.bar.practiceButton.performClick(nil)
        it.window.makeFirstResponder(strip.percentField)
        strip.percentField.currentEditor()?.string = "50"
        it.press("esc")
        #expect(it.playback.speed == 1 && strip.percentField.stringValue == "100")
        #expect(it.window.firstResponder === it.score.scoreView)
    }

    // MARK: Metronome and count-in

    @Test func theMetronomeCanBeTurnedOnWhilePlaying() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        #expect(!it.player.isMetronomeOn && it.player.clicks == it.playback.events.clicks)
        it.press("opt+m")
        #expect(it.player.isMetronomeOn && it.player.starts.count == 1)
        #expect(it.score.practiceStrip.metronomeBox.state == .on)
        it.score.practiceStrip.metronomeBox.performClick(nil)
        #expect(!it.player.isMetronomeOn && !it.playback.isMetronomeOn)
    }

    @Test func oneBarIsCountedInWhenPlayIsPressed() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+c")
        #expect(it.score.practiceStrip.countInBox.state == .on)
        let start = try it.time(bar: 1)
        it.press("space")
        #expect(it.player.countIn == it.playback.events.countIn(before: start))
        #expect(it.player.countIn.count == 4)
        // The cursor waits.
        it.reach(start - 0.5)
        #expect(it.status == "Count-in" && it.place == [1, 0])
        #expect(it.score.scoreView.playing?.bar == 1)
        #expect(it.score.scoreView.playing?.sounding.isEmpty == true)
        it.reach(start + 0.01)
        #expect(it.status == "Playing")
        // Not again for a clicked beat.
        try it.click(bar: 0, tick: 0)
        #expect(it.player.countIn.isEmpty && it.playback.isPlaying)
        it.press("space space")
        #expect(it.player.countIn.count == 4)
    }

    @Test func aLoopIsCountedInOnce() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right cmd+l opt+c space")
        #expect(it.player.countIn.count == 4 && it.player.starts == [0])
        it.reach(-0.3)
        #expect(it.status == "Count-in" && it.place == [1, 0])
        it.reach(0.6)
        it.reach(0)  // round again
        #expect(it.status == "Playing")
    }

    /// Whatever is changed while it counts in, the music hasn't started yet.
    @Test func aLoopTurnedOnDuringTheCountInCountsInAgain() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right opt+c space")
        it.reach(try it.time(bar: 1) - 0.5)
        it.press("cmd+l")
        #expect(it.playback.loop == 1...1 && it.player.shifts.isEmpty)
        #expect(it.player.starts.last == 0 && it.player.countIn.count == 4)
    }

    // MARK: The rest

    @Test func nothingChangesTheSong() throws {
        let it = try open()
        defer { it.document.close() }
        let song = it.score.song
        it.press("opt+[ cmd+l opt+m opt+c space space cmd+l")
        #expect(it.score.song == song && !it.document.isDocumentEdited)
        #expect(it.score.editor.undoName == nil)
    }

    @Test func eachWindowHasItsOwn() throws {
        let (one, other) = (try open(), try open())
        defer {
            one.document.close()
            other.document.close()
        }
        other.playback.player = one.player  // as the real guitar is shared
        one.press("opt+[ opt+m space")
        #expect(isClose(one.player.speed, 0.95) && one.player.isMetronomeOn)
        other.press("space")
        #expect(one.player.speed == 1 && !one.player.isMetronomeOn)
    }

    @Test func theMenuTicksWhatIsOn() throws {
        let it = try open()
        defer { it.document.close() }
        let menu = try #require(MainMenu.make().items.first { $0.title == "Play" }?.submenu)
        func item(_ title: String) throws -> NSMenuItem {
            let item = try #require(menu.items.first { $0.title == title })
            #expect(it.score.validateMenuItem(item))
            return item
        }
        for (title, key, modifiers) in [
            ("Loop", "l", NSEvent.ModifierFlags.command), ("Metronome", "m", .option),
            ("Count-in", "c", .option), ("Practice Controls", "", []),
        ] {
            let found = try item(title)
            #expect(found.keyEquivalent == key && found.state == .off)
            if !key.isEmpty { #expect(found.keyEquivalentModifierMask == modifiers) }
            _ = NSApp.sendAction(try #require(found.action), to: it.score, from: found)
            #expect(try item(title).state == .on, "\(title)")
        }
        #expect(try item("Slower").keyEquivalent == "[" && item("Faster").keyEquivalent == "]")
        #expect(try item("Normal Tempo").keyEquivalent == "0")
    }
}
