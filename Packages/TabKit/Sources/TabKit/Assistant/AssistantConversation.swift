import Foundation

/// An edit the assistant made on a copy, waiting for the player to keep or discard it.
public struct AssistantProposal: Equatable, Sendable {
    public enum State: Equatable, Sendable { case waiting, kept, discarded }

    public var before: Song
    public var after: Song
    public var changes: SongChanges
    /// The assistant's own words.
    public var said: String
    public var state = State.waiting

    public init(before: Song, after: Song, changes: SongChanges, said: String) {
        self.before = before
        self.after = after
        self.changes = changes
        self.said = said
    }

    /// Why it can't be kept in the song as it is now; nil when it can.
    public func problem(keepingIn song: Song) -> AssistantProblem? {
        song == before ? nil : .songChanged
    }
}

public struct AssistantUsage: Equatable, Sendable {
    public var requests = 0
    /// Tokens sent, those of `cached` and `written` included.
    public var input = 0
    public var cached = 0
    /// Put in the cache for next time.
    public var written = 0
    public var output = 0

    /// Sent and received.
    public var total: Int { input + output }

    mutating func add(_ other: AssistantUsage) {
        requests += other.requests
        input += other.input
        cached += other.cached
        written += other.written
        output += other.output
    }
}

public struct AssistantReply: Equatable, Sendable {
    public var said: String
    /// When this answer changed something.
    public var proposal: AssistantProposal?
    /// What the app has to say about it.
    public var notes: [String] = []
    public var usage = AssistantUsage()
}

