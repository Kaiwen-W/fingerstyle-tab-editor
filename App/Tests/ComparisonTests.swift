import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// The comparison in the tab's place (S9.7, design B with 1a and 2a): the changed bars with the
/// changes marked, a Before | After switch, and the list in words.
@MainActor
@Suite struct ComparisonTests {
    private func ringing() async throws -> AssistantWindow {
        let one = try AssistantWindow([
            SavedAnswers.edits(AssistantWindow.ring), SavedAnswers.says("They ring on now."),
        ])
        await one.ask("Make the bass ring on")
        try #require(one.comparison.isOpen)
        return one
    }

    private func bars(_ comparison: ComparisonView) -> [Int] {
        comparison.layoutShown.lines.flatMap { $0.bars.map { $0.index + 1 } }
    }

    @Test func itShowsOnlyTheChangedBarsWithTheirNumbers() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let comparison = one.comparison
        #expect(one.isShown(comparison) && comparison.frame == one.score.scrollView.frame)
        #expect(comparison.side == .after && bars(comparison) == [2, 3, 4, 5, 6])
        #expect(
            comparison.summary == "Bars 2–6: 13 bass notes ring longer, by up to 2½ beats")
        // The tab alone looks the same on both sides: the marks tell.
        let (tab, marks) = (comparison.layoutShown, comparison.marksShown)
        #expect(marks.lengths.filter { $0.kind == .added }.count == 13)
        #expect(marks.key == [.rang, .rings])
        #expect(comparison.keyWords == ["Rang before", "Rings on"])
        comparison.show(.before)
        #expect(comparison.layoutShown == tab && comparison.marksShown != marks)
        #expect(comparison.marksShown.lengths.allSatisfy { $0.kind == .rang })
    }

    @Test func theListInWordsHasEveryChange() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let changes = try #require(one.comparison.edit?.proposal.changes)
        #expect(one.comparison.words.count == 13)
        #expect(Set(one.comparison.words) == Set(changes.notes.map(\.text)))
        #expect(
            one.comparison.words.first
                == "Bar 2, beat 2.5: fret 2 on the E string rings longer: dotted crotchet → minim")
    }

    @Test func theSwitchAndTheArrowsFlipIt() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let choice = one.comparison.sideSwitch
        #expect((0..<2).map { choice.label(forSegment: $0) } == ["Before", "After"])
        #expect(choice.selectedSegment == 1)
        choice.selectedSegment = 0
        choice.sendAction(choice.action, to: choice.target)
        #expect(one.comparison.side == .before)
        one.controller.focusTab()
        one.press("right")
        #expect(one.comparison.side == .after && choice.selectedSegment == 1)
        one.press("left")
        #expect(one.comparison.side == .before && choice.selectedSegment == 0)
    }

    /// The tab is behind it, so keys must not edit what can't be seen.
    @Test func keysDoNothingToTheTabBehindIt() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let (song, cursor) = (one.score.song, one.score.cursor)
        one.controller.focusTab()
        one.press(
            "5 1 2 delete w h . [ ] r c opt+l shift+g f 1 tab up down home end return esc "
                + "shift+right cmd+left opt+right cmd+[")
        #expect(one.score.song == song && one.score.cursor == cursor)
        #expect(one.score.selection == nil && one.comparison.isOpen)
        #expect(!one.score.chordField.isOpen && !one.score.lyricsBox.isOpen)
        // ⌘J still goes to the chat, and Esc comes back.
        one.press("cmd+j")
        #expect(one.window.firstResponder === one.ask.questionBox)
        // Return belongs to the question, never to Keep.
        one.press("return")
        #expect(one.comparison.isOpen && one.comparison.keepButton.keyEquivalent.isEmpty)
    }

    @Test func aWholeSongIsOneLongScroll() async throws {
        let one = try AssistantWindow(
            [SavedAnswers.edits(AssistantWindow.thumps), SavedAnswers.says("Thumps added.")],
            song: TestFiles.noPunctuation)
        defer { one.tidy() }
        await one.ask("Add thumps")
        let comparison = one.comparison
        #expect(bars(comparison) == Array(1...83) && comparison.words.count == 161)
        #expect(comparison.summary == "Bars 1–83: 161 wrist thumps added, on beats 2 and 4")
        #expect(comparison.keyWords == ["Added"])
        let scroll = comparison.scrollView
        #expect(scroll.contentView.bounds.minY == 0)
        one.controller.focusTab()
        for _ in 0..<6 { one.press("pagedown") }
        let bar = try #require(comparison.topBar)
        #expect(bar > 5)
        // Flipping stays at the same music, though the lines are not as high.
        comparison.show(.before)
        #expect(comparison.topBar == bar)
        one.press("end")
        let page = try #require(scroll.documentView).frame.height
        #expect(abs(scroll.contentView.bounds.maxY - page) < 1)
        one.press("home")
        #expect(scroll.contentView.bounds.minY == 0)
        // Never sideways.
        #expect(try #require(scroll.documentView).frame.width <= scroll.contentSize.width)
    }

    @Test func nothingTouchesAtAnyWidth() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        one.controller.barPanel.onEdit.map { _ = $0(.tempo(90)) }  // with the reason, too
        for width in [740, 800, 900, 1040, 1300, 1600] as [CGFloat] {
            for panel in [216, 340, 480] as [CGFloat] {
                one.window.setContentSize(NSSize(width: width, height: 680))
                one.controller.setPanelWidth(panel)
                one.window.layoutIfNeeded()
                let header = one.comparison.headerParts.filter { !$0.isHidden }
                #expect(header.count >= 6)
                let room = one.comparison.bounds
                for (index, part) in header.enumerated() {
                    #expect(room.contains(part.frame), "\(width) \(panel) \(part)")
                    for other in header[(index + 1)...] {
                        #expect(
                            !part.frame.insetBy(dx: 0.5, dy: 0.5).intersects(other.frame),
                            "\(width) \(panel): \(part) \(other)")
                    }
                }
                #expect(one.comparison.scrollView.frame.minY >= header.map(\.frame.maxY).max() ?? 0)
                #expect(one.comparison.layoutShown.lines.allSatisfy { !$0.bars.isEmpty })
            }
        }
    }

    /// The small key names the marks that are there; "?" beside it explains them all.
    @Test func theQuestionMarkOpensTheKeyInSettings() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let help = one.comparison.helpButton
        #expect(one.isShown(help) && help.toolTip == "What the marks mean")
        #expect(help.accessibilityLabel() == "What the marks mean")
        #expect(one.comparison.headerParts.contains(help))
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        help.performClick(nil)
        let settings = try #require(delegate.settingsWindow)
        defer { settings.close() }
        let window = try #require(settings.window)
        #expect(window.isVisible && window.title == "AI")
        #expect(settings.assistantPage.marksKey.window === window)
        // The change still waits.
        #expect(one.comparison.isOpen && one.session.waitingEdit != nil)
        // It is there on the other side, too.
        one.comparison.show(.before)
        #expect(one.isShown(help))
    }

    @Test func itFollowsTheLookOfTheTab() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let before = one.comparison.layoutShown
        one.score.zoom = 1.5
        #expect(one.comparison.layoutShown.width < before.width)
        one.score.zoom = 1
        #expect(one.comparison.layoutShown == before)
        one.score.rhythm = .onNumbers
        #expect(one.comparison.layoutShown != before)
        // Staff + Tab is still compared as tab.
        one.controller.showStaffOnce(true)
        #expect(one.comparison.layoutShown.lines.allSatisfy { $0.staff == nil })
    }

    @Test func theChatHasACardThatSaysWhatBecameOfIt() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let summary = "Bars 2–6: 13 bass notes ring longer, by up to 2½ beats"
        #expect(
            one.ask.shownTexts == [
                "Make the bass ring on", "Bar 1", "They ring on now.", summary,
                "Shown beside this chat",
            ])
        one.comparison.keepButton.performClick(nil)
        #expect(one.ask.shownTexts.suffix(2) == [summary, "Kept"])
        let other = try await ringing()
        defer { other.tidy() }
        other.comparison.discardButton.performClick(nil)
        #expect(other.ask.shownTexts.suffix(2) == [summary, "Discarded"])
    }

    /// Bars that one version doesn't have.
    @Test func addedBarsHaveNothingBefore() throws {
        let song = Song.blank()
        var editor = NoteEditor(song: song, track: 0)
        let start = TabCursor(bar: 0, tick: 0, string: 1, voice: 0, beat: nil)
        #expect(editor.insertBar(after: true, at: start).changed)
        let view = ComparisonView(frame: NSRect(x: 0, y: 0, width: 480, height: 500))
        view.open(
            AssistantSession.Edit(
                proposal: .init(
                    before: song, after: editor.song,
                    changes: SongChanges(before: song, after: editor.song, track: 0), said: ""),
                track: 0))
        #expect(bars(view) == [2] && view.emptyText == nil)
        view.show(.before)
        #expect(bars(view).isEmpty && view.emptyText == "None of these bars are in the song yet.")
    }

    // MARK: Hearing it (S9.8)

    @Test func eitherVersionCanBeHeard() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let (comparison, player) = (one.comparison, one.player)
        let proposal = try #require(comparison.edit?.proposal)
        func passage(_ song: Song) -> PlaybackPerformance {
            PlaybackPerformance(song: song, track: 0, playing: [1, 2, 3, 4, 5])
        }
        #expect(passage(proposal.before) != passage(proposal.after))
        #expect(one.isShown(comparison.playButton) && comparison.playButton.title == "Play After")
        #expect(comparison.playingText == nil && !player.isSounding)
        comparison.playButton.performClick(nil)
        #expect(player.isSounding && player.performance == passage(proposal.after))
        #expect(player.starts == [0] && player.loopLength == nil && player.countIn.isEmpty)
        #expect(comparison.playButton.title == "Stop After" && comparison.playing == .after)
        #expect(comparison.playingText == "Playing the After version")
        // The other one takes its place, from where the music is.
        player.position = 3.5
        comparison.sideSwitch.selectedSegment = 0
        _ = comparison.sideSwitch.sendAction(
            comparison.sideSwitch.action, to: comparison.sideSwitch.target)
        #expect(player.isSounding && player.performance == passage(proposal.before))
        #expect(player.starts == [0, 3.5] && comparison.playing == .before)
        #expect(comparison.playButton.title == "Stop Before")
        #expect(comparison.playingText == "Playing the Before version")
        comparison.playButton.performClick(nil)
        #expect(!player.isSounding && !player.ringsOut && comparison.playing == nil)
        #expect(comparison.playButton.title == "Play Before" && comparison.playingText == nil)
        // Flipping alone plays nothing.
        comparison.show(.after)
        #expect(!player.isSounding && comparison.playButton.title == "Play After")
        // From the start again, and at the end the strings ring out.
        comparison.playButton.performClick(nil)
        #expect(player.starts.last == 0)
        player.position = 1000
        one.score.comparisonPlayback.refresh()
        #expect(!player.isSounding && player.ringsOut && comparison.playing == nil)
        // Nothing of this is an edit, and the song's own place stays.
        #expect(one.score.song == proposal.before && !one.document.isDocumentEdited)
        #expect(one.score.cursor.bar == 0)
    }

    /// Space and the play bar belong to what is seen, not to the tab behind it.
    @Test func spacePlaysTheVersionThatIsShown() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        one.controller.focusTab()
        one.press("space")
        #expect(one.player.isSounding && one.comparison.playing == .after)
        #expect(!one.score.playback.isPlaying && one.score.playBar.isPlaying)
        one.press("left")
        #expect(one.comparison.playing == .before)
        one.press("space")
        #expect(!one.player.isSounding && !one.score.playBar.isPlaying)
        one.score.playBar.playButton.performClick(nil)
        #expect(one.comparison.playing == .before)
        one.comparison.discardButton.performClick(nil)
        // Then they are the song's again.
        one.press("space")
        #expect(one.score.playback.isPlaying && one.comparison.playing == nil)
        one.press("space")
    }

    /// Music that was on when the comparison opened is the song's; one stops the other.
    @Test func theSongAndTheComparisonNeverPlayTogether() async throws {
        let call = SavedAnswers.edits(AssistantWindow.ring)
        let one = try AssistantWindow([call, SavedAnswers.says("They ring on now.").held])
        defer { one.tidy() }
        one.send("Make the bass ring on")
        try await one.wait { one.session.isPreparing }
        one.controller.focusTab()
        one.press("space")
        #expect(one.score.playback.isPlaying)
        await one.saved.release()
        await one.session.asking?.value
        #expect(one.comparison.isOpen && one.score.playback.isPlaying)
        one.comparison.playButton.performClick(nil)
        #expect(!one.score.playback.isPlaying && one.comparison.playing == .after)
        #expect(one.player.isSounding && one.score.playBar.isPlaying)
        // Another window takes the guitar.
        one.player.interrupt?()
        #expect(one.comparison.playing == nil && !one.score.playBar.isPlaying)
    }

    @Test func itIsHeardAtThePractiseTempo() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        one.score.playback.set(speed: 0.5)
        one.comparison.playButton.performClick(nil)
        #expect(one.player.speed == 0.5)
        one.score.playback.set(speed: 0.75)
        #expect(one.player.speed == 0.75 && one.comparison.playing == .after)
        one.score.playback.set(speed: 1)
    }

    @Test func whatEndsTheComparisonEndsTheMusic() async throws {
        for end in ["keep", "discard", "new chat", "window"] {
            let one = try await ringing()
            defer { one.tidy() }
            one.comparison.playButton.performClick(nil)
            #expect(one.player.isSounding)
            switch end {
            case "keep": one.comparison.keepButton.performClick(nil)
            case "discard": one.comparison.discardButton.performClick(nil)
            case "new chat": one.ask.newChatButton.performClick(nil)
            default: one.controller.close()
            }
            #expect(!one.player.isSounding && one.comparison.playing == nil, "\(end)")
        }
    }

    @Test func aGuitarThatCanNotPlaySaysWhy() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        one.player.failure = .device
        one.comparison.playButton.performClick(nil)
        #expect(one.comparison.playing == nil && one.status.hasPrefix("Can't play:"))
    }

    /// Bars that are far apart are heard one after the other; a side without any can't be played.
    @Test func onlyTheChangedBarsAreHeard() async throws {
        let thump = { (bar: Int) in
            #"{"op": "add_mark", "from_bar": \#(bar), "beats": [2], "mark": "thump"}"#
        }
        let one = try AssistantWindow([
            SavedAnswers.edits(thump(3), thump(40)), SavedAnswers.says("Two thumps."),
        ])
        defer { one.tidy() }
        await one.ask("Two thumps")
        one.comparison.playButton.performClick(nil)
        #expect(one.player.performance?.events.order == [2, 39])
        #expect(one.player.performance?.hits.count == 2)

        let song = Song.blank()
        var editor = NoteEditor(song: song, track: 0)
        let start = TabCursor(bar: 0, tick: 0, string: 1, voice: 0, beat: nil)
        #expect(editor.insertBar(after: true, at: start).changed)
        let view = ComparisonView(frame: NSRect(x: 0, y: 0, width: 480, height: 500))
        view.open(
            AssistantSession.Edit(
                proposal: .init(
                    before: song, after: editor.song,
                    changes: SongChanges(before: song, after: editor.song, track: 0), said: ""),
                track: 0))
        #expect(view.playButton.isEnabled)
        view.show(.before)
        #expect(!view.playButton.isEnabled)
    }

    // MARK: Looking again (S9.8)

    @Test func anEditCanBeSeenAgainButNotKeptAgain() async throws {
        for (button, outcome) in [
            ("Keep", "You kept this change."), ("Discard", "You discarded this change."),
        ] {
            let one = try await ringing()
            defer { one.tidy() }
            let comparison = one.comparison
            let edit = try #require(comparison.edit)
            #expect(one.ask.lookButtons.isEmpty)
            (button == "Keep" ? comparison.keepButton : comparison.discardButton).performClick(nil)
            one.window.layoutIfNeeded()
            let look = try #require(one.ask.lookButtons.first)
            #expect(one.ask.lookButtons.count == 1 && look.title == "Look again")
            #expect(one.isShown(look) && look.superview?.bounds.contains(look.frame) == true)
            // Also when the song has moved on.
            #expect(one.controller.barPanel.onEdit?(.tempo(90)) == true)
            let song = one.score.song
            look.performClick(nil)
            #expect(comparison.isOpen && comparison.edit?.proposal == edit.proposal)
            #expect(comparison.summary == edit.summary && bars(comparison) == [2, 3, 4, 5, 6])
            #expect(comparison.reason == outcome)
            #expect(!one.isShown(comparison.keepButton) && !one.isShown(comparison.discardButton))
            #expect(one.isShown(comparison.closeButton) && comparison.closeButton.isEnabled)
            #expect(one.ask.lookButtons.isEmpty)
            comparison.onKeep?()  // whatever way they are reached
            comparison.onDiscard?()
            #expect(one.score.song == song && comparison.isOpen)
            comparison.playButton.performClick(nil)
            #expect(one.player.performance?.events.order == [1, 2, 3, 4, 5])
            comparison.closeButton.performClick(nil)
            #expect(!comparison.isOpen && !one.player.isSounding && one.score.song == song)
            #expect(one.ask.lookButtons.count == 1)
            // Esc closes it, too.
            one.ask.lookButtons.first?.performClick(nil)
            #expect(comparison.isOpen)
            one.controller.focusTab()
            one.press("esc")
            #expect(!comparison.isOpen)
        }
    }

    /// An older edit can be looked at while the newest waits.
    @Test func lookingBackLeavesTheWaitingEditWaiting() async throws {
        let one = try AssistantWindow([
            SavedAnswers.edits(AssistantWindow.ring), SavedAnswers.says("They ring on now."),
            SavedAnswers.edits(
                #"{"op": "add_mark", "from_bar": 2, "beats": [2], "mark": "thump"}"#),
            SavedAnswers.says("Added a thump too."),
            SavedAnswers.says("Because of the bass."),
        ])
        defer { one.tidy() }
        await one.ask("Make the bass ring on")
        await one.ask("And a thump in bar 2")
        let waiting = try #require(one.comparison.edit)
        #expect(one.ask.lookButtons.count == 1)
        one.ask.lookButtons.first?.performClick(nil)
        #expect(one.comparison.edit?.outcome == .replaced)
        #expect(one.comparison.reason == "Your next message changed this further.")
        #expect(one.ask.shownTexts.contains("Waits for Keep or Discard"))
        #expect(one.session.waitingEdit == waiting && one.ask.lookButtons.count == 1)
        one.comparison.closeButton.performClick(nil)
        #expect(one.comparison.edit == waiting && one.comparison.keepButton.isEnabled)
        #expect(one.isShown(one.comparison.keepButton))
        // From the chat as well.
        one.ask.lookButtons.first?.performClick(nil)
        one.ask.lookButtons.last?.performClick(nil)
        #expect(one.comparison.edit == waiting)
        // A question doesn't close it, and it can still be kept after it.
        await one.ask("Why?")
        #expect(one.comparison.edit == waiting && one.comparison.keepButton.isEnabled)
        one.comparison.keepButton.performClick(nil)
        #expect(one.score.song == waiting.proposal.after && one.ask.lookButtons.count == 2)
    }

    /// The newest edit is always shown when it comes, and the AI is told what became of the last.
    @Test func aNewEditTakesThePlaceOfOneThatWasLookedAt() async throws {
        let one = try AssistantWindow([
            SavedAnswers.edits(AssistantWindow.ring), SavedAnswers.says("They ring on now."),
            SavedAnswers.edits(
                #"{"op": "add_mark", "from_bar": 2, "beats": [2], "mark": "thump"}"#),
            SavedAnswers.says("Added a thump."),
        ])
        defer { one.tidy() }
        await one.ask("Make the bass ring on")
        one.comparison.keepButton.performClick(nil)
        let kept = one.score.song
        one.ask.lookButtons.first?.performClick(nil)
        #expect(one.comparison.edit?.outcome == .kept)
        await one.ask("And a thump in bar 2")
        #expect(await one.saved.sent[2].contains("The player kept your change"))
        #expect(one.comparison.edit?.outcome == .waiting)
        #expect(one.comparison.edit?.proposal.before == kept)
        one.ask.newChatButton.performClick(nil)
        #expect(!one.comparison.isOpen && one.ask.lookButtons.isEmpty)
    }

    /// The first and last row of a button's words, in points from its top.
    private func wordRows(_ button: NSButton) throws -> ClosedRange<CGFloat> {
        let image = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
        button.cacheDisplay(in: button.bounds, to: image)
        let scale = CGFloat(image.pixelsHigh) / button.bounds.height
        // Its right half, clear of the symbol and of the round corners.
        let columns = image.pixelsWide / 2..<image.pixelsWide - Int(10 * scale)
        let rows = (Int(4 * scale)..<image.pixelsHigh - Int(4 * scale)).filter { row in
            columns.contains { (image.colorAt(x: $0, y: row)?.alphaComponent ?? 0) > 0.5 }
        }
        let first = try #require(rows.first)
        let last = try #require(rows.last)
        return CGFloat(first) / scale...CGFloat(last) / scale
    }

    @Test func thePlayButtonsWordsAreLevelWithTheOthers() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        let play = one.comparison.playButton
        let plain = NSButton(title: play.title, target: nil, action: nil)
        plain.frame = play.frame
        one.comparison.addSubview(plain)
        let (words, level) = (try wordRows(play), try wordRows(plain))
        #expect(abs(words.lowerBound - level.lowerBound) <= 0.5, "\(words) \(level)")
        #expect(abs(words.upperBound - level.upperBound) <= 0.5, "\(words) \(level)")
        // Pressing it moves nothing.
        one.window.layoutIfNeeded()
        let frame = play.frame
        play.performClick(nil)
        one.window.layoutIfNeeded()
        #expect(play.title == "Stop After" && play.frame == frame, "\(play.frame) \(frame)")
    }

    @Test func nothingTouchesWhileItPlaysOrIsLookedAtAgain() async throws {
        let one = try await ringing()
        defer { one.tidy() }
        for isClosed in [false, true] {
            if isClosed {
                one.comparison.discardButton.performClick(nil)
                one.ask.lookButtons.first?.performClick(nil)
            }
            one.comparison.playButton.performClick(nil)
            #expect(one.comparison.playing == .after)
            for width in [740, 900, 1040, 1600] as [CGFloat] {
                for panel in [216, 340, 480] as [CGFloat] {
                    one.window.setContentSize(NSSize(width: width, height: 680))
                    one.controller.setPanelWidth(panel)
                    one.window.layoutIfNeeded()
                    let header = one.comparison.headerParts.filter { !$0.isHidden }
                    #expect(header.contains(one.comparison.playButton))
                    #expect(header.contains(one.comparison.closeButton) == isClosed)
                    for (index, part) in header.enumerated() {
                        #expect(
                            one.comparison.bounds.contains(part.frame), "\(width) \(panel) \(part)")
                        for other in header[(index + 1)...] {
                            #expect(
                                !part.frame.insetBy(dx: 0.5, dy: 0.5).intersects(other.frame),
                                "\(width) \(panel): \(part) \(other)")
                        }
                    }
                    #expect(
                        one.comparison.scrollView.frame.minY
                            >= header.map(\.frame.maxY).max() ?? 0)
                    for button in one.ask.lookButtons {
                        #expect(button.superview?.bounds.contains(button.frame) == true)
                    }
                }
            }
        }
    }
}
