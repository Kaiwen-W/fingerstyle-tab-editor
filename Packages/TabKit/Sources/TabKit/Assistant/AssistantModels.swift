import Foundation

/// A model the player can choose.
public struct AssistantModel: Sendable, Equatable {
    /// As the service knows it: "gpt-6.2-sol", "qwen/qwen4-35b-a3b".
    public let id: String

    public init(id: String) { self.id = id }

    /// "GPT-6.2 Sol". Names from a server on this Mac stay as they are.
    public var name: String {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts[0] == "gpt", parts[1].first?.isNumber == true else {
            return id
        }
        return (["GPT-\(parts[1])"] + parts.dropFirst(2).map(\.capitalized)).joined(separator: " ")
    }

    /// The one to start with: GPT-6.2 Sol, which did best in the experiments, else the first.
    public static func preferred(in models: [AssistantModel]) -> AssistantModel? {
        models.first { $0.id == "gpt-6.2-sol" } ?? models.first
    }
}

extension AssistantService {
    /// The models that can be chosen. This is also how a key or an address is checked: it costs
    /// nothing, and nothing about a song is sent.
    public func models(
        connection: any AssistantConnection, timeout: TimeInterval = 20
    ) async throws(AssistantProblem) -> [AssistantModel] {
        var request = try OpenAIFormat.modelsRequest(self)
        request.timeoutInterval = timeout
        let (data, status): (Data, Int)
        do { (data, status) = try await connection.send(request) } catch {
            throw problem(for: error)
        }
        if Task.isCancelled { throw .stopped }
        guard (200..<300).contains(status) else {
            let problem = OpenAIFormat.problem(
                status: status, data: data, service: self, model: "", tokens: 0)
            // No model was asked for.
            if case .modelMissing = problem { throw .failed(name, status: status) }
            throw problem
        }
        let models = try OpenAIFormat.models(from: data, service: self)
        guard !models.isEmpty else { throw .noModels(name) }
        return models
    }

    /// Why nothing came back at all.
    func problem(for error: any Error) -> AssistantProblem {
        if Task.isCancelled || error is CancellationError { return .stopped }
        switch (error as? URLError)?.code {
        case .cancelled: return .stopped
        case .timedOut: return .tooSlow(name)
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
            .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed:
            return isLocal ? .serverNotRunning(name) : .noInternet
        default: return .unreachable(name)
        }
    }
}
