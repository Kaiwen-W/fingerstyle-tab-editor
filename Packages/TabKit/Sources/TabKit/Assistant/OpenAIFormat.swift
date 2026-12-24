import Foundation

/// One thing said in a chat, in order.
enum AssistantMessage: Sendable {
    /// The rules and the song.
    case start(String)
    case player(String)
    /// The assistant's, as it came: it is sent back as it is.
    case answer(Data)
    case result(call: String, text: String)
}

struct AssistantAnswer: Sendable {
    struct Call: Sendable {
        var id: String
        var name: String
        /// JSON, as the model wrote it.
        var arguments: String

        /// Asks for the same, however it is written: a null is the same as nothing.
        func isSame(as other: Call) -> Bool {
            func read(_ arguments: String) -> NSObject? {
                func withoutNulls(_ value: Any) -> Any {
                    if let items = value as? [String: Any] {
                        return items.filter { !($0.value is NSNull) }.mapValues(withoutNulls)
                    }
                    return (value as? [Any])?.map(withoutNulls) ?? value
                }
                let object = try? JSONSerialization.jsonObject(with: Data(arguments.utf8))
                return object.map(withoutNulls) as? NSObject
            }
            guard name == other.name else { return false }
            if arguments == other.arguments { return true }
            guard let own = read(arguments), let others = read(other.arguments) else {
                return false
            }
            return own.isEqual(others)
        }
    }

    var raw: Data
    var text: String
    var calls: [Call]
    var isCutOff: Bool
    var usage: AssistantUsage
}

/// The only file that knows OpenAI's Responses API, which LM Studio and Ollama speak too. Another
/// company would be another file like this one.
enum OpenAIFormat {
    private static let openAI = "https://api.openai.com/v1"

    /// The most tokens an answer may have, thinking included.
    static func mostOutput(_ service: AssistantService) -> Int { service.isLocal ? 12000 : 40000 }

    // MARK: Asking

    static func request(
        _ messages: [AssistantMessage], tools: [AssistantTool], service: AssistantService,
        model: String
    ) throws(AssistantProblem) -> URLRequest {
        let base: String
        var headers = ["Content-Type": "application/json"]
        switch service {
        case .openAI(let key):
            guard key.isPossible else { throw .keyRefused }
            base = openAI
            headers["Authorization"] = "Bearer \(key.secret)"
        case .thisMac(let address): base = address.url.absoluteString
        }
        var body: [String: Any] = [
            "model": model, "max_output_tokens": mostOutput(service),
            // The local models tried take "low" and "medium" for minutes of thinking.
            "reasoning": ["effort": service.isLocal ? "none" : "medium"],
            "input": messages.flatMap { items($0, isLocal: service.isLocal) },
            "tools": tools.map { tool in
                [
                    "type": "function", "name": tool.name, "strict": true,
                    "description": tool.description, "parameters": object(tool.parameters),
                ] as [String: Any]
            },
        ]
        if service.isLocal {
            for case .start(let text) in messages { body["instructions"] = text }
        } else {
            // OpenAI keeps no copy to go on from, so its thinking comes along, encrypted.
            body["store"] = false
            body["include"] = ["reasoning.encrypted_content"]
        }
        guard let url = URL(string: base + "/responses"),
            // In a fixed order: the cache only knows what is letter for letter the same.
            let data = try? JSONSerialization.data(
                withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        else { throw .unreadable(service.name) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = headers
        request.httpBody = data
        return request
    }

    private static func items(_ message: AssistantMessage, isLocal: Bool) -> [[String: Any]] {
        switch message {
        case .start(let text):
            // OpenAI never caches "instructions" on GPT-6 models, so the song goes in a message.
            if isLocal { return [] }
            let part: [String: Any] = [
                "type": "input_text", "text": text,
                "prompt_cache_breakpoint": ["mode": "explicit"],
            ]
            return [["role": "developer", "content": [part]]]
        case .player(let text): return [["role": "user", "content": text]]
        case .answer(let raw):
            let items = (try? JSONSerialization.jsonObject(with: raw)) as? [[String: Any]] ?? []
            return isLocal ? items.filter { $0["type"] as? String != "reasoning" } : items
        case .result(let call, let text):
            return [["type": "function_call_output", "call_id": call, "output": text]]
        }
    }

    private static func object(_ json: String) -> Any {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? [String: Any]()
    }

    // MARK: The answer

    static func answer(
        from data: Data, service: AssistantService
    ) throws(AssistantProblem) -> AssistantAnswer {
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let output = all["output"] as? [[String: Any]],
            let raw = try? JSONSerialization.data(withJSONObject: output, options: .sortedKeys)
        else { throw .unreadable(service.name) }
        let status = all["status"] as? String ?? "completed"
        guard ["completed", "incomplete"].contains(status) else { throw .unreadable(service.name) }
        var answer = AssistantAnswer(
            raw: raw, text: "", calls: [], isCutOff: status == "incomplete", usage: usage(all))
        for item in output {
            switch item["type"] as? String {
            case "function_call":
                guard let id = item["call_id"] as? String, let name = item["name"] as? String
                else { throw .unreadable(service.name) }
                answer.calls.append(
                    .init(id: id, name: name, arguments: item["arguments"] as? String ?? ""))
            case "message":
                let parts = item["content"] as? [[String: Any]] ?? []
                let text = parts.compactMap { $0["text"] as? String ?? $0["refusal"] as? String }
                // The last one is the answer; those before it say what it is about to do.
                answer.text = text.joined()
            default: break
            }
        }
        return answer
    }

    private static func usage(_ answer: [String: Any]) -> AssistantUsage {
        let usage = answer["usage"] as? [String: Any] ?? [:]
        let details = usage["input_tokens_details"] as? [String: Any] ?? [:]
        return AssistantUsage(
            requests: 1, input: usage["input_tokens"] as? Int ?? 0,
            cached: details["cached_tokens"] as? Int ?? 0,
            written: details["cache_write_tokens"] as? Int ?? 0,
            output: usage["output_tokens"] as? Int ?? 0)
    }

    // MARK: Errors

    /// `tokens`: what the chat and an answer need. OpenAI's own words are only looked at, never
    /// passed on.
    static func problem(
        status: Int, data: Data, service: AssistantService, model: String, tokens: Int
    ) -> AssistantProblem {
        let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let error = all?["error"] as? [String: Any]
        let codes = [error?["code"], error?["type"]].compactMap { $0 as? String }
        let words = (error?["message"] as? String ?? all?["error"] as? String ?? "").lowercased()

        if service.isLocal {
            if (400..<500).contains(status), words.contains("context") {
                return .contextTooSmall(service.name, tokens: tokens)
            }
            if status == 404 || words.contains("no models loaded") {
                return .modelMissing(service.name, model: model)
            }
        } else {
            if codes.contains("insufficient_quota")
                || codes.contains("billing_hard_limit_reached")
            {
                return .noCredit
            }
            if status == 401 { return .keyRefused }
            if codes.contains("model_not_found") {
                return .modelMissing(service.name, model: model)
            }
        }
        if status == 429 || (500...599).contains(status) { return .busy(service.name) }
        return .failed(service.name, status: status)
    }
}
