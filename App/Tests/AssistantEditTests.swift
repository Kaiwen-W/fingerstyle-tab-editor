import AppKit
import TabKit
import TabRender
import Testing

@testable import TabEditor

/// An edit by the AI (S9.7): the tab is locked while it is prepared, and nothing in the song
/// changes until Keep.
@MainActor
@Suite struct AssistantEditTests {
    private typealias Answers = SavedAnswers
    private let reason = "Locked while the AI prepares a change. Stop unlocks it."
    private let said = "I let the bass notes ring on."

    private var ringing: [Answers.Saved] {
        [Answers.edits(AssistantWindow.ring), Answers.says(said)]
    }

    // MARK: The lock

    @Test func fromTheFirstToolCallNothingChangesTheSongAndEachSaysWhy() async throws {
        let one = try AssistantWindow([Answers.edits(AssistantWindow.ring), .silence])
        defer { one.tidy() }
        one.score.clipboard = TabClipboard()  // the tests never touch the real one
        one.press("esc 5")  // something to undo
        let song = one.score.song
        #expect(song != (try GP5.read(Array(Data(contentsOf: TestFiles.softSpot)))))
        #expect(!one.score.isLocked && !one.isShown(one.score.lockNotice))
        one.send("Make the bass ring on")
        try await one.wait { one.session.isPreparing }
        #expect(one.score.isLocked && one.isShown(one.score.lockNotice))
        #expect(one.session.isThinking && !one.comparison.isOpen)

        func expectRefused(_ what: String, _ act: () -> Void) {
            one.score.clearMessage()
            act()
            #expect(one.score.song == song, "\(what)")
            #expect(one.document.song == song, "\(what)")
            #expect(one.status == reason, "\(what)")
        }
        one.controller.focusTab()
        for key in [
            "7", "delete", "cmd+z", "w", "[", "]", ".", "h", "v", "shift+g", "c", "opt+l", "r",
            "cmd+x", "f 1", "shift+w k", "cmd+[", "shift+cmd+d",
        ] {
            expectRefused(key) { one.press(key) }
        }
        let score = one.score
        expectRefused("redo") { score.redoEdit(nil) }
        expectRefused("paste") { score.paste(nil) }
        expectRefused("insert bar") { score.insertBarAfter(nil) }
        expectRefused("delete bar") { score.deleteBar(nil) }
        expectRefused("chord name") { score.editChordName(nil) }
        expectRefused("lyrics") { score.editLyrics(nil) }
        expectRefused("tuning box") { score.toggleTuningBox() }
        expectRefused("tuning") { score.tuningBox.onTuning?([64, 59, 55, 50, 45, 38]) }
        expectRefused("capo") { score.tuningBox.onCapo?(1) }
        expectRefused("grace note") { #expect(!score.addGrace(fret: 3, join: .plain)) }
        let panel = one.controller.sidePanel.techniques
        expectRefused("technique") { panel.onUse?(.hammer) }
        expectRefused("loudness") { panel.onDynamic?(.f) }
        expectRefused("hit") { panel.onHit?(.knock) }
        expectRefused("bend") { panel.onBendSize?(2) }
        let finger = try #require(Finger.all(of: .left).first)
        expectRefused("finger") { panel.onFinger?(finger) }
        for edit: BarPanelViewController.Edit in [
            .tempo(90), .sectionName("X"), .doubleBar(true), .insertBar(after: true), .deleteBar,
        ] {
            expectRefused("\(edit)") { #expect(one.controller.barPanel.onEdit?(edit) == false) }
        }
        for box in [score.chordField, score.lyricsBox, score.tuningBox, score.graceBox] as [NSView]
        {
            #expect(!one.isShown(box))
        }
        #expect(one.session.isPreparing)
    }

    /// Whatever is in the menus, now or later.
    @Test func noMenuItemChangesALockedSong() async throws {
        let one = try AssistantWindow([Answers.edits(AssistantWindow.ring), .silence])
        defer { one.tidy() }
        one.press("esc 5")
        let song = one.score.song
        one.score.clipboard = TabClipboard()
        one.send("Make the bass ring on")
        try await one.wait { one.session.isPreparing }
        func all(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { [$0] + ($0.submenu.map(all) ?? []) }
        }
        var tried = 0
        for item in all(MainMenu.make()) {
            guard let action = item.action, one.score.responds(to: action) else { continue }
            tried += 1
            one.score.perform(action, with: item)
            #expect(one.score.song == song, "\(item.title)")
        }
        #expect(tried > 60)
        #expect(one.document.song == song && one.session.isPreparing)
    }

    @Test func scrollingPlayingAndSavingStillWork() async throws {
        let one = try AssistantWindow([Answers.edits(AssistantWindow.ring), .silence])
        defer { one.tidy() }
        one.send("Make the bass ring on")
        try await one.wait { one.session.isPreparing }
        one.score.jump(toBar: 40)
        #expect(one.score.topBar == 40)
        one.controller.focusTab()
        one.press("opt+right")
        #expect(one.score.cursor.bar == 1)
        one.press("space")
        #expect(one.score.playback.isPlaying && one.player.isSounding)
        one.press("5")  // refused, so the music goes on
        #expect(one.score.playback.isPlaying)
        one.press("space")
        #expect(!one.score.playback.isPlaying)
        let bytes = try one.document.data(ofType: TabDocument.typeIdentifier)
        #expect(bytes == (try Data(contentsOf: TestFiles.softSpot)))
    }

    @Test func stopUnlocksAtOnce() async throws {
        let call = Answers.edits(AssistantWindow.ring)
        let one = try AssistantWindow([call, .silence, call, .silence])
        defer { one.tidy() }
        let song = one.score.song
        for (round, stop) in [one.ask.stopButton, one.score.lockNotice.stopButton].enumerated() {
            one.send("Make the bass ring on")
            try await one.wait { one.session.isPreparing }
            try await one.waitUntilSent(2 * round + 2)  // the one that is never answered
            one.controller.focusTab()
            one.press("5")
            #expect(one.status == reason)
            stop.performClick(nil)
            #expect(!one.score.isLocked && !one.isShown(one.score.lockNotice))
            #expect(!one.session.isPreparing && !one.session.isThinking)
            #expect(one.status != reason && one.score.song == song)
            #expect(!one.comparison.isOpen)
            await one.session.asking?.value
        }
        one.press("5")
        #expect(one.score.song != song)
    }

    @Test func aFailureUnlocksAndChangesNothing() async throws {
        let one = try AssistantWindow([
            Answers.edits(AssistantWindow.ring), .failure(.notConnectedToInternet),
        ])
        defer { one.tidy() }
        let song = one.score.song
        await one.ask("Make the bass ring on")
        #expect(one.ask.shownTexts.last == "There's no internet connection.")
        #expect(!one.score.isLocked && !one.comparison.isOpen && one.score.song == song)
    }

    @Test func aQuestionLocksNothing() async throws {
        let one = try AssistantWindow([Answers.says("In G major.").held])
        defer { one.tidy() }
        let song = one.score.song
        one.send("What key?")
        try await one.wait { one.session.isThinking }
        #expect(!one.score.isLocked)
        one.press("esc 5")
        #expect(one.score.song != song)
        await one.saved.release()
        await one.session.asking?.value
        #expect(!one.comparison.isOpen && one.session.exchanges.last?.edit == nil)
    }

    /// The song may change between the question and the first tool call.
    @Test func anEditMadeWhileItThoughtIsKeptAndTheAIIsTold() async throws {
        let call = Answers.edits(AssistantWindow.ring)
        let one = try AssistantWindow([call.held, call, Answers.says(said)])
        defer { one.tidy() }
        one.send("Make the bass ring on")
        one.press("esc 5")
        let edited = one.score.song
        await one.saved.release()
        await one.session.asking?.value
        #expect(await one.saved.sent.count == 3)
        #expect(await one.saved.sent[1].contains("the player has changed the song"))
        #expect(one.comparison.edit?.proposal.before == edited)
        one.comparison.keepButton.performClick(nil)
        one.score.undoEdit(nil)
        #expect(one.score.song == edited)
    }

    /// Words that are being written are the player's: they go in before the AI's copy is made.
    @Test func wordsBeingWrittenAreSavedFirst() async throws {
        let call = Answers.edits(AssistantWindow.ring)
        let one = try AssistantWindow([call.held, call, Answers.says(said)])
        defer { one.tidy() }
        one.send("Make the bass ring on")
        one.score.editLyrics(nil)
        let box = one.score.lyricsBox.textView
        box.insertText("Hello ", replacementRange: NSRange(location: 0, length: 0))
        await one.saved.release()
        await one.session.asking?.value
        #expect(!one.score.lyricsBox.isOpen)
        let after = try #require(one.comparison.edit?.proposal.after)
        for song in [one.score.song, after] {
            #expect(song.header.lyrics.lines.contains { $0.text == "Hello" })
        }
    }

    // MARK: Keep and Discard

    @Test func keepPutsItInAsOneStep() async throws {
        let one = try AssistantWindow(ringing)
        defer { one.tidy() }
        let song = one.score.song
        await one.ask("Make the bass ring on")
        #expect(one.comparison.isOpen && !one.score.isLocked)
        #expect(one.score.song == song && one.document.song == song)
        #expect(!one.document.isDocumentEdited)
        let after = try #require(one.comparison.edit?.proposal.after)

        one.comparison.keepButton.performClick(nil)
        #expect(one.score.song == after && one.document.song == after)
        #expect(one.document.isDocumentEdited && !one.comparison.isOpen)
        #expect(one.score.editor.undoName == "AI Edit")
        #expect(one.session.exchanges.last?.edit?.outcome == .kept)
        // It can be saved, and comes back equal.
        let bytes = try one.document.data(ofType: TabDocument.typeIdentifier)
        #expect(try GP5.read(Array(bytes)) == after)

        one.score.undoEdit(nil)
        #expect(one.score.song == song && !one.document.isDocumentEdited)
        #expect(one.score.editor.undoName == nil)
        one.score.redoEdit(nil)
        #expect(one.score.song == after)
    }

    @Test func discardLeavesTheSongEqual() async throws {
        let one = try AssistantWindow(ringing)
        defer { one.tidy() }
        let song = one.score.song
        await one.ask("Make the bass ring on")
        one.comparison.discardButton.performClick(nil)
        #expect(!one.comparison.isOpen && one.score.song == song)
        #expect(!one.document.isDocumentEdited && one.score.editor.undoName == nil)
        #expect(one.session.exchanges.last?.edit?.outcome == .discarded)
        await one.ask("Did you?")
        #expect(
            await one.saved.sent.last?.contains("The player discarded your change") == true)
    }

    @Test func keepIsOffWhenTheSongHasChangedSince() async throws {
        let one = try AssistantWindow(ringing)
        defer { one.tidy() }
        await one.ask("Make the bass ring on")
        #expect(one.comparison.keepButton.isEnabled && one.comparison.reason == nil)
        #expect(one.controller.barPanel.onEdit?(.tempo(90)) == true)
        let changed = one.score.song
        #expect(!one.comparison.keepButton.isEnabled)
        #expect(one.comparison.reason == "The song has changed since. Ask again.")
        #expect(one.comparison.discardButton.isEnabled)
        one.comparison.onKeep?()  // whatever way it is reached
        #expect(one.score.song == changed && one.comparison.isOpen)
        // Back to the song it was made for.
        one.score.undoEdit(nil)
        #expect(one.comparison.keepButton.isEnabled && one.comparison.reason == nil)
    }

    @Test func whenNothingChangedTheChatSaysSoWhateverTheAISays() async throws {
        let one = try AssistantWindow([
            Answers.edits(
                #"{"op": "remove_mark", "from_bar": 1, "to_bar": 3, "mark": "thump"}"#),
            Answers.says("Done! I removed the thumps."),
        ])
        defer { one.tidy() }
        let song = one.score.song
        await one.ask("Take out the thumps")
        #expect(one.ask.shownTexts.contains("Nothing in the song was changed."))
        #expect(!one.comparison.isOpen && !one.score.isLocked && one.score.song == song)
        #expect(one.session.exchanges.last?.edit == nil)
    }

    @Test func aNewChatAndClosingEndIt() async throws {
        let one = try AssistantWindow([
            Answers.edits(AssistantWindow.ring), Answers.says(said),
            Answers.edits(AssistantWindow.ring), .silence,
        ])
        defer { one.tidy() }
        let song = one.score.song
        await one.ask("Make the bass ring on")
        #expect(one.comparison.isOpen)
        one.ask.newChatButton.performClick(nil)
        #expect(!one.comparison.isOpen && one.score.song == song)
        one.send("Make the bass ring on")
        try await one.wait { one.session.isPreparing }
        one.ask.newChatButton.performClick(nil)
        #expect(!one.score.isLocked && one.score.song == song)
    }

    // MARK: Another try

    @Test func aReplyIsComparedWithTheOriginalAndReplacesTheEdit() async throws {
        let one = try AssistantWindow(
            ringing + [
                Answers.edits(
                    #"{"op": "add_mark", "from_bar": 2, "beats": [2], "mark": "thump"}"#),
                Answers.says("Added a thump too.").held,
            ])
        defer { one.tidy() }
        let song = one.score.song
        await one.ask("Make the bass ring on")
        let first = try #require(one.comparison.edit)
        one.send("And a thump in bar 2")
        try await one.wait { one.session.isPreparing }
        // Neither can be pressed while the edit is being changed.
        #expect(one.comparison.edit == first)
        #expect(!one.comparison.keepButton.isEnabled && !one.comparison.discardButton.isEnabled)
        #expect(one.comparison.reason == "Wait for the answer, or press Stop.")
        await one.saved.release()
        await one.session.asking?.value
        let second = try #require(one.comparison.edit)
        #expect(second != first && second.proposal.before == song)
        #expect(
            second.proposal.changes.notes.count == 13 && second.proposal.changes.beats.count == 1)
        #expect(one.session.exchanges.map { $0.edit?.outcome } == [.replaced, .waiting])
        #expect(one.comparison.keepButton.isEnabled)
        one.comparison.keepButton.performClick(nil)
        one.score.undoEdit(nil)
        #expect(one.score.song == song)
    }

    // MARK: Files

    /// Only Save writes a song (R17).
    @Test func nothingInTheAssistantWritesAFile() throws {
        let engine = TestFiles.url("Packages/TabKit/Sources/TabKit/Assistant")
        var files = try FileManager.default.contentsOfDirectory(
            at: engine, includingPropertiesForKeys: nil)
        files += [
            "AssistantSession", "AskPanelViewController", "AskExchangeView", "ComparisonView",
            "AssistantEditing", "ComparisonPlayback",
        ].map { TestFiles.url("App/Sources/\($0).swift") }
        #expect(files.count > 15)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["write(to", "FileManager", "FileHandle", "fopen", "createFile"] {
                #expect(!text.contains(word), "\(file.lastPathComponent): \(word)")
            }
        }
    }
}
