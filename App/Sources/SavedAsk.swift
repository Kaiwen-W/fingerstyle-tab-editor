import AppKit
import TabKit

/// Questions with saved answers, for screenshots of Ask (`--ask`, Fixtures/assistant). Nothing
/// goes online, and it has settings and a pretend key of its own.
///
///     {"provider": "openAI", "model": "gpt-6.2-sol",
///      "asks": [{"question": "…", "body": {…as the service answers…}, "status": 200},
///               {"question": "…", "offline": true}, {"question": "…", "waits": true}]}
///
/// Without a provider nothing is set up.
@MainActor
struct SavedAsk {
    struct Unreadable: Error {}

    private struct Answer: Sendable {
        var body = Data()
        var status = 200
        var isOffline = false
        /// Never answered.
        var waits = false
    }

    private actor Connection: AssistantConnection {
        private var answers: [Answer]
        init(_ answers: [Answer]) { self.answers = answers }

        func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
            guard !answers.isEmpty else { throw URLError(.badServerResponse) }
            let answer = answers.removeFirst()
            if answer.waits { try await Task.sleep(for: .seconds(3600)) }
            if answer.isOffline { throw URLError(.notConnectedToInternet) }
            return (answer.body, answer.status)
        }
    }

    let session: AssistantSession
    private let questions: [(text: String, waits: Bool)]
    private let suiteName = "local.tabeditor.saved-ask-\(UUID().uuidString)"

    init(contentsOf url: URL) throws {
        guard
            let file = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
                as? [String: Any],
            let asks = file["asks"] as? [[String: Any]],
            let defaults = UserDefaults(suiteName: suiteName)
        else { throw Unreadable() }
        let answers = try asks.map { ask in
            Answer(
                body: try JSONSerialization.data(withJSONObject: ask["body"] ?? [String: Any]()),
                status: ask["status"] as? Int ?? 200, isOffline: ask["offline"] as? Bool ?? false,
                waits: ask["waits"] as? Bool ?? false)
        }
        questions = zip(asks, answers).map { ($0["question"] as? String ?? "", $1.waits) }
        let setting = AssistantSetting(defaults: defaults, keys: MemoryKeyStore())
        if let name = file["provider"] as? String, let model = file["model"] as? String {
            guard let provider = AssistantProvider(rawValue: name) else { throw Unreadable() }
            try setting.saveKey("pretend")
            setting.setModels([AssistantModel(id: model)], for: provider)
            setting.provider = provider
        }
        let connection = Connection(answers)
        session = AssistantSession(setting: setting, connect: { _ in connection })
    }

    /// Asks them all, one after the other, in Ask.
    func play(in controller: DocumentWindowController) async {
        controller.showAsk(nil)
        let ask = controller.sidePanel.ask
        for question in questions {
            guard let context = ask.context?() else { return }
            session.ask(question.text, context)
            if !question.waits { await session.asking?.value }
        }
        controller.window?.layoutIfNeeded()
    }

    /// Its settings are only for this run.
    func tidy() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }
}
