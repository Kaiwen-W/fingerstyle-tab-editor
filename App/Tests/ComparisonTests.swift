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
}
