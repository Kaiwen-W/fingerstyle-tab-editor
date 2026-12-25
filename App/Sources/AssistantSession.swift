import Foundation
import TabKit

/// The chat about one open song (S9.6), with the edits it made on copies (S9.7). It only ever
/// reads the song: Keep gives an edit to the window, which puts it in. The key stays in memory
/// from the first question until the settings change or the song closes.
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
        /// When the answer changed something.
        var edit: Edit?
    }

    /// A change to a copy of the song, and what became of it.
    struct Edit: Equatable {
        enum Outcome: Equatable {
            case waiting, kept, discarded
            /// The next answer went on from it.
            case replaced
        }

        let proposal: AssistantProposal
        /// The track it is about.
        let track: Int
        var outcome = Outcome.waiting

        /// "Bars 2–6: 13 bass notes ring longer, by up to 2½ beats".
        var summary: String {
            let words = proposal.changes.words
            let rest = words.count - 1
            return (words.first ?? "")
                + (rest > 0 ? ", and \(rest) more \(rest == 1 ? "change" : "changes")" : "")
        }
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
    /// The assistant is changing a copy, so the song has to stay as it is.
    private(set) var isPreparing = false
    /// For the panel, and for the tab.
    var onChange: (() -> Void)?
    var onEditChange: (() -> Void)?
    /// Locks the tab, and gives the song as it is then.
    var onPrepare: (() -> Song?)?

    private let setting: AssistantSetting
    private let connect: (AssistantService) -> any AssistantConnection
    private var partner: Partner?
    private var conversation: AssistantConversation?
    /// Read once, as the Mac may ask the player each time.
    private var service: AssistantService?
    /// Counts what makes an answer that is on its way unwanted: Stop, New Chat, closing.
    private var turn = 0
    private var hasLooked = false
    /// The exchange whose edit is looked at again (S9.8).
    private var lookedAt: Int?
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

    /// The edit that waits for Keep or Discard.
    var waitingEdit: Edit? { waitingIndex.flatMap { exchanges[$0].edit } }
    /// The edit in the tab's place: one that is looked at again, or the one that waits.
    var shownEdit: Edit? { shownIndex.flatMap { exchanges[$0].edit } }
    var shownIndex: Int? { lookedAt ?? waitingIndex }
    private var waitingIndex: Int? { exchanges.lastIndex { $0.edit?.outcome == .waiting } }

    private func changed() {
        onChange?()
        onEditChange?()
    }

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
        end()
        finish(.problem(.stopped))
        changed()
    }

    func startNewChat() {
        end()
        exchanges = []
        lookedAt = nil
        tokens = 0
        (conversation, partner) = (nil, nil)
        changed()
    }

    /// The song's window closed.
    func close() {
        startNewChat()
        service = nil
        isSetUp = false
        (onChange, onEditChange, onPrepare) = (nil, nil, nil)
        NotificationCenter.default.removeObserver(self)
    }

    private func end() {
        turn += 1
        isPreparing = false
        asking?.cancel()
    }

    private func finish(_ state: Exchange.State) {
        isPreparing = false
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
        changed()
    }

    private func answer(_ question: String, _ context: Context, turn own: Int) async {
        guard turn == own else { return }
        let state: Exchange.State
        var edit: Edit?
        var used: (before: Int, chat: AssistantConversation)?
        do throws(AssistantProblem) {
            let (chat, isAfresh) = try await conversation(for: context, turn: own)
            used = (await chat.usage.total, chat)
            var reply = try await chat.ask(
                question, about: context.place, song: context.song,
                startEditing: { [weak self] in
                    await self?.prepare(context.song, turn: own) ?? context.song
                })
            let stillWaits = await chat.waiting != nil
            if turn == own, reply.proposal != nil {
                decide(.replaced)
            } else if turn == own, !isAfresh, !stillWaits {
                decide(.discarded)  // the song has changed since, or it was taken back
            }
            edit = reply.proposal.map { Edit(proposal: $0, track: context.track) }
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
                changed()
            }
            return
        }
        tokens += spent
        if let last = exchanges.indices.last { exchanges[last].edit = edit }
        if edit != nil { lookedAt = nil }  // the new one is shown
        finish(state)
        changed()
    }

    /// The first tool call: from here until the answer the song stays as it is.
    private func prepare(_ song: Song, turn own: Int) -> Song {
        guard turn == own else { return song }  // stopped
        isPreparing = true
        let now = onPrepare?() ?? song
        changed()
        return now
    }

    // MARK: Keep and Discard

    /// The edit to put in, once; nil when it can't be: `song` isn't the one it was made for, or an
    /// answer is on its way.
    func keep(in song: Song) -> Edit? {
        guard !isThinking, lookedAt == nil, let edit = waitingEdit,
            edit.proposal.problem(keepingIn: song) == nil
        else { return nil }
        tell(.kept)
        return edit
    }

    func discard() {
        guard !isThinking, lookedAt == nil, waitingEdit != nil else { return }
        tell(.discarded)
    }

    /// Shows an edit of this chat again, whatever became of it.
    func look(at index: Int) {
        guard exchanges.indices.contains(index), exchanges[index].edit != nil else { return }
        lookedAt = index == waitingIndex ? nil : index
        changed()
    }

    /// Back to the edit that waits, or to the tab.
    func stopLooking() {
        guard lookedAt != nil else { return }
        lookedAt = nil
        changed()
    }

    /// The assistant hears of it with the next question.
    private func tell(_ state: AssistantProposal.State) {
        decide(state == .kept ? .kept : .discarded)
        let (earlier, chat) = (asking, conversation)
        asking = Task {
            await earlier?.value
            await chat?.decide(state)
        }
        changed()
    }

    private func decide(_ outcome: Edit.Outcome) {
        guard let waitingIndex else { return }
        exchanges[waitingIndex].edit?.outcome = outcome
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
