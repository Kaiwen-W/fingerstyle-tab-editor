/// Why there is no answer. In every case the song is as it was. It never holds the server's own
/// words: those can repeat part of the key.
public enum AssistantProblem: Error, Equatable, Sendable {
    case noInternet
    case keyRefused
    /// The Mac's Keychain has a key but didn't hand it over.
    case keyUnreadable
    /// The key works, but not for this.
    case keyNotAllowed
    case noCredit
    /// A limit the player set at OpenAI, which then stops answering.
    case spendingLimit
    /// The service's name, here and below.
    case busy(String)
    case tooSlow(String)
    case unreachable(String)
    case serverNotRunning(String)
    /// How many tokens the song and an answer need.
    case contextTooSmall(String, tokens: Int)
    case modelMissing(String, model: String)
    case noModels(String)
    case cutOff
    case tooManyRounds
    case stopped
    case unreadable(String)
    case failed(String, status: Int)
    case notThisMac
    case songChanged
    case alreadyAsking

    /// For the player.
    public var message: String {
        switch self {
        case .noInternet: "There's no internet connection."
        case .keyRefused: "OpenAI didn't accept this key. Check it in Settings."
        case .keyUnreadable:
            "The Mac's Keychain didn't give Tirando the key. Try again, and choose Allow."
        case .keyNotAllowed:
            "This key isn't allowed to do that. Give it more permissions at OpenAI, or make a new one."
        case .spendingLimit: "You've reached the spending limit set at OpenAI."
        case .noCredit: "Your OpenAI account has no credit left."
        case .busy(let name): "\(name) is busy. Try again in a minute."
        case .tooSlow(let name): "\(name) took too long to answer."
        case .unreachable(let name): "\(name) couldn't be reached. Try again."
        case .serverNotRunning(let name):
            "\(name) isn't answering. Open it and start its server."
        case .contextTooSmall(let name, let tokens):
            "This song needs about \(tokens / 1000),000 tokens of context. Set it higher in \(name)."
        case .modelMissing(let name, let model):
            name == AssistantService.openAIName
                ? "\(name) doesn't have the model \(model) for this key. Choose another in Settings."
                : "\(name) doesn't have the model \(model). Choose another in Settings."
        case .noModels(let name):
            name == AssistantService.openAIName
                ? "This key has no model that Tirando can use."
                : "\(name) has no model yet. Download one there first."
        case .cutOff:
            "The answer was cut off, so nothing was changed. Try again, or ask for less at once."
        case .tooManyRounds:
            "This took too many tries, so nothing was changed. Try asking in another way."
        case .stopped: "Stopped. Nothing was changed."
        case .unreadable(let name): "\(name)'s answer couldn't be read. Try again."
        case .failed(let name, let status): "\(name) couldn't answer (error \(status))."
        case .notThisMac:
            "This has to be an address on this Mac, such as http://localhost:1234."
        case .songChanged: "The song has changed since. Ask again."
        case .alreadyAsking: "Wait for the answer, or stop it first."
        }
    }
}
