import Foundation

/// Sends one request and gives back the answer. Tests use saved answers and never go online.
public protocol AssistantConnection: Sendable {
    func send(_ request: URLRequest) async throws -> (data: Data, status: Int)
}

/// The player's OpenAI key. It never shows when it, or anything that holds it, is printed.
public struct AssistantKey: Sendable, Equatable, CustomStringConvertible,
    CustomDebugStringConvertible, CustomReflectable
{
    let secret: String

    /// Spaces and line breaks around a pasted key are dropped.
    public init(_ text: String) { secret = text.trimmed }

    public var description: String { "(key)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }

    /// Anything else can't be a key, and could add to the request.
    var isPossible: Bool {
        !secret.isEmpty && secret.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) }
    }
}

/// The address of a model server on this Mac, and nowhere else.
public struct LocalAddress: Sendable, Equatable {
    /// Ends in /v1. Built anew from the parts that were checked, never the text as typed.
    public let url: URL

    /// As the player types it: "http://localhost:1234".
    public var text: String { String(url.absoluteString.dropLast("/v1".count)) }

    public static let lmStudio = LocalAddress(host: "localhost", port: 1234)

    /// "localhost:1234", "http://127.0.0.1:8080/v1".
    public init(_ text: String) throws(AssistantProblem) {
        let typed = text.trimmed
        let parts = URLComponents(string: typed.contains("://") ? typed : "http://" + typed)
        guard let parts, parts.scheme?.lowercased() == "http", parts.user == nil,
            parts.password == nil, parts.query == nil, parts.fragment == nil,
            ["", "/", "/v1", "/v1/"].contains(parts.path),
            let host = parts.host?.lowercased().trimmingCharacters(in: ["[", "]"]),
            ["localhost", "127.0.0.1", "::1"].contains(host)
        else { throw .notThisMac }
        self.init(host: host, port: parts.port)
    }

    /// `host` is one of the three above.
    private init(host: String, port: Int?) {
        let name = host.contains(":") ? "[\(host)]" : host
        let text = "http://\(name)\(port.map { ":\($0)" } ?? "")/v1"
        guard let url = URL(string: text) else { preconditionFailure("not an address: \(text)") }
        self.url = url
    }
}

/// Who answers.
public enum AssistantService: Sendable, Equatable {
    case openAI(AssistantKey)
    case thisMac(LocalAddress)

    static let openAIName = "OpenAI"

    var isLocal: Bool {
        if case .thisMac = self { return true }
        return false
    }

    /// As the player knows it.
    var name: String { isLocal ? "LM Studio" : Self.openAIName }
}

/// The real connection. It keeps nothing: no cookies, no cache, no saved passwords.
public final class OnlineConnection: NSObject, AssistantConnection, URLSessionTaskDelegate {
    private let session: URLSession

    public init(to service: AssistantService) {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        settings.urlCredentialStorage = nil
        // The answer comes in one piece after all the thinking; a local model may take long to
        // read the song.
        settings.timeoutIntervalForRequest = service.isLocal ? 1500 : 600
        // With a local model nothing leaves the Mac, not even to a proxy set for the network.
        if service.isLocal { settings.connectionProxyDictionary = [:] }
        session = URLSession(configuration: settings)
    }

    public func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        let (data, response) = try await session.data(for: request, delegate: self)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Never followed: neither the song nor the key goes anywhere but the address it was for.
    public func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
