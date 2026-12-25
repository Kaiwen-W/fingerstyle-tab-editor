import Foundation
import TabKit

/// Gives saved answers in turn, the last one again and again, and keeps what was sent.
actor SavedAnswers: AssistantConnection {
    enum Saved: Sendable {
        case json(String, status: Int = 200)
        /// Only once `release` was called.
        case held(String)
        case failure(URLError.Code)
        /// Never answers.
        case silence
    }

    private var answers: [Saved]
    private var isReleased = false
    private(set) var sent: [String] = []
    private(set) var stopped = 0
    init(_ answers: [Saved]) { self.answers = answers }

    func release() { isReleased = true }

    func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        sent.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
        switch answers.count > 1 ? answers.removeFirst() : answers[0] {
        case .json(let text, let status): return (Data(text.utf8), status)
        case .held(let text):
            while !isReleased { try await Task.sleep(for: .milliseconds(5)) }
            isReleased = false
            return (Data(text.utf8), 200)
        case .failure(let code): throw URLError(code)
        case .silence:
            do { try await Task.sleep(for: .seconds(600)) } catch {
                stopped += 1
                throw error
            }
            throw URLError(.timedOut)
        }
    }

    // MARK: Writing them

    nonisolated static func says(
        _ text: String, sent: Int = 12_000, received: Int = 345
    ) -> Saved {
        output(
            [
                "type": "message", "role": "assistant",
                "content": [["type": "output_text", "text": text]],
            ], sent, received)
    }

    /// Commands for `edit_song`, as JSON.
    nonisolated static func edits(_ commands: String...) -> Saved {
        output(
            [
                "type": "function_call", "call_id": "call_\(commands.hashValue)",
                "name": "edit_song",
                "arguments": "{\"commands\": [\(commands.joined(separator: ", "))]}",
            ], 10, 1)
    }

    nonisolated private static func output(
        _ item: [String: Any], _ sent: Int, _ received: Int
    ) -> Saved {
        let answer: [String: Any] = [
            "status": "completed", "output": [item],
            "usage": ["input_tokens": sent, "output_tokens": received],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
        return .json(String(decoding: data, as: UTF8.self))
    }
}

extension SavedAnswers.Saved {
    /// The same answer, but only once `release` was called.
    var held: Self {
        if case .json(let text, _) = self { .held(text) } else { self }
    }
}
