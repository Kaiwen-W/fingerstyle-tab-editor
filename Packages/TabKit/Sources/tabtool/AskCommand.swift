import Foundation
import TabKit

/// `tabtool ask`: one question to the AI, as the app will ask it. The key comes from the
/// environment and never from an argument, which other programs on the Mac could read.
struct AskCommand {
    private var question = ""
    private var place = AssistantConversation.Place.wholeSong
    private var model: String?
    private var localAddress: String?
    private var isJSON = false
    private(set) var out: String?

    /// nil when the arguments make no sense.
    init?(_ arguments: [String]) {
        guard let question = arguments.first, !question.hasPrefix("--") else { return nil }
        self.question = question
        var rest = arguments.dropFirst()
        while let option = rest.popFirst() {
            switch option {
            case "--json": isJSON = true
            case "--local":
                localAddress = "http://localhost:1234"
                if let next = rest.first, !next.hasPrefix("--") {
                    localAddress = next
                    rest.removeFirst()
                }
            case "--bar", "--bars", "--out", "--model":
                guard let value = rest.popFirst(), !value.hasPrefix("--") else { return nil }
                switch option {
                case "--out": out = value
                case "--model": model = value
                default:
                    let bars = value.split(separator: "-").compactMap { Int($0) }
                    guard let first = bars.first, let last = bars.last, bars.count <= 2,
                        first >= 1, last >= first
                    else { return nil }
                    place =
                        option == "--bar" && bars.count == 1
                        ? .cursor(bar: first - 1) : .selection((first - 1)...(last - 1))
                }
            default: return nil
            }
        }
    }

    /// Prints the answer, and gives the edited song when there is one.
    func run(on song: Song, track: Int) async throws -> Song? {
        let service: AssistantService
        if let localAddress {
            service = .thisMac(try LocalAddress(localAddress))
        } else {
            guard let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty
            else {
                fail("Put your OpenAI key in the environment as OPENAI_API_KEY first.", code: 2)
            }
            service = .openAI(AssistantKey(key))
        }
        let isLocal = localAddress != nil
        let talk = AssistantConversation(
            track: track, service: service,
            model: model ?? (isLocal ? "qwen/qwen4-35b-a3b" : "gpt-6.2-sol"),
            connection: OnlineConnection(to: service))
        let reply = try await talk.ask(question, about: place, song: song)
        let usage = reply.usage
        if isJSON {
            print(
                Self.json([
                    "said": reply.said, "notes": reply.notes,
                    "changes": reply.proposal.map { Self.object($0.changes) as Any } ?? NSNull(),
                    "usage": [
                        "requests": usage.requests, "input": usage.input, "cached": usage.cached,
                        "written": usage.written, "output": usage.output,
                    ],
                ]))
        } else {
            print(([reply.said] + reply.notes).joined(separator: "\n"))
            if let words = reply.proposal?.changes.words {
                print("\nWhat changed:\n" + words.joined(separator: "\n"))
            }
            print(
                "\n\(usage.requests) requests, \(usage.input) tokens in (\(usage.cached) cached), "
                    + "\(usage.output) out")
        }
        return reply.proposal?.after
    }

    // MARK: For scripts/ai-check.py

    static func json(_ object: Any) -> String {
        let data = try? JSONSerialization.data(
            withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// Bars are numbered from 1.
    static func object(_ changes: SongChanges) -> [String: Any] {
        func note(_ note: SongChanges.SoundingNote?) -> Any {
            guard let note else { return NSNull() }
            return [
                "bar": note.bar + 1, "string": note.string, "fret": note.fret,
                "length": note.length,
            ]
        }
        return [
            "words": changes.words, "settings": changes.settings,
            "bars": changes.bars.map { pair in
                [pair.before, pair.after].map { bar in bar.map { $0 + 1 as Any } ?? NSNull() }
            },
            "notes": changes.notes.map {
                [
                    "kinds": $0.kinds.map { "\($0)" }, "before": note($0.before),
                    "after": note($0.after), "text": $0.text,
                ] as [String: Any]
            },
            "beats": changes.beats.map { $0.text },
        ]
    }
}
