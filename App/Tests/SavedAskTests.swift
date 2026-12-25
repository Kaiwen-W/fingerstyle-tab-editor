import AppKit
import TabKit
import Testing

@testable import TabEditor

/// The saved chats that screenshots of Ask are made with (S9.6).
@MainActor
@Suite struct SavedAskTests {
    /// The chat a file gives, and what the panel then says.
    private func played(_ name: String) async throws -> (AssistantSession, [String], model: String)
    {
        let saved = try SavedAsk(contentsOf: TestFiles.url("Fixtures/assistant/\(name).json"))
        let song = Song.blank()
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "Untitled"), fileName: "Untitled",
            assistant: saved.session)
        controller.window?.layoutIfNeeded()
        await saved.play(in: controller)
        defer { saved.tidy() }
        #expect(controller.isAskOpen)
        let ask = controller.sidePanel.ask
        return (saved.session, ask.shownTexts, ask.modelLabel.stringValue)
    }

    @Test func everySavedChatPlays() async throws {
        var (session, texts, model) = try await played("chat")
        #expect(session.exchanges.count == 2 && session.tokens == 33_900)
        #expect(model == "GPT-6.2 Sol")
        #expect(texts.first == "What key is this in?")
        #expect(texts.last?.hasPrefix("It's in G major shapes") == true)
        (session, texts, model) = try await played("thinking")
        #expect(texts.last == "Thinking…")
        session.close()
        (session, texts, model) = try await played("offline")
        #expect(texts.last == "There's no internet connection.")
        (session, texts, model) = try await played("key-refused")
        #expect(texts.last == "OpenAI didn't accept this key. Check it in Settings.")
        (session, texts, model) = try await played("local")
        #expect(texts.contains("This song has no chord names, so this may name chords wrongly."))
        #expect(model == "qwen/qwen4-35b-a3b · on this Mac")
        (session, texts, model) = try await played("empty")
        #expect(session.isSetUp && texts.isEmpty)
        (session, texts, model) = try await played("not-set-up")
        #expect(!session.isSetUp && texts.count == 1)
    }

    /// The window after a saved chat about a real song, with an edit in it.
    private func edited(
        _ name: String, song url: URL = TestFiles.softSpot,
        _ check: (DocumentWindowController, AssistantSession) throws -> Void
    ) async throws {
        let saved = try SavedAsk(contentsOf: TestFiles.url("Fixtures/assistant/\(name).json"))
        defer { saved.tidy() }
        let song = try GP5.read(Array(Data(contentsOf: url)))
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "A song"), fileName: "A song",
            assistant: saved.session)
        controller.window?.layoutIfNeeded()
        await saved.play(in: controller)
        try check(controller, saved.session)
        saved.session.close()
    }

    @Test func aChatWithAnEditShowsIt() async throws {
        try await edited("ring-on") { controller, session in
            #expect(controller.score.comparison.isOpen)
            #expect(session.exchanges.last?.edit?.outcome == .waiting)
        }
        try await edited("thumps", song: TestFiles.noPunctuation) { controller, _ in
            #expect(controller.score.comparison.marksShown.boxes.count > 50)
        }
        try await edited("nothing-changed") { controller, session in
            #expect(!controller.score.comparison.isOpen && session.exchanges.last?.edit == nil)
            #expect(
                controller.sidePanel.ask.shownTexts.contains("Nothing in the song was changed."))
        }
    }

    @Test func itCanStopWhileTheChangeIsPrepared() async throws {
        try await edited("preparing") { controller, session in
            #expect(session.isPreparing && controller.score.isLocked)
        }
    }

    /// What is done after the last answer.
    @Test func thenItIsKeptOrTheSongChanges() async throws {
        try await edited("kept") { controller, session in
            #expect(session.exchanges.last?.edit?.outcome == .kept)
            #expect(!controller.score.comparison.isOpen)
            #expect(controller.score.song == session.exchanges.last?.edit?.proposal.after)
        }
        try await edited("looked-at-again") { controller, session in
            #expect(session.exchanges.map { $0.edit?.outcome } == [.discarded, .kept])
            #expect(controller.score.comparison.edit?.outcome == .kept)
            #expect(controller.sidePanel.ask.lookButtons.count == 1)
        }
        try await edited("changed-since") { controller, session in
            #expect(controller.score.comparison.isOpen)
            #expect(!controller.score.comparison.keepButton.isEnabled)
            #expect(session.exchanges.last?.edit?.outcome == .waiting)
        }
    }

    /// They are in git, so they never hold a key.
    @Test func noKeyIsSaved() throws {
        let folder = TestFiles.url("Fixtures/assistant")
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        #expect(files.count == 14)
        for file in files {
            #expect(!(try String(contentsOf: file, encoding: .utf8)).contains("sk-"))
        }
    }

    /// Making a picture changes none of the app's own settings.
    @Test func itsSettingsAreItsOwn() throws {
        let before = AssistantSetting.shared.provider
        let saved = try SavedAsk(contentsOf: TestFiles.url("Fixtures/assistant/chat.json"))
        defer { saved.tidy() }
        #expect(AssistantSetting.shared.provider == before && !AssistantSetting.shared.hasKey)
    }
}
