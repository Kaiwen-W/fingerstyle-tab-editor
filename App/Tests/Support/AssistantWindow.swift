import AppKit
import TabKit
import Testing

@testable import TabEditor

/// A copy of a real song in its window with Ask open, answered from saved answers: never online,
/// and with settings and a pretend key of its own.
@MainActor
struct AssistantWindow {
    static let ring = #"{"op": "ring_on", "from_bar": 2, "to_bar": 6}"#
    static let thumps =
        #"{"op": "add_mark", "from_bar": 1, "to_bar": 83, "beats": [2, 4], "mark": "thump"}"#

    let saved: SavedAnswers
    let document: TabDocument
    let controller: DocumentWindowController
    let window: NSWindow
    let player = FakePlayer()
    private let suiteName = "TabEditorTests-\(UUID().uuidString)"

    var score: ScoreViewController { controller.score }
    var ask: AskPanelViewController { controller.sidePanel.ask }
    var session: AssistantSession { ask.session }
    var comparison: ComparisonView { score.comparison }
    var status: String { score.statusBar.stringValue }

    init(_ answers: [SavedAnswers.Saved], song: URL = TestFiles.softSpot) throws {
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let setting = AssistantSetting(defaults: defaults, keys: MemoryKeyStore())
        try setting.saveKey("pretend")
        setting.setModels([AssistantModel(id: "gpt-6.2-sol")], for: .openAI)
        setting.provider = .openAI
        let saved = SavedAnswers(answers)
        self.saved = saved
        // Only read; nothing here saves it.
        document = try TabDocument(contentsOf: song, ofType: TabDocument.typeIdentifier)
        document.assistant = AssistantSession(setting: setting, connect: { _ in saved })
        document.makeWindowControllers()
        controller = try #require(document.windowControllers.first as? DocumentWindowController)
        window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        controller.score.playback.player = player
        controller.showAsk(nil)
        window.layoutIfNeeded()
    }

    func tidy() {
        document.updateChangeCount(.changeCleared)
        controller.close()
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func press(_ names: String) {
        KeyReplay.press(
            names.split(separator: " ").compactMap { KeyStroke(name: String($0)) }, in: window)
    }

    /// Types the question and presses Return, without waiting for the answer.
    func send(_ question: String) {
        ask.focus()
        ask.questionBox.insertText(question, replacementRange: ask.questionBox.selectedRange())
        ask.questionBox.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }

    func ask(_ question: String) async {
        send(question)
        await session.asking?.value
        window.layoutIfNeeded()
    }

    /// Until this is so.
    func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(condition())
        window.layoutIfNeeded()
    }

    /// Until this many requests have gone out.
    func waitUntilSent(_ count: Int) async throws {
        for _ in 0..<1000 where await saved.sent.count < count {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(await saved.sent.count >= count)
    }

    func isShown(_ view: NSView) -> Bool {
        view.window != nil && !view.isHiddenOrHasHiddenAncestor
    }
}
