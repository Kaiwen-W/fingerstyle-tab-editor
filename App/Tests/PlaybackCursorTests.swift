import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// Stands in for the guitar: the tests say where the music is.
@MainActor
final class FakePlayer: SoundPlaying {
    var position = 0.0
    private(set) var starts: [Double] = []
    private(set) var isSounding = false
    private(set) var ringsOut = false
    var failure: GuitarPlayer.Failure?
    private(set) var interrupt: (() -> Void)?
    var speed = 1.0
    var isMetronomeOn = false
    private(set) var performance: PlaybackPerformance?
    private(set) var loopLength: Double?
    private(set) var clicks: [PlaybackEvents.Click] = []
    private(set) var countIn: [PlaybackEvents.Click] = []
    private(set) var shifts: [Double] = []

    func play(
        _ music: PlayedMusic, from seconds: Double, countIn: [PlaybackEvents.Click],
        for owner: AnyObject, onInterruption: @escaping () -> Void
    ) throws(GuitarPlayer.Failure) {
        if let failure { throw failure }
        take(music)
        self.countIn = countIn
        starts.append(seconds)
        position = countIn.first?.start ?? seconds
        isSounding = true
        interrupt = onInterruption
    }

    func carryOn(with music: PlayedMusic, shiftedBy shift: Double) {
        take(music)
        shifts.append(shift)
        position += shift
    }

    private func take(_ music: PlayedMusic) {
        (performance, loopLength, clicks) = (music.performance, music.loopLength, music.clicks)
    }

    func stop(ringingOut: Bool) {
        isSounding = false
        ringsOut = ringingOut
    }
}

/// Playing the tab: the play bar, the keys, and the cursor and page that follow the music
/// (S5.4: B, 1c 2a 3a).
@MainActor
@Suite struct PlaybackCursorTests {
    @MainActor struct Window {
        var document: TabDocument
        var controller: DocumentWindowController
        var window: NSWindow
        var player: FakePlayer
        var score: ScoreViewController { controller.score }
        var playback: PlaybackController { controller.score.playback }
        var bar: PlayBarView { controller.score.playBar }
        var status: String { controller.score.statusBar.stringValue }

        func press(_ names: String) {
            KeyReplay.press(
                names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
        }

        /// The music gets to here, and the screen is drawn.
        func reach(_ seconds: Double) {
            player.position = seconds
            playback.refresh()
        }

        /// When a place is played, the first time.
        func time(bar: Int, tick: Int = 0, pass: Int = 0) throws -> Double {
            try #require(playback.events.seconds(ofBar: bar, tick: tick, near: pass))
        }

        /// The place, without the string and the voice.
        var place: [Int] { [score.cursor.bar, score.cursor.tick] }

        /// How far down the line holding a bar is from the top of the page's visible part.
        func distanceFromTop(ofBar bar: Int) throws -> CGFloat {
            try #require(score.scoreView.lineTop(ofBar: bar))
                - score.scrollView.documentVisibleRect.minY
        }

        func scrollByHand(to y: CGFloat) {
            score.scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
            NotificationCenter.default.post(
                name: NSScrollView.didLiveScrollNotification, object: score.scrollView)
        }

        func click(bar: Int, tick: Int, string: Int = 1) throws {
            let view = score.scoreView
            let layout = view.layout
            let line = layout.lines[try #require(layout.lineIndex(ofBar: bar))]
            let x = try #require(line.bars.first { $0.index == bar }).x(atTick: tick)
            let point = CGPoint(
                x: view.tabOrigin.x + x * view.zoom,
                y: view.tabOrigin.y + line.stringYs[string - 1] * view.zoom)
            view.mouseDown(
                with: try #require(
                    NSEvent.mouseEvent(
                        with: .leftMouseDown, location: view.convert(point, to: nil),
                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            view.mouseUp(with: NSEvent())
        }
    }

    func open(_ url: URL = TestFiles.softSpot) throws -> Window {
        let document = try TabDocument(contentsOf: url, ofType: TabDocument.typeIdentifier)
        document.makeWindowControllers()
        let controller = try #require(document.windowControllers.first as? DocumentWindowController)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        let player = FakePlayer()
        controller.score.playback.player = player
        controller.score.playback.stepsFromBeatToBeat = false
        return Window(document: document, controller: controller, window: window, player: player)
    }

    /// Six bars, played 1 2 3 2 4 5 6 2 4.
    private func openRepeats() throws -> Window {
        try open(TestFiles.url("Fixtures/generated/structure.gp5"))
    }

    // MARK: Playing and pausing

    @Test func spacePlaysFromTheCursor() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right right")
        let place = it.place
        let start = try it.time(bar: place[0], tick: place[1])
        #expect(start > 1)
        it.press("space")
        #expect(it.playback.isPlaying && it.player.isSounding)
        #expect(it.player.starts == [start])
        #expect(it.status == "Playing")
        #expect(it.score.scoreView.cursor == nil)
        #expect(it.score.scoreView.playing?.bar == place[0])
    }

    @Test func theCursorAndTheLineFollowTheMusic() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("down down space")
        // Half-way between two beats: the cursor is on the first, the line in between.
        let bar = try #require(it.score.scoreView.layout.lines[0].bars.first { $0.index == 2 })
        let (from, to) = (bar.moments[1], bar.moments[2])
        it.reach(
            (try it.time(bar: 2, tick: from.tick) + it.time(bar: 2, tick: to.tick)) / 2)
        #expect(it.place == [2, from.tick])
        #expect(it.score.cursor.string == 3 && it.score.cursor.voice == 0)
        let playing = try #require(it.score.scoreView.playing)
        #expect(playing.bar == 2 && abs(playing.x - (from.x + to.x) / 2) < 0.01)
        #expect(it.bar.barLabel.stringValue == "Bar 3 of 89")
    }

    @Test func soundingFretsAreMarked() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        for seconds in [0.1, 3.0, 9.7] {
            it.reach(seconds)
            let expected = PlaybackPerformance(song: it.score.song, track: 0).sounds
                .filter { !$0.isGrace && $0.start <= seconds && seconds < $0.stop }
                .map { [$0.bar, $0.tick, $0.string] }
            let playing = try #require(it.score.scoreView.playing)
            #expect(!expected.isEmpty)
            #expect(Set(playing.sounding.map { [$0.bar, $0.tick, $0.string] }) == Set(expected))
        }
        it.press("space")
        #expect(it.score.scoreView.playing == nil)
    }

