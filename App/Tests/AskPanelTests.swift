import AppKit
import TabKit
import Testing

@testable import TabEditor

/// Asking about the song (S9.6, A). Saved answers, settings and a key of its own: never online,
/// and never the real Keychain.
@MainActor
@Suite final class AskPanelTests {
    private static let secret = "sk-proj-VerySecret123456789"

    /// Gives the saved answers in turn, the last one again and again, and keeps what was sent.
    private actor SavedAnswers: AssistantConnection {
        enum Saved: Sendable {
            case json(String, status: Int = 200)
            case failure(URLError.Code)
            /// Never answers.
            case silence
        }

        private var answers: [Saved]
        private(set) var sent: [String] = []
        private(set) var stopped = 0
        init(_ answers: [Saved]) { self.answers = answers }

        func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
            sent.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            switch answers.count > 1 ? answers.removeFirst() : answers[0] {
            case .json(let text, let status): return (Data(text.utf8), status)
            case .failure(let code): throw URLError(code)
            case .silence:
                do { try await Task.sleep(for: .seconds(600)) } catch {
                    stopped += 1
                    throw error
                }
                throw URLError(.timedOut)
            }
        }
    }

    private let suiteName = "TabEditorTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let keys = MemoryKeyStore()
    private let setting: AssistantSetting
    private var services: [AssistantService] = []

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        setting = AssistantSetting(defaults: defaults, keys: keys)
    }

    private func setUp(_ provider: AssistantProvider = .openAI) throws {
        try setting.saveKey(Self.secret)
        setting.setModels(
            ["gpt-6.2-sol", "gpt-6.3-astra"].map(AssistantModel.init(id:)), for: .openAI)
        setting.setModels([AssistantModel(id: "qwen/qwen4-35b-a3b")], for: .thisMac)
        setting.provider = provider
    }

    /// A new song with a few bars, in its window, with Ask open.
    private func open(
        _ saved: SavedAnswers = SavedAnswers([.silence]), song: Song? = nil, isAskOpen: Bool = true
    ) throws -> (DocumentWindowController, NSWindow, AskPanelViewController) {
        var song = song ?? .blank()
        var editor = NoteEditor(song: song, track: 0)
        while editor.song.measureHeaders.count < 4 {
            let start = TabCursor(bar: 0, tick: 0, string: 1, voice: 0, beat: nil)
            guard editor.insertBar(after: true, at: start).changed else { break }
        }
        song = editor.song
        let session = AssistantSession(
            setting: setting,
            connect: { [weak self] service in
                self?.services.append(service)
                return saved
            })
        let controller = DocumentWindowController(
            song: song, overview: SongOverview(song, fileName: "Untitled"), fileName: "Untitled",
            assistant: session)
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        window.makeFirstResponder(controller.score.scoreView)
        if isAskOpen { controller.showAsk(nil) }
        window.layoutIfNeeded()
        return (controller, window, controller.sidePanel.ask)
    }

    private func tidy(_ controller: DocumentWindowController) {
        controller.close()
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func press(_ names: String, in window: NSWindow) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    private func ask(_ question: String, _ ask: AskPanelViewController) async {
        type(question, ask)
        ask.questionBox.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        await ask.session.asking?.value
        ask.view.window?.layoutIfNeeded()
    }

    /// Until this many requests have left.
    private func sending(_ count: Int, _ saved: SavedAnswers) async throws {
        for _ in 0..<500 where await saved.sent.count < count {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await saved.sent.count >= count)
    }

    private func type(_ text: String, _ ask: AskPanelViewController) {
        ask.focus()
        ask.questionBox.insertText(text, replacementRange: ask.questionBox.selectedRange())
    }

    /// As the player would: all of it selected, then deleted.
    private func empty(_ ask: AskPanelViewController) {
        ask.focus()
        ask.questionBox.selectAll(nil)
        ask.questionBox.deleteBackward(nil)
    }

    private func says(_ text: String, sent: Int = 12_000, received: Int = 345)
        -> SavedAnswers.Saved
    {
        output(
            [
                "type": "message", "role": "assistant",
                "content": [["type": "output_text", "text": text]],
            ], sent, received)
    }

    private func output(_ item: [String: Any], _ sent: Int, _ received: Int) -> SavedAnswers.Saved {
        let answer: [String: Any] = [
            "status": "completed", "output": [item],
            "usage": ["input_tokens": sent, "output_tokens": received],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
        return .json(String(decoding: data, as: UTF8.self))
    }

    private func isShown(_ view: NSView) -> Bool {
        view.window != nil && !view.isHiddenOrHasHiddenAncestor
    }

    private func isInBox(_ window: NSWindow, _ ask: AskPanelViewController) -> Bool {
        window.firstResponder === ask.questionBox
    }

    // MARK: Opening it

    @Test func commandJOpensAskWithTheCursorInTheBox() throws {
        try setUp()
        let (controller, window, ask) = try open(isAskOpen: false)
        defer { tidy(controller) }
        #expect(!controller.isPanelOpen)
        press("cmd+j", in: window)
        #expect(controller.isPanelOpen && controller.sidePanel.tab == .ask)
        #expect(isShown(ask.questionBox) && isInBox(window, ask))
        #expect(abs(controller.sidePanel.view.frame.width - 340) <= 1)
        press("esc", in: window)
        #expect(window.firstResponder === controller.score.scoreView && controller.isPanelOpen)
        press("cmd+j", in: window)
        #expect(controller.isPanelOpen && isInBox(window, ask))
        // The other tabs still open where they did.
        #expect(!controller.isBarPanelOpen && !controller.isTechniquePanelOpen)
    }

    @Test func theViewMenuHasItWithAKeyNothingElseUses() throws {
        let menu = MainMenu.make()
        func all(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { [$0] + ($0.submenu.map(all) ?? []) }
        }
        let own = all(menu).filter {
            $0.keyEquivalent == "j" && $0.keyEquivalentModifierMask == .command
        }
        #expect(own.map(\.title) == ["Ask About This Song"])
        #expect(own.first?.action == #selector(DocumentWindowController.showAsk(_:)))
        let view = try #require(menu.items.first { $0.title == "View" }?.submenu)
        #expect(view.items.contains { $0 === own.first })
    }

    @Test func theFourTabsShareTheSwitch() throws {
        try setUp()
        let (controller, window, ask) = try open()
        defer { tidy(controller) }
        let choice = controller.sidePanel.tabSwitch
        #expect(
            (0..<choice.segmentCount).map { choice.label(forSegment: $0) } == [
                "Left", "Right", "Bar", "Ask",
            ])
        #expect(choice.selectedSegment == 3)
        controller.sidePanel.onTab?(.left)
        window.layoutIfNeeded()
        #expect(!isShown(ask.view) && isShown(controller.sidePanel.techniques.view))
        #expect(window.firstResponder === controller.score.scoreView)
        #expect(!isShown(ask.newChatButton))
        // Each keeps its own width.
        #expect(abs(controller.sidePanel.view.frame.width - BarPanelViewController.width) <= 1)
        controller.sidePanel.onTab?(.ask)
        window.layoutIfNeeded()
        #expect(abs(controller.sidePanel.view.frame.width - 340) <= 1)
        #expect(isShown(ask.newChatButton) && isInBox(window, ask))
        // The switch and the two buttons don't touch, however narrow it is.
        for width in [340, 280, 216] as [CGFloat] {
            controller.setPanelWidth(width)
            window.layoutIfNeeded()
            #expect(choice.frame.maxX <= ask.newChatButton.frame.minX, "\(width)")
            #expect(ask.newChatButton.frame.maxX <= controller.sidePanel.closeButton.frame.minX)
        }
    }

    @Test func tooNarrowForAskItIsASymbolThatOpensItAgain() throws {
        try setUp()
        let (controller, window, ask) = try open()
        defer { tidy(controller) }
        controller.setPanelWidth(60)
        window.layoutIfNeeded()
        #expect(!isShown(ask.questionBox) && !isShown(ask.newChatButton))
        #expect(!isInBox(window, ask))
        let symbol = try #require(
            controller.sidePanel.view.subviews.compactMap { $0 as? PanelButton }
                .first { $0.title == "Ask" })
        #expect(isShown(symbol))
        symbol.performClick(nil)
        window.layoutIfNeeded()
        #expect(isShown(ask.questionBox) && isInBox(window, ask))
        #expect(abs(controller.sidePanel.view.frame.width - 340) <= 1)
    }

    // MARK: Setting it up

    @Test func withoutAKeyOrAModelItSaysHowToSetOneUp() async throws {
        let saved = SavedAnswers([says("Hello")])
        let (controller, window, ask) = try open(saved)
        defer { tidy(controller) }
        var opened = 0
        ask.onOpenSettings = { opened += 1 }
        #expect(isShown(ask.settingsButton) && !isShown(ask.questionBox))
        #expect(ask.shownTexts == ["Ask questions about this song. First choose who answers."])
        ask.settingsButton.performClick(nil)
        #expect(opened == 1)
        setting.provider = .openAI
        #expect(!isShown(ask.questionBox))
        setting.setModels([AssistantModel(id: "gpt-6.2-sol")], for: .openAI)
        #expect(!isShown(ask.questionBox))  // still no key
        try setting.saveKey(Self.secret)
        window.layoutIfNeeded()
        #expect(isShown(ask.questionBox) && !isShown(ask.settingsButton))
        #expect(ask.modelLabel.stringValue == "GPT-6.2 Sol")
        // A server on this Mac needs no key.
        try setting.removeKey()
        #expect(!isShown(ask.questionBox))
        setting.setModels([AssistantModel(id: "qwen/qwen4-35b-a3b")], for: .thisMac)
        setting.provider = .thisMac
        #expect(isShown(ask.questionBox))
        #expect(ask.modelLabel.stringValue == "qwen/qwen4-35b-a3b · on this Mac")
        #expect(await saved.sent.isEmpty)
    }

    // MARK: Asking

    @Test func aQuestionCarriesTheBarOrTheSelection() async throws {
        try setUp()
        let saved = SavedAnswers([says("G major.")])
        let (controller, window, ask) = try open(saved)
        defer { tidy(controller) }
        #expect(ask.placeLabel.stringValue == "Bar 1")
        press("esc opt+right", in: window)
        #expect(ask.placeLabel.stringValue == "Bar 2")
        await self.ask("What key is this in?", ask)
        var sent = try #require(await saved.sent.last)
        #expect(sent.contains("What key is this in?") && sent.contains("(The cursor is in bar 2.)"))
        #expect(sent.contains("gpt-6.2-sol"))
        #expect(services == [.openAI(AssistantKey(Self.secret))])
        #expect(ask.shownTexts == ["What key is this in?", "Bar 2", "G major."])
        #expect(ask.questionBox.string.isEmpty && isInBox(window, ask))

        press("esc cmd+b shift+opt+right", in: window)
        #expect(ask.placeLabel.stringValue == "Bars 2–3")
        await self.ask("Why?", ask)
        sent = try #require(await saved.sent.last)
        #expect(sent.contains("(Selected: bars 2–3.)"))
        #expect(ask.shownTexts.suffix(3) == ["Why?", "Bars 2–3", "G major."])
    }

    @Test func nothingIsSentUntilReturn() async throws {
        try setUp()
        let saved = SavedAnswers([says("Yes.")])
        let (controller, window, ask) = try open(saved)
        defer { tidy(controller) }
        #expect(ask.exampleButtons.map(\.title) == AskPanelViewController.examples)
        #expect(ask.exampleButtons.allSatisfy { isShown($0) })
        try #require(ask.exampleButtons.count == 3)
        ask.exampleButtons[1].performClick(nil)
        #expect(ask.questionBox.string == "What key is this in?" && isInBox(window, ask))
        empty(ask)
        press("return", in: window)  // an empty box
        type("  ", ask)
        press("return", in: window)
        #expect(ask.session.exchanges.isEmpty)
        #expect(await saved.sent.isEmpty)
        empty(ask)
        type("One", ask)
        press("opt+return", in: window)
        type("two", ask)
        #expect(ask.questionBox.string == "One\ntwo")
        #expect(await saved.sent.isEmpty)
        press("return", in: window)
        await ask.session.asking?.value
        #expect(await saved.sent.count == 1)
        #expect(ask.shownTexts == ["One\ntwo", "Bar 1", "Yes."])
        #expect(ask.exampleButtons.allSatisfy { !isShown($0) })
    }

    @Test func whileItThinksTheSongCanBeEditedAndStopWorks() async throws {
        try setUp()
        let saved = SavedAnswers([.silence, says("Now it answers.")])
        let (controller, window, ask) = try open(saved)
        defer { tidy(controller) }
        #expect(!isShown(ask.stopButton))
        type("Why?", ask)
        press("return", in: window)
        try await sending(1, saved)
        #expect(ask.session.isThinking && isShown(ask.stopButton))
        #expect(ask.shownTexts == ["Why?", "Bar 1", "Thinking…"])
        // Another can be written, but not sent.
        type("And then?", ask)
        press("return", in: window)
        #expect(ask.questionBox.string == "And then?" && ask.session.exchanges.count == 1)

        let before = controller.score.song
        press("esc 5", in: window)
        #expect(controller.score.song != before && ask.session.isThinking)

        let request = ask.session.asking
        ask.stopButton.performClick(nil)
        // At once, whatever the request is still doing.
        #expect(!ask.session.isThinking && !isShown(ask.stopButton))
        #expect(ask.shownTexts == ["Why?", "Bar 1", "Stopped. Nothing was changed."])
        await request?.value
        #expect(await saved.stopped == 1)
        #expect(ask.session.exchanges.map(\.state) == [.problem(.stopped)])
        #expect(isShown(ask.tryAgainButton))
        ask.tryAgainButton.performClick(nil)
        await ask.session.asking?.value
        #expect(ask.shownTexts == ["Why?", "Bar 1", "Now it answers."])
        #expect(ask.questionBox.string == "And then?")
    }

    @Test func theTokensOfTheChatAreShown() async throws {
        try setUp()
        let saved = SavedAnswers([says("One."), says("Two.", sent: 13_000, received: 1_000)])
        let (controller, _, ask) = try open(saved)
        defer { tidy(controller) }
        #expect(ask.tokensLabel.stringValue == "0 tokens in this chat")
        await self.ask("One?", ask)
        #expect(ask.tokensLabel.stringValue == "12,345 tokens in this chat")
        await self.ask("Two?", ask)
        #expect(ask.tokensLabel.stringValue == "26,345 tokens in this chat")
        // The same chat goes on.
        #expect(await saved.sent.last?.contains("One.") == true)
    }

    @Test func aNewChatForgetsTheOldOne() async throws {
        try setUp()
        let saved = SavedAnswers([says("First answer."), .silence])
        let (controller, window, ask) = try open(saved)
        defer { tidy(controller) }
        #expect(!ask.newChatButton.isEnabled)
        await self.ask("First question", ask)
        #expect(ask.newChatButton.isEnabled)
        ask.newChatButton.performClick(nil)
        #expect(ask.shownTexts.isEmpty && !ask.newChatButton.isEnabled)
        #expect(ask.exampleButtons.allSatisfy { isShown($0) } && isInBox(window, ask))
        #expect(ask.tokensLabel.stringValue == "0 tokens in this chat")
        type("Second question", ask)
        press("return", in: window)
        try await sending(2, saved)
        #expect(await saved.sent.last?.contains("First") == false)
        // It stops a question that is on its way too.
        let request = ask.session.asking
        ask.newChatButton.performClick(nil)
        await request?.value
        #expect(await saved.stopped == 1)
        #expect(ask.session.exchanges.isEmpty && !ask.session.isThinking)
    }

    @Test func closingTheSongEndsTheChatAndTheRequest() async throws {
        try setUp()
        let saved = SavedAnswers([.silence])
        let (controller, window, ask) = try open(saved)
        defer { tidy(controller) }
        type("Why?", ask)
        press("return", in: window)
        try await sending(1, saved)
        let request = ask.session.asking
        window.close()
        await request?.value
        #expect(await saved.stopped == 1)
        #expect(ask.session.exchanges.isEmpty && !ask.session.isThinking)
    }

    // MARK: Problems

    @Test func aProblemSaysWhatToDo() async throws {
        try setUp()
        let saved = SavedAnswers([
            .failure(.notConnectedToInternet), .json("{}", status: 401), says("Better."),
        ])
        let (controller, _, ask) = try open(saved)
        defer { tidy(controller) }
        var opened = 0
        ask.onOpenSettings = { opened += 1 }
        await self.ask("Why?", ask)
        #expect(ask.shownTexts == ["Why?", "Bar 1", "There's no internet connection."])
        #expect(isShown(ask.tryAgainButton) && !isShown(ask.settingsButton))
        ask.tryAgainButton.performClick(nil)
        await ask.session.asking?.value
        #expect(ask.shownTexts.last == "OpenAI didn't accept this key. Check it in Settings.")
        #expect(isShown(ask.tryAgainButton) && isShown(ask.settingsButton))
        ask.settingsButton.performClick(nil)
        #expect(opened == 1)
        ask.tryAgainButton.performClick(nil)
        await ask.session.asking?.value
        #expect(ask.shownTexts == ["Why?", "Bar 1", "Better."])
        #expect(!isShown(ask.tryAgainButton) && !isShown(ask.settingsButton))
    }

    @Test func aKeyTheMacWontGiveIsAProblemToo() async throws {
        try setUp()
        keys.isBroken = true
        let saved = SavedAnswers([says("Hello")])
        let (controller, _, ask) = try open(saved)
        defer { tidy(controller) }
        await self.ask("Why?", ask)
        #expect(ask.session.exchanges.map(\.state) == [.problem(.keyUnreadable)])
        #expect(
            ask.shownTexts.last
                == "The Mac's Keychain didn't give Tirando the key. Try again, and choose Allow.")
        #expect(await saved.sent.isEmpty)
        keys.isBroken = false
        ask.tryAgainButton.performClick(nil)
        await ask.session.asking?.value
        #expect(ask.shownTexts.last == "Hello")
    }

    @Test func aLocalModelWarnsAboutChordNames() async throws {
        try setUp(.thisMac)
        let (controller, _, ask) = try open(SavedAnswers([says("It is in G.")]))
        defer { tidy(controller) }
        await self.ask("What key?", ask)
        #expect(services == [.thisMac(.lmStudio)])
        #expect(
            ask.shownTexts == [
                "What key?", "Bar 1",
                "This song has no chord names, so this may name chords wrongly.", "It is in G.",
            ])
    }

    /// Changes come in S9.7; until then an answer never touches the song, and says so.
    @Test func aChangeItMakesIsNotUsed() async throws {
        try setUp()
        let change = output(
            [
                "type": "function_call", "call_id": "call_1", "name": "edit_song",
                "arguments":
                    #"{"commands": [{"op": "add_mark", "from_bar": 1, "beats": [1], "mark": "thump"}]}"#,
            ], 10, 1)
        let saved = SavedAnswers([change, says("I added a thump."), says("Sorry.")])
        let (controller, _, ask) = try open(saved)
        defer { tidy(controller) }
        let before = controller.score.song
        await self.ask("Add a thump", ask)
        #expect(controller.score.song == before)
        #expect(
            ask.shownTexts == [
                "Add a thump", "Bar 1",
                "Tirando can't change songs from here yet, so this change wasn't made.",
                "I added a thump.",
            ])
        await self.ask("Did you?", ask)
        #expect(await saved.sent.last?.contains("The player discarded your change") == true)
    }

    @Test func anotherModelStartsAfreshAndSaysSo() async throws {
        try setUp()
        let saved = SavedAnswers([says("Old answer.")])
        let (controller, _, ask) = try open(saved)
        defer { tidy(controller) }
        await self.ask("One?", ask)
        // Telling the setting what it knew already changes nothing.
        setting.setModels(setting.models(for: .openAI), for: .openAI)
        await self.ask("Two?", ask)
        #expect(await saved.sent.last?.contains("One?") == true)
        #expect(ask.shownTexts.count == 6)
        setting.choose(AssistantModel(id: "gpt-6.3-astra"), for: .openAI)
        #expect(ask.modelLabel.stringValue == "GPT-6.3 Astra")
        await self.ask("Three?", ask)
        #expect(await saved.sent.last?.contains("One?") == false)
        #expect(
            ask.shownTexts.suffix(4) == [
                "Three?", "Bar 1",
                "GPT-6.3 Astra starts afresh here and hasn't seen the chat above.", "Old answer.",
            ])
        #expect(ask.tokensLabel.stringValue == "37,035 tokens in this chat")
    }

    // MARK: Typing

    @Test func typingNeverTouchesTheSong() async throws {
        try setUp()
        let (controller, window, ask) = try open(isAskOpen: false)
        defer { tidy(controller) }
        press("5 right 7", in: window)
        press("cmd+j", in: window)
        let (song, cursor) = (controller.score.song, controller.score.cursor)
        type("What is 5?", ask)
        press(
            "x 7 opt+b cmd+t cmd+k cmd+e cmd+d cmd+b cmd+return shift+cmd+t cmd+[ cmd+l cmd+f "
                + "left right cmd+left cmd+right delete",
            in: window)
        #expect(controller.score.song == song && controller.score.cursor == cursor)
        #expect(controller.score.selection == nil && !controller.score.goTo.isOpen)
        #expect(controller.sidePanel.tab == .ask && isInBox(window, ask))
        // The Edit menu's own keys: the box takes them before the menu can. Nothing is selected for
        // ⌘C and ⌘X, so the clipboard of whoever runs the tests stays as it is.
        func isTaken(_ name: String) throws -> Bool {
            let event = try #require(KeyStroke(name: name)?.event(in: window))
            return window.performKeyEquivalent(with: event)
        }
        empty(ask)
        for name in ["cmd+c", "cmd+x", "cmd+v"] { #expect(try isTaken(name), "\(name)") }
        empty(ask)
        type("Why", ask)
        for name in ["cmd+b", "cmd+a", "cmd+z", "shift+cmd+z"] {
            #expect(try isTaken(name), "\(name)")
        }
        #expect(ask.questionBox.string == "Why")
        // The next step of undoing starts with the next event.
        try await Task.sleep(for: .milliseconds(30))
        press("cmd+delete", in: window)
        #expect(ask.questionBox.string.isEmpty)
        press("cmd+z", in: window)
        #expect(ask.questionBox.string == "Why")
        #expect(controller.score.song == song)
    }

    @Test func theBoxGrowsWithTheQuestion() throws {
        try setUp()
        let (controller, window, ask) = try open()
        defer { tidy(controller) }
        func height() -> CGFloat {
            window.layoutIfNeeded()
            return ask.questionBox.enclosingScrollView?.frame.height ?? 0
        }
        let one = height()
        #expect(one > 20 && one < 34)
        type("Why does the bass walk down here, and which notes does it use on the way?", ask)
        let two = height()
        #expect(two > one + 10)
        type(String(repeating: "\nmore", count: 40), ask)
        #expect(height() < 160)
        empty(ask)
        #expect(height() == one)
    }

    // MARK: The answer's look

    @Test func answersAreShownAsPlainFormattedText() {
        let text = AskPanelViewController.formatted(
            "## The key\nIt is **G major**, *really*.\n\n- One\n* Two\n1. Three\n"
                + "See [this](https://example.com) and `G5`.")
        #expect(
            text.string
                == "The key\nIt is G major, really.\n•\tOne\n•\tTwo\n1.\tThree\nSee this and G5.")
        func font(_ words: String) -> NSFont? {
            let place = (text.string as NSString).range(of: words)
            return place.length == 0
                ? nil : text.attribute(.font, at: place.location, effectiveRange: nil) as? NSFont
        }
        func isBold(_ words: String) -> Bool {
            font(words)?.fontDescriptor.symbolicTraits.contains(.bold) == true
        }
        #expect(isBold("G major") && isBold("The key") && !isBold("really") && !isBold("One"))
        // Nothing in an answer can be clicked.
        var links = 0
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) {
            value, _, _ in if value != nil { links += 1 }
        }
        #expect(links == 0)
        // Text that only looks like marks stays as it is.
        #expect(
            AskPanelViewController.formatted("2 * 3 * 4, E5* and F#_x_").string
                == "2 * 3 * 4, E5* and F#_x_")
        #expect(AskPanelViewController.formatted("").string.isEmpty)
    }

    /// The newest is at the bottom, but a long answer is read from its question on.
    @Test func aLongAnswerIsShownFromItsQuestionOn() async throws {
        try setUp()
        let long = String(repeating: "A long line about the harmony of this song. ", count: 60)
        let (controller, window, ask) = try open(SavedAnswers([says("Short."), says(long)]))
        defer { tidy(controller) }
        let clip = ask.chatScroll.contentView
        func page() -> CGFloat {
            window.layoutIfNeeded()
            return ask.chatScroll.documentView?.frame.height ?? 0
        }
        await self.ask("One?", ask)
        #expect(page() <= clip.bounds.height && page() > 0)
        await self.ask("Two?", ask)
        #expect(page() > clip.bounds.height + 100)
        // Its question is at the top: more than the first answer is above, more below.
        let top = clip.bounds.minY
        #expect(top > 30 && top < page() - clip.bounds.height - 50)
        // It stays there when only the cursor moves.
        press("esc opt+right", in: window)
        window.layoutIfNeeded()
        #expect(ask.placeLabel.stringValue == "Bar 2" && clip.bounds.minY == top)
    }
}
