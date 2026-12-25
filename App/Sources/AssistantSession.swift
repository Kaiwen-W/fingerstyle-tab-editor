import Foundation
import TabKit

/// The chat about one open song (S9.6). It only ever reads the song. The key stays in memory from
/// the first question until the settings change or the song closes.
@MainActor
final class AssistantSession {
    struct Exchange: Equatable {
        enum State: Equatable {
            case thinking
            case answered(String, notes: [String])
            case problem(AssistantProblem)
        }

        let question: String
        var place: AssistantConversation.Place
        var state: State
    }

    /// The song as it is when a question is sent.
    struct Context {
        var song: Song
        var track: Int
        var place: AssistantConversation.Place
    }

    /// Who the chat is with, and about which track; with another one it starts afresh.
    private struct Partner: Equatable {
        var service: AssistantService
        var model: AssistantModel
        var track: Int
    }

    private(set) var exchanges: [Exchange] = []
    /// Used by this chat, answers that failed included.
    private(set) var tokens = 0
    /// Someone has been chosen to answer, with a model and, for OpenAI, a key.
    private(set) var isSetUp = false
    private(set) var asking: Task<Void, Never>?
    var onChange: (() -> Void)?

    private let setting: AssistantSetting
    private let connect: (AssistantService) -> any AssistantConnection
    private var partner: Partner?
    private var conversation: AssistantConversation?
    /// Read once, as the Mac may ask the player each time.
    private var service: AssistantService?
    /// Counts what makes an answer that is on its way unwanted: Stop, New Chat, closing.
    private var turn = 0
    private var hasLooked = false
    /// Counts changes in the settings.
    private var settingsAge = 0

    init(
        setting: AssistantSetting = .shared,
        connect: @escaping (AssistantService) -> any AssistantConnection = {
            OnlineConnection(to: $0)
        }
    ) {
        self.setting = setting
        self.connect = connect
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingChanged), name: AssistantSetting.didChange,
            object: setting)
    }

    var isThinking: Bool { exchanges.last?.state == .thinking }

    /// "GPT-6.2 Sol", "qwen/qwen4-35b-a3b · on this Mac".
    var modelLine: String {
        guard let provider = setting.provider, let model = setting.model(for: provider) else {
            return ""
        }
        return provider == .thisMac ? "\(model.name) · on this Mac" : model.name
    }

    /// Once, when Ask is first shown: a song that never asks never looks for a key.
    func lookAtSettings() {
        guard !hasLooked else { return }
        settingChanged()
    }

    @objc private func settingChanged() {
        hasLooked = true
        service = nil
        settingsAge += 1
        isSetUp =
            switch setting.provider {
            case .openAI: setting.model(for: .openAI) != nil && setting.hasKey
            case .thisMac: setting.model(for: .thisMac) != nil
            case nil: false
            }
        onChange?()
    }

    // MARK: Asking

    func ask(_ question: String, _ context: Context) {
        guard !isThinking, isSetUp else { return }
        exchanges.append(Exchange(question: question, place: context.place, state: .thinking))
        send(context)
    }

    /// The last question again, about the bars it was asked about.
    func tryAgain(_ context: Context) {
        guard case .problem? = exchanges.last?.state, isSetUp, let last = exchanges.indices.last
        else { return }
        var context = context
        context.place = Self.place(exchanges[last].place, in: context.song)
        exchanges[last].place = context.place
        exchanges[last].state = .thinking
        send(context)
    }

    /// Bars may have been deleted since.
    private static func place(
        _ place: AssistantConversation.Place, in song: Song
    ) -> AssistantConversation.Place {
        let last = max(0, song.measureHeaders.count - 1)
        return switch place {
        case .cursor(let bar): .cursor(bar: min(bar, last))
        case .selection(let bars):
            .selection(min(bars.lowerBound, last)...min(bars.upperBound, last))
        case .wholeSong: .wholeSong
        }
    }

    /// Shows at once; the request ends as soon as it can.
    func stop() {
        guard isThinking else { return }
        finish(.problem(.stopped))
        end()
        onChange?()
    }

    func startNewChat() {
        end()
        exchanges = []
        tokens = 0
        (conversation, partner) = (nil, nil)
        onChange?()
    }

    /// The song's window closed.
    func close() {
        startNewChat()
        service = nil
        isSetUp = false
        onChange = nil
        NotificationCenter.default.removeObserver(self)
    }

    private func end() {
        turn += 1
        asking?.cancel()
    }

    private func finish(_ state: Exchange.State) {
        guard let last = exchanges.indices.last else { return }
        exchanges[last].state = state
    }

    private func send(_ context: Context) {
        turn += 1
        let (own, earlier, question) = (turn, asking, exchanges.last?.question ?? "")
        asking = Task { [weak self] in
            await earlier?.value  // one that was stopped may still be ending
            await self?.answer(question, context, turn: own)
        }
        onChange?()
    }

    private func answer(_ question: String, _ context: Context, turn own: Int) async {
        guard turn == own else { return }
        let state: Exchange.State
        var used: (before: Int, chat: AssistantConversation)?
        do throws(AssistantProblem) {
            let (chat, isAfresh) = try await conversation(for: context, turn: own)
            used = (await chat.usage.total, chat)
            var reply = try await chat.ask(question, about: context.place, song: context.song)
            if reply.proposal != nil {
                await chat.decide(.discarded)
                reply.notes.insert(
                    "Tirando can't change songs from here yet, so this change wasn't made.", at: 0)
            }
            if isAfresh, let name = partner?.model.name {
                reply.notes.insert(
                    "\(name) starts afresh here and hasn't seen the chat above.", at: 0)
            }
            state = .answered(reply.said, notes: reply.notes)
        } catch {
            state = .problem(error)
        }
        let spent = if let used { await used.chat.usage.total - used.before } else { 0 }
        guard turn == own else {
            // Stopped: what it had used by then still belongs to this chat.
            if let used, used.chat === conversation {
                tokens += spent
                onChange?()
            }
            return
        }
        tokens += spent
        finish(state)
        onChange?()
    }

    /// The chat so far, or a new one when someone else answers now or the track is another.
    /// `isAfresh`: there are answers above that the new one hasn't seen.
    private func conversation(
        for context: Context, turn own: Int
    ) async throws(AssistantProblem) -> (AssistantConversation, isAfresh: Bool) {
        let service = try await currentService()
        guard turn == own else { throw .stopped }
        guard let provider = setting.provider, let model = setting.model(for: provider) else {
            throw .stopped
        }
        let now = Partner(service: service, model: model, track: context.track)
        if let conversation, now == partner { return (conversation, false) }
        let chat = AssistantConversation(
            track: context.track, service: service, model: model.id, connection: connect(service))
        (conversation, partner) = (chat, now)
        let hasAnswers = exchanges.contains {
            if case .answered = $0.state { true } else { false }
        }
        return (chat, hasAnswers)
    }

    private func currentService() async throws(AssistantProblem) -> AssistantService {
        if let service { return service }
        let age = settingsAge
        let new: AssistantService
        switch setting.provider {
        case .openAI:
            do { new = .openAI(AssistantKey(try await setting.key())) } catch {
                throw .keyUnreadable
            }
        case .thisMac: new = .thisMac(try LocalAddress(setting.address))
        case nil: throw .stopped
        }
        if age == settingsAge { service = new }
        return new
    }
}