    @Test func pausingLeavesTheCursorWhereTheMusicStopped() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.reach(try it.time(bar: 1, tick: 960) + 0.05)
        it.press("space")
        #expect(!it.playback.isPlaying && !it.player.isSounding && !it.player.ringsOut)
        #expect(it.place == [1, 960] && it.score.scoreView.cursor == it.score.cursor)
        #expect(it.status.hasPrefix("Bar 2 of 89"))
        it.press("space")
        #expect(try it.player.starts.last == it.time(bar: 1, tick: 960))
    }

    @Test func shiftSpaceGoesBackToWherePlayWasPressed() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("opt+right down space")
        let start = it.score.cursor
        it.reach(try it.time(bar: 9) + 0.05)
        #expect(it.score.cursor.bar == 9)
        it.press("shift+space")
        #expect(!it.playback.isPlaying && it.score.cursor == start)
        let line = try #require(it.score.scoreView.cursorLineFrame())
        #expect(it.score.scrollView.documentVisibleRect.contains(line))
        // While nothing plays it plays, like Space.
        it.press("shift+space")
        #expect(it.playback.isPlaying)
    }

    @Test func holdingSpaceDoesNotFlicker() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: it.window.windowNumber, context: nil, characters: " ",
                charactersIgnoringModifiers: " ", isARepeat: true, keyCode: 49))
        it.window.sendEvent(event)
        #expect(it.playback.isPlaying)
    }

    @Test func atTheEndTheCursorStaysOnTheLastBeat() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("cmd+down")
        let last = it.place
        it.press("space")
        it.reach(it.playback.length + 0.01)
        #expect(!it.playback.isPlaying && it.player.ringsOut && it.place == last)
        #expect(it.score.scoreView.playing == nil)
        // Space then starts again from the top.
        it.press("space")
        #expect(it.player.starts.last == 0 && it.playback.isPlaying)
        it.reach(0.01)
        #expect(it.place == [0, 0])
    }

    // MARK: Repeats

    @Test func repeatsAreFollowed() throws {
        let it = try openRepeats()
        defer { it.document.close() }
        #expect(it.playback.events.order == [0, 1, 2, 1, 3, 4, 5, 1, 3])
        it.press("space")
        for (index, bar) in it.playback.events.order.enumerated() {
            it.reach(try it.time(bar: bar, pass: index) + 0.01)
            #expect(it.place == [bar, 0])
        }
        // Paused the third time bar 2 is played, it goes on from there.
        it.reach(try it.time(bar: 1, pass: 7) + 0.01)
        it.press("space space")
        #expect(try it.player.starts.last == it.time(bar: 1, pass: 7))
    }

    @Test func backToStartIsTheFirstTime() throws {
        let it = try openRepeats()
        defer { it.document.close() }
        it.press("space")
        it.reach(try it.time(bar: 1, pass: 7) + 0.01)
        it.bar.startButton.performClick(nil)
        #expect(it.playback.isPlaying && it.player.starts.last == 0)
        it.press("space")
        it.bar.startButton.performClick(nil)
        #expect(!it.playback.isPlaying && it.place == [0, 0])
        #expect(it.bar.timeLabel.stringValue.hasPrefix("0:00 / "))
    }

    // MARK: Moving while playing

    @Test func aClickedBeatIsPlayedNext() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.reach(0.5)
        try it.click(bar: 3, tick: 0)
        #expect(try it.playback.isPlaying && it.player.starts.last == it.time(bar: 3))
        #expect(it.place == [3, 0])
        it.press("right")
        #expect(it.player.starts.count == 3)
        // ⇧Space goes back to there.
        let moved = it.place
        it.reach(try it.time(bar: 6))
        it.press("shift+space")
        #expect(it.place == moved)
    }

    @Test func goToPlaysOnFromThere() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space cmd+f 2 5 return")
        #expect(try it.playback.isPlaying && it.player.starts.last == it.time(bar: 24))
        #expect(it.playback.isFollowing && it.place == [24, 0])
        // A word of the song too.
        let words = try open(TestFiles.url("Fixtures/generated/lyrics-thump.gp5"))
        defer { words.document.close() }
        let word = try #require(words.score.song.lyricWords(track: 0).last?.note)
        words.press("space")
        words.score.go(to: word)
        #expect(
            try words.playback.isPlaying
                && words.player.starts.last == words.time(bar: word.bar, tick: word.tick))
    }

    @Test func anotherStringOrVoiceLetsItPlayOn() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.reach(try it.time(bar: 1, tick: 480) + 0.05)
        it.press("down tab opt+up")
        #expect(it.playback.isPlaying && it.player.starts.count == 1)
        #expect(it.score.cursor.string == 2)
        it.reach(try it.time(bar: 2) + 0.05)
        #expect(it.score.cursor.string == 2 && it.score.cursor.voice == 0)
    }

    // MARK: Editing

    @Test func editingPausesFirst() throws {
        let it = try open()
        defer { it.document.close() }
        for keys in ["5", "h", "r", "cmd+z", "shift+right", "cmd+b", "cmd+x", "delete"] {
            it.press("space")
            #expect(it.playback.isPlaying, "\(keys)")
            it.reach(try it.time(bar: 1) + 0.05)
            it.press(keys)
            #expect(!it.playback.isPlaying && !it.player.isSounding, "\(keys)")
            it.press("esc cmd+up")
        }
    }

    @Test func aFretGoesOnTheBeatBeingPlayed() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.reach(try it.time(bar: 1) + 0.05)
        it.press("1 2")
        #expect(it.place == [1, 0])
        #expect(it.status.contains(" · Fret 12"))
        // The next time, the new note is played.
        it.press("space")
        #expect(it.playback.performance.sounds.contains { $0.bar == 1 && $0.fret == 12 })
    }

    @Test func boxesPauseToo() throws {
        let it = try open()
        defer { it.document.close() }
        for keys in ["c", "opt+l", "shift+g", "f", "cmd+t", "opt+b"] {
            it.press("space")
            #expect(it.playback.isPlaying, "\(keys)")
            it.press(keys)
            #expect(!it.playback.isPlaying, "\(keys)")
            it.press("esc")
        }
    }

    @Test func spaceInATextBoxIsASpace() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("cmd+f a space b")
        #expect(it.score.goTo.field.currentEditor()?.string == "a b")
        #expect(it.player.starts.isEmpty)
    }

    // MARK: The page

    @Test func aNewLineGoesToTheTop() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        #expect(it.score.scrollView.documentVisibleRect.minY == 0)
        let second = it.score.scoreView.layout.lines[1].bars[0].index
        it.reach(try it.time(bar: second) + 0.01)
        #expect(try abs(it.distanceFromTop(ofBar: second) - 8) < 1)
        // The page then holds still until the next line.
        let top = it.score.scrollView.documentVisibleRect.minY
        it.reach(try it.time(bar: second + 1))
        #expect(it.score.scrollView.documentVisibleRect.minY == top)
    }

    @Test func scrollingByHandStopsFollowing() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.scrollByHand(to: 900)
        #expect(it.status == "Playing · not following (click a beat to follow again)")
        it.reach(try it.time(bar: 9) + 0.01)
        #expect(it.score.scrollView.documentVisibleRect.minY == 900 && it.place == [9, 0])
        try it.click(bar: 20, tick: 0)
        #expect(it.status == "Playing")
        #expect(try abs(it.distanceFromTop(ofBar: 20) - 8) < 1)
        // Page Down and the sidebar's sections are scrolling by hand too.
        for scroll in [{ it.press("pagedown") }, { it.score.jump(toBar: 40) }] {
            scroll()
            #expect(!it.playback.isFollowing)
            it.press("space space")
            #expect(it.playback.isPlaying && it.playback.isFollowing)
        }
    }

    @Test func reducedMotionStepsFromBeatToBeat() throws {
        let it = try open()
        defer { it.document.close() }
        it.playback.stepsFromBeatToBeat = true
        it.press("space")
        let bar = it.score.scoreView.layout.lines[0].bars[1]
        it.reach(try it.time(bar: 1, tick: bar.moments[2].tick) + 0.08)
        #expect(it.score.scoreView.playing?.x == bar.moments[2].x)
    }

    // MARK: The play bar and the menu

    @Test func thePlayBarSaysWhereYouAre() throws {
        let it = try open()
        defer { it.document.close() }
        #expect(it.bar.barLabel.stringValue == "Bar 1 of 89")
        #expect(it.bar.timeLabel.stringValue == "0:00 / 3:22")
        #expect(it.bar.songLine.share == 0)
        #expect(it.bar.songLine.sections.count == 12)
        #expect(it.bar.playButton.toolTip == "Play (Space)")
        it.press("cmd+down")
        #expect(it.bar.barLabel.stringValue == "Bar 89 of 89")
        it.press("cmd+up")
        it.bar.playButton.performClick(nil)
        #expect(it.playback.isPlaying && it.bar.playButton.toolTip == "Pause (Space)")
        it.reach(it.playback.length / 2)
        #expect(it.bar.timeLabel.stringValue == "1:41 / 3:22")
        #expect(abs((it.bar.songLine.share ?? 0) - 0.5) < 0.001)
        // The tab keeps the keyboard.
        #expect(it.window.firstResponder === it.score.scoreView)
        it.bar.playButton.performClick(nil)
        #expect(!it.playback.isPlaying)
    }

    @Test func theSongLineMovesThere() throws {
        let it = try openRepeats()
        defer { it.document.close() }
        // In the last time bar 2 is played.
        let there = (try it.time(bar: 1, pass: 7) + 0.1) / it.playback.length
        it.bar.songLine.onMove?(there)
        #expect(it.place == [1, 0] && !it.playback.isPlaying)
        it.press("space")
        #expect(it.player.starts == [try it.time(bar: 1, pass: 7)])
        it.bar.songLine.onMove?(0)
        #expect(it.place == [0, 0] && it.player.starts.last == 0)
    }

    @Test func aNarrowBarDropsTheLineAndThenTheTime() throws {
        let bar = PlayBarView(frame: NSRect(x: 0, y: 0, width: 800, height: PlayBarView.height))
        bar.show(bar: 3, of: 89, time: "0:05", length: "3:22", share: 0.1)
        bar.layoutSubtreeIfNeeded()
        #expect(!bar.songLine.isHidden && !bar.timeLabel.isHidden)
        #expect(bar.songLine.frame.width > 400)
        bar.frame.size.width = 270
        bar.layoutSubtreeIfNeeded()
        #expect(bar.songLine.isHidden && !bar.timeLabel.isHidden)
        #expect(bar.timeLabel.frame.maxX <= 270)
        bar.frame.size.width = 200
        bar.layoutSubtreeIfNeeded()
        #expect(bar.songLine.isHidden && bar.timeLabel.isHidden && !bar.barLabel.isHidden)
    }

    @Test func aVeryShortWindowKeepsItsRoomForTheTab() throws {
        let it = try open()
        defer { it.document.close() }
        #expect(!it.bar.isHidden && it.bar.frame.height == PlayBarView.height)
        for (height, isHidden) in [(420.0, true), (460, false), (420, true), (800, false)] {
            it.window.setFrame(NSRect(x: 0, y: 0, width: 900, height: height), display: false)
            it.window.layoutIfNeeded()
            #expect(it.bar.isHidden == isHidden)
            #expect(it.bar.frame.height == (isHidden ? 0 : PlayBarView.height))
            #expect(it.score.scrollView.frame.minY == it.bar.frame.maxY)
        }
        it.window.setFrame(NSRect(x: 0, y: 0, width: 900, height: 420), display: false)
        it.press("space")
        #expect(it.playback.isPlaying)
    }

    @Test func thePlayMenuShowsItsKeys() throws {
        let it = try open()
        defer { it.document.close() }
        let menu = try #require(MainMenu.make().items.first { $0.title == "Play" }?.submenu)
        #expect(
            menu.items.map(\.title) == [
                "Play", "Pause and Go Back", "", "Back to Start", "", "Loop", "", "Slower",
                "Faster", "Normal Tempo", "", "Metronome", "Count-in", "", "Practice Controls",
            ])
        let (play, back) = (menu.items[0], menu.items[1])
        #expect(play.keyEquivalent == " " && play.keyEquivalentModifierMask == [])
        #expect(back.keyEquivalent == " " && back.keyEquivalentModifierMask == .shift)
        #expect(it.score.validateMenuItem(play) && play.title == "Play")
        #expect(!it.score.validateMenuItem(back))
        _ = NSApp.sendAction(try #require(play.action), to: it.score, from: play)
        #expect(it.playback.isPlaying)
        #expect(it.score.validateMenuItem(play) && play.title == "Pause")
        #expect(it.score.validateMenuItem(back))
        // Shown only, so a space can be typed.
        let space = try #require(KeyStroke(name: "space")?.event(in: it.window))
        #expect(!menu.performKeyEquivalent(with: space))
    }

    // MARK: When it can't play, or has to stop

    @Test func missingRecordingsAreExplained() throws {
        let it = try open()
        defer { it.document.close() }
        it.player.failure = .recordings("Martin-HD28/MartinGM2_040__E2_1.wav")
        it.press("space")
        #expect(!it.playback.isPlaying)
        #expect(
            it.status
                == "Can't play: the guitar recording “MartinGM2_040__E2_1.wav” is missing or damaged"
        )
        it.player.failure = .device
        it.press("space")
        #expect(it.status == "Can't play: the Mac's sound output isn't available")
    }

    @Test func aBarThatIsNeverPlayedIsExplained() throws {
        var song = try GP5.read(Array(Data(contentsOf: TestFiles.softSpot)))
        // "D.C. al Fine" in bar 2 and "Fine" in bar 1, so nothing after them is played.
        song.header.directions[SongDirection.daCapoAlFine.rawValue] = 2
        song.header.directions[SongDirection.fine.rawValue] = 1
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "x"), fileName: "x.gp5")
        defer { controller.close() }
        let window = try #require(controller.window)
        let player = FakePlayer()
        controller.score.playback.player = player
        #expect(controller.score.playback.events.order == [0, 1, 0])
        KeyReplay.press(
            [KeyStroke(.right, .option), KeyStroke(.right, .option), KeyStroke(.character(" "))],
            in: window)
        #expect(player.starts.isEmpty && controller.score.cursor.bar == 2)
        #expect(
            controller.score.statusBar.stringValue
                == "Bar 3 is never played: the repeats and jumps go past it")
    }

    @Test func anInterruptionPauses() throws {
        let it = try open()
        defer { it.document.close() }
        it.press("space")
        it.player.position = try it.time(bar: 4) + 0.05
        it.player.interrupt?()
        #expect(!it.playback.isPlaying && it.place == [4, 0])
    }

    @Test func closingTheWindowStopsTheSound() throws {
        let it = try open()
        it.press("space")
        it.document.close()
        #expect(!it.playback.isPlaying && !it.player.isSounding)
    }
}
