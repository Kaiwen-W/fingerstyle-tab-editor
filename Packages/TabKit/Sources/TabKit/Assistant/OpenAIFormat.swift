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
        guard
            // In a fixed order: the cache only knows what is letter for letter the same.
            let data = try? JSONSerialization.data(
                withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        else { throw .unreadable(service.name) }
        var request = try request(to: "/responses", service)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        return request
    }

    /// Asks for the list of models.
    static func modelsRequest(
        _ service: AssistantService
    ) throws(AssistantProblem) -> URLRequest { try request(to: "/models", service) }

    /// The only place that puts the key in a request.
    private static func request(
        to path: String, _ service: AssistantService
    ) throws(AssistantProblem) -> URLRequest {
        let base =
            switch service {
            case .openAI: openAI
            case .thisMac(let address): address.url.absoluteString
            }
        guard let url = URL(string: base + path) else { throw .unreadable(service.name) }
        var request = URLRequest(url: url)
        if case .openAI(let key) = service {
            guard key.isPossible else { throw .keyRefused }
            request.setValue("Bearer \(key.secret)", forHTTPHeaderField: "Authorization")
        }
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
                // Some local models write their thinking first, closed by this mark.
                if service.isLocal, let end = answer.text.range(of: "</think>", options: .backwards)
                {
                    answer.text = String(answer.text[end.upperBound...])
                }
            default: break
            }
        }
        return answer
    }

    /// The models that can hold a chat: OpenAI's from GPT-6 on, the newest first, as older ones
    /// don't know all that is asked of them; a local server's as it lists them.
    static func models(
        from data: Data, service: AssistantService
    ) throws(AssistantProblem) -> [AssistantModel] {
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let items = all["data"] as? [[String: Any]]
        else { throw .unreadable(service.name) }
        let models = items.compactMap { item in
            (item["id"] as? String).map { (id: $0, made: item["created"] as? Double ?? 0) }
        }
        if service.isLocal {
            return models.filter { !$0.id.lowercased().contains("embed") }
                .map { AssistantModel(id: $0.id) }
        }
        return models.filter { isForChats($0.id) }.sorted { $0.made > $1.made }
            .map { AssistantModel(id: $0.id) }
    }

    /// "gpt-6.2-sol", but not "gpt-6-image" or a dated copy, "gpt-6.2-sol-2026-09-30".
    private static func isForChats(_ id: String) -> Bool {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts[0] == "gpt", let version = Double(parts[1]),
            version >= 6
        else { return false }
        let others: Set<Substring> = [
            "image", "audio", "realtime", "transcribe", "tts", "search", "live",
        ]
        return parts.count == 2 || !others.contains(parts[2])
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
            if codes.contains(where: { $0.hasSuffix("spend_limit_exceeded") }) {
                return .spendingLimit
            }
            if status == 403 || (status == 401 && words.contains("scope")) {
                return .keyNotAllowed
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
