import Foundation
import TabKit

/// Who answers the player's questions.
enum AssistantProvider: String, CaseIterable {
    case openAI
    case thisMac

    var title: String {
        switch self {
        case .openAI: "OpenAI"
        case .thisMac: "This Mac"
        }
    }
}

/// Settings › AI, remembered for all songs (S9.5). The key itself goes to the key store and never
/// into the preferences.
@MainActor
final class AssistantSetting {
    static let shared = AssistantSetting(defaults: AppSettings.store, keys: AppSettings.keys)

    /// Posted (object: the setting) when it changes.
    static let didChange = Notification.Name("AssistantSettingDidChange")

    private let defaults: UserDefaults
    private let keys: any KeyStore

    init(defaults: UserDefaults, keys: any KeyStore) {
        self.defaults = defaults
        self.keys = keys
    }

    /// nil until the player has chosen.
    var provider: AssistantProvider? {
        get {
            defaults.string(forKey: "assistantProvider").flatMap(AssistantProvider.init(rawValue:))
        }
        set {
            guard newValue != provider else { return }
            defaults.set(newValue?.rawValue, forKey: "assistantProvider")
            tell()
        }
    }

    /// Of the server on this Mac.
    var address: String {
        get { defaults.string(forKey: "assistantAddress") ?? LocalAddress.lmStudio.text }
        set {
            guard newValue != address else { return }
            defaults.set(newValue, forKey: "assistantAddress")
            tell()
        }
    }

    // MARK: Models

    /// As listed at the last check.
    func models(for provider: AssistantProvider) -> [AssistantModel] {
        (defaults.stringArray(forKey: "assistantModels-\(provider.rawValue)") ?? [])
            .map(AssistantModel.init(id:))
    }

    func model(for provider: AssistantProvider) -> AssistantModel? {
        defaults.string(forKey: "assistantModel-\(provider.rawValue)")
            .map(AssistantModel.init(id:))
    }

    func choose(_ model: AssistantModel, for provider: AssistantProvider) {
        guard model != self.model(for: provider) else { return }
        defaults.set(model.id, forKey: "assistantModel-\(provider.rawValue)")
        tell()
    }

    /// The model chosen before stays, if it is still there.
    func setModels(_ models: [AssistantModel], for provider: AssistantProvider) {
        let chosen =
            model(for: provider).flatMap { models.contains($0) ? $0 : nil }
            ?? AssistantModel.preferred(in: models)
        defaults.set(models.map(\.id), forKey: "assistantModels-\(provider.rawValue)")
        defaults.set(chosen?.id, forKey: "assistantModel-\(provider.rawValue)")
        tell()
    }

    // MARK: The key

    var hasKey: Bool { keys.hasKey }

    /// For the question being sent.
    func key() async throws -> String { try await keys.read() }

    func saveKey(_ key: String) throws {
        try keys.save(key)
        tell()
    }

    /// Its models go with it.
    func removeKey() throws {
        try keys.remove()
        setModels([], for: .openAI)
    }

    private func tell() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