/// A chat about one song (plans/ai-assistant/plan.md, §5). It works on copies: the player's song
/// is only ever read. An answer that fails leaves the chat as it was before the question.
public actor AssistantConversation {
    /// Where the player is, so that "this bar" works. Bars are 0-based.
    public enum Place: Equatable, Sendable {
        case cursor(bar: Int)
        case selection(ClosedRange<Int>)
        case wholeSong

        fileprivate var words: String {
            switch self {
            case .cursor(let bar): "(The cursor is in bar \(bar + 1).)"
            case .selection(let bars) where bars.count == 1:
                "(Selected: bar \(bars.lowerBound + 1).)"
            case .selection(let bars):
                "(Selected: bars \(bars.lowerBound + 1)–\(bars.upperBound + 1).)"
            case .wholeSong: "(Nothing is selected, so this is about the whole song.)"
            }
        }
    }

    /// Everything that is put back when an answer fails.
    private struct Memory {
        var messages: [AssistantMessage] = []
        /// The song as the assistant has read it, without an edit that still waits.
        var known: Song?
        var waiting: AssistantProposal?
        /// Keep or Discard, not told yet.
        var news: String?
    }

    private enum SongNews {
        case nothing
        case changedBars(String)
        /// Too much is different to go on from the song in the first message.
        case anotherSong
    }

    private static let mostRounds = 10
    /// Before the second and the third try.
    private static let pauses: [Duration] = [.seconds(3), .seconds(10)]

    private let track: Int
    private let service: AssistantService
    private let model: String
    private let connection: any AssistantConnection
    private let pause: @Sendable (Duration) async throws -> Void

    /// All that this chat has used.
    public private(set) var usage = AssistantUsage()

    /// The edit that the player can still keep or discard.
    public var waiting: AssistantProposal? { memory.waiting }

    private var memory = Memory()
    private var isAsking = false

    /// `pause` waits before another try.
    public init(
        track: Int, service: AssistantService, model: String,
        connection: any AssistantConnection,
        pause: @escaping @Sendable (Duration) async throws -> Void = {
            try await Task.sleep(for: $0)
        }
    ) {
        self.track = track
        self.service = service
        self.model = model
        self.connection = connection
        self.pause = pause
    }

    /// The player pressed Keep or Discard; the assistant hears of it with the next message.
    public func decide(_ state: AssistantProposal.State) {
        guard let waiting = memory.waiting, state != .waiting else { return }
        let isKept = state == .kept
        memory.known = isKept ? waiting.after : waiting.before
        memory.news =
            isKept
            ? "(The player kept your change.)"
            : "(The player discarded your change, so the song is as it was before it.)"
        memory.waiting = nil
    }

    /// `startEditing` is called once, before the first change is tried: the app locks the tab and
    /// gives the song as it is then. Cancel the task to stop.
    public func ask(
        _ question: String, about place: Place, song: Song,
        startEditing: (@Sendable () async -> Song)? = nil
    ) async throws(AssistantProblem) -> AssistantReply {
        guard !isAsking else { throw .alreadyAsking }
        isAsking = true
        defer { isAsking = false }
        let before = memory
        do throws(AssistantProblem) {
            return try await answer(question, place, song, startEditing)
        } catch {
            memory = before
            throw error
        }
    }

    // MARK: One question

    private func answer(
        _ question: String, _ place: Place, _ song: Song,
        _ startEditing: (@Sendable () async -> Song)?
    ) async throws(AssistantProblem) -> AssistantReply {
        var reply = AssistantReply(said: "")
        let isNew = memory.messages.isEmpty
        let news = tellAbout(song)
        let facts = SongFacts.text(for: place, in: song, track: track)
        let told = facts.isEmpty ? [] : ["Facts worked out by the app, which are right:\n" + facts]
        memory.messages.append(
            .player(([question, place.words] + news + told).joined(separator: "\n\n")))
        if isNew, service.isLocal, !hasChordNames(song) {
            reply.notes.append("This song has no chord names, so this may name chords wrongly.")
        }

        // A reply to an edit that waits goes on from it, and is still compared with the original.
        var original = song
        var copy = memory.waiting?.after ?? song
        var start = copy
        var hasStarted = false
        for _ in 0..<Self.mostRounds {
            let answer = try await send()
            reply.usage.add(answer.usage)
            usage.add(answer.usage)
            memory.messages.append(.answer(answer.raw))
            if answer.isCutOff { throw .cutOff }
            if answer.calls.isEmpty {
                if copy != original,
                    let problem = AssistantTools.problem(
                        with: copy, madeFrom: original, track: track)
                {
                    memory.messages.append(
                        .player(
                            "(The player can't be shown your change yet. \(problem) "
                                + "Put it right, then answer again.)"))
                    continue
                }
                reply.said = answer.text.trimmed
                return try finish(
                    reply, from: original, to: copy, isChanged: copy != start,
                    hasTried: hasStarted)
            }
            if !hasStarted {
                hasStarted = true
                if let latest = await startEditing?(), latest != original {
                    try stopIfAsked()
                    refuse(answer.calls, because: original, isNow: latest)
                    (original, copy, start) = (latest, latest, latest)
                    memory.waiting = nil
                    memory.known = latest
                    continue
                }
            }
            for (index, call) in answer.calls.enumerated() {
                try stopIfAsked()
                // Some local models give a call twice. Done twice, it could move music twice, and
                // the second answer, "nothing changed", would mislead the model.
                if index > 0, call.isSame(as: answer.calls[index - 1]) {
                    memory.messages.append(
                        .result(
                            call: call.id,
                            text: "This is the same call as the one just before it, so it was done "
                                + "only once."))
                    continue
                }
                let done = AssistantTools.run(
                    call.name, arguments: call.arguments, on: copy, track: track)
                copy = done.song
                memory.messages.append(.result(call: call.id, text: done.text))
            }
        }
        throw .tooManyRounds
    }

    private func finish(
        _ reply: AssistantReply, from original: Song, to copy: Song, isChanged: Bool,
        hasTried: Bool
    ) throws(AssistantProblem) -> AssistantReply {
        try stopIfAsked()
        var reply = reply
        guard isChanged else {
            if reply.said.isEmpty { throw .unreadable(service.name) }
            // Whatever the assistant says it did.
            if hasTried { reply.notes.append("Nothing in the song was changed.") }
            return reply
        }
        guard copy != original else {
            memory.waiting = nil
            reply.notes.append("The song is as it was before.")
            return reply
        }
        let proposal = AssistantProposal(
            before: original, after: copy,
            changes: SongChanges(before: original, after: copy, track: track), said: reply.said)
        memory.waiting = proposal
        reply.proposal = proposal
        return reply
    }

    private func stopIfAsked() throws(AssistantProblem) {
        if Task.isCancelled { throw .stopped }
    }

    // MARK: What the assistant knows

    /// Tells what happened to the song since the last question. Starts the chat, or starts it
    /// again when that takes less than telling.
    private func tellAbout(_ song: Song) -> [String] {
        var lines: [String] = []
        if let news = memory.news { lines.append(news) }
        memory.news = nil
        if let waiting = memory.waiting, waiting.before != song {
            memory.waiting = nil
            lines.append("(Your change wasn't kept.)")
        }
        let known = memory.known
        memory.known = song
        guard let known, !memory.messages.isEmpty else {
            memory.messages = [.start(firstMessage(song))]
            return []
        }
        switch news(from: known, to: song) {
        case .nothing: return lines
        case .changedBars(let bars):
            return lines + ["(The player has changed these bars. They are now:\n\(bars))"]
        case .anotherSong:
            memory.messages = [.start(firstMessage(song))]
            memory.waiting = nil
            return []
        }
    }

    private func firstMessage(_ song: Song) -> String {
        AssistantPrompt.start(song, track: track, isLocal: service.isLocal)
    }

    private func news(from old: Song, to new: Song) -> SongNews {
        guard old != new else { return .nothing }
        let changes = SongChanges(before: old, after: new, track: track)
        let bars = changes.bars.compactMap { $0.before == nil ? nil : $0.after }
        guard changes.settings.isEmpty, bars.count == changes.bars.count,
            bars.count * 2 <= new.measureHeaders.count
        else { return .anotherSong }
        if bars.isEmpty { return .nothing }
        return .changedBars(
            bars.map { SongText.bars(($0 + 1)...($0 + 1), of: new, track: track) }
                .joined(separator: "\n"))
    }

    /// The song isn't locked while the assistant thinks, so its first change may be meant for
    /// notes that aren't there any more.
    private func refuse(_ calls: [AssistantAnswer.Call], because old: Song, isNow new: Song) {
        let now =
            switch news(from: old, to: new) {
            case .nothing: "Everything you have read is still right."
            case .changedBars(let bars): "These bars are now:\n\(bars)"
            case .anotherSong: "The whole song is now:\n\(SongText.song(new, track: track))"
            }
        for call in calls {
            memory.messages.append(
                .result(
                    call: call.id,
                    text: "NOT DONE: the player has changed the song since you read it. \(now)\n"
                        + "Look again, then make your change."))
        }
    }

    private func hasChordNames(_ song: Song) -> Bool {
        song.tracks[track].measures.contains { measure in
            measure.voices.contains { $0.beats.contains { $0.chordName != nil } }
        }
    }

    // MARK: Sending

    private func send() async throws(AssistantProblem) -> AssistantAnswer {
        let request = try OpenAIFormat.request(
            memory.messages, tools: AssistantPrompt.tools, service: service, model: model)
        var waits = Self.pauses[...]
        while true {
            try stopIfAsked()
            let (data, status) = try await send(request)
            try stopIfAsked()
            if (200..<300).contains(status) {
                return try OpenAIFormat.answer(from: data, service: service)
            }
            let problem = OpenAIFormat.problem(
                status: status, data: data, service: service, model: model,
                tokens: tokensNeeded(request))
            guard case .busy = problem, let wait = waits.popFirst() else { throw problem }
            do { try await pause(wait) } catch { throw .stopped }
        }
    }

    private func send(
        _ request: URLRequest
    ) async throws(AssistantProblem) -> (data: Data, status: Int) {
        do {
            return try await connection.send(request)
        } catch {
            throw service.problem(for: error)
        }
    }

    /// In whole thousands, rounded up: the chat so far and the longest answer. In the experiments
    /// Soft Spot took 23,300 tokens before the answer.
    private func tokensNeeded(_ request: URLRequest) -> Int {
        let sent = Double(request.httpBody?.count ?? 0) / 1.55
        return Int((sent / 1000).rounded(.up)) * 1000 + OpenAIFormat.mostOutput(service)
    }
}
