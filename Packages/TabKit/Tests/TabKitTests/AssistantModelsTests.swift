import Foundation
import Testing

@testable import TabKit

/// Checking a key or a server on this Mac by asking which models it has (S9.5). Saved answers:
/// nothing here goes online.
@Suite struct AssistantModelsTests {
    private static let secret = "sk-proj-VerySecret123456789"
    private let openAI = AssistantService.openAI(AssistantKey(secret))
    private let local = AssistantService.thisMac(.lmStudio)

    private actor SavedAnswer: AssistantConnection {
        private let status: Int
        private let text: String
        private let error: URLError.Code?
        private(set) var requests: [URLRequest] = []

        init(_ text: String, status: Int = 200, error: URLError.Code? = nil) {
            (self.text, self.status, self.error) = (text, status, error)
        }

        func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
            requests.append(request)
            if let error { throw URLError(error) }
            return (Data(text.utf8), status)
        }
    }

    /// The first is the oldest.
    private func list(_ names: [String]) -> String {
        let items = names.enumerated().map {
            #"{"id": "\#($1)", "object": "model", "created": \#(1000 + $0), "owned_by": "x"}"#
        }
        return #"{"object": "list", "data": [\#(items.joined(separator: ","))]}"#
    }

    private func problem(
        _ service: AssistantService, _ saved: SavedAnswer
    ) async -> AssistantProblem? {
        do throws(AssistantProblem) {
            _ = try await service.models(connection: saved)
            return nil
        } catch { return error }
    }

    @Test func theAccountsModelsAreListed() async throws {
        let saved = SavedAnswer(
            list([
                "gpt-3.5-turbo-instruct", "gpt-4o", "gpt-5.4", "text-embedding-3-large",
                "whisper-1",
                "gpt-6.2-sol", "gpt-6.2-sol-2026-09-30", "gpt-6-image", "gpt-6-realtime",
                "gpt-6-audio", "gpt-6.3-astra", "gpt-6-transcribe", "ft:gpt-6.2-sol:me:x:1",
                "gpt-10",
            ]))
        let models = try await openAI.models(connection: saved)
        // Those that can hold a chat as Tirando does, the newest first.
        #expect(models.map(\.id) == ["gpt-10", "gpt-6.3-astra", "gpt-6.2-sol"])
        #expect(models.map(\.name) == ["GPT-10", "GPT-6.3 Astra", "GPT-6.2 Sol"])
        #expect(AssistantModel.preferred(in: models)?.id == "gpt-6.2-sol")

        let requests = await saved.requests
        let request = try #require(requests.first)
        #expect(requests.count == 1 && request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/models")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(Self.secret)")
        #expect(request.timeoutInterval <= 30)
    }

    @Test func withoutSolTheNewestIsPreferred() {
        let models = ["gpt-7", "gpt-6.3-astra"].map(AssistantModel.init(id:))
        #expect(AssistantModel.preferred(in: models)?.id == "gpt-7")
        #expect(AssistantModel.preferred(in: []) == nil)
    }

    @Test func aServersModelsAreListed() async throws {
        let saved = SavedAnswer(
            list([
                "qwen/qwen4-35b-a3b", "text-embedding-nomic-embed-text-v1.5",
                "google/gemma-4-12b", "gpt-oss-20b",
            ]))
        let models = try await local.models(connection: saved)
        // As the server gives them and names them.
        #expect(models.map(\.id) == ["qwen/qwen4-35b-a3b", "google/gemma-4-12b", "gpt-oss-20b"])
        #expect(models.map(\.name) == models.map(\.id))
        let request = try #require(await saved.requests.first)
        #expect(request.url?.absoluteString == "http://localhost:1234/v1/models")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func everyProblemHasItsMessage() async throws {
        let wrong =
            #"{"error": {"code": "invalid_api_key", "message": "Incorrect: \#(Self.secret)"}}"#
        let scopes = #"{"error": {"message": "Missing scopes: api.model.read"}}"#
        let notAllowed =
            "This key isn't allowed to do that. Give it more permissions at OpenAI, or make a new one."
        let cases: [(AssistantService, SavedAnswer, String)] = [
            (
                openAI, SavedAnswer(wrong, status: 401),
                "OpenAI didn't accept this key. Check it in Settings."
            ),
            (openAI, SavedAnswer(scopes, status: 403), notAllowed),
            (openAI, SavedAnswer(scopes, status: 401), notAllowed),
            (
                openAI, SavedAnswer("", error: .notConnectedToInternet),
                "There's no internet connection."
            ),
            (openAI, SavedAnswer("", error: .timedOut), "OpenAI took too long to answer."),
            (openAI, SavedAnswer("{}", status: 503), "OpenAI is busy. Try again in a minute."),
            (openAI, SavedAnswer("<html>"), "OpenAI's answer couldn't be read. Try again."),
            (
                openAI, SavedAnswer(list(["gpt-4o"])),
                "This key has no model that Tirando can use."
            ),
            (
                local, SavedAnswer("", error: .cannotConnectToHost),
                "LM Studio isn't answering. Open it and start its server."
            ),
            (
                local, SavedAnswer(list(["text-embedding-nomic-embed-text-v1.5"])),
                "LM Studio has no model yet. Download one there first."
            ),
            // Something else is at that address.
            (
                local, SavedAnswer("Not found", status: 404),
                "LM Studio couldn't answer (error 404)."
            ),
            (local, SavedAnswer("hello"), "LM Studio's answer couldn't be read. Try again."),
        ]
        for (service, saved, message) in cases {
            let found = await problem(service, saved)
            #expect(found?.message == message)
            #expect("\(String(describing: found))".contains("VerySecret") == false)
        }
    }

    /// Never sent: it could add to the request.
    @Test func whatCanNotBeAKeyIsRefusedUnsent() async {
        for text in ["", "two words", "sk-1\nHost: example.com", "clé"] {
            let saved = SavedAnswer(list(["gpt-6.2-sol"]))
            #expect(await problem(.openAI(AssistantKey(text)), saved) == .keyRefused)
            #expect(await saved.requests.isEmpty)
        }
    }

    /// OpenAI stops at a limit you set there. It isn't "busy", and asking again is no use.
    @Test func aSpendingLimitIsNamed() async throws {
        let song = try GP5.read(Array(RepoFiles.data("gp5-examples/soft-spot.gp5")))
        for kind in ["organization", "project", "api_key"] {
            let saved = SavedAnswer(
                #"{"error": {"code": "\#(kind)_spend_limit_exceeded", "message": "No."}}"#,
                status: 429)
            let talk = AssistantConversation(
                track: 0, service: openAI, model: "m", connection: saved, pause: { _ in })
            do {
                _ = try await talk.ask("Why?", about: .wholeSong, song: song)
                Issue.record("it answered")
            } catch {
                #expect(error.message == "You've reached the spending limit set at OpenAI.")
            }
            #expect(await saved.requests.count == 1)
        }
    }
}
