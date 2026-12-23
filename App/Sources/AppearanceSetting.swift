import AppKit

/// How the app looks (S7.4), in the order of View › Appearance.
enum AppearanceStyle: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Nil follows the Mac.
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// One setting for the whole app, remembered between launches.
@MainActor
final class AppearanceSetting {
    static let shared = AppearanceSetting(defaults: AppSettings.store)
    /// Posted (object: the setting) when it changes.
    static let didChange = Notification.Name("AppearanceSettingDidChange")

    private static let key = "appearance"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var style: AppearanceStyle {
        get { defaults.string(forKey: Self.key).flatMap(AppearanceStyle.init) ?? .system }
        set {
            guard newValue != style else { return }
            defaults.set(newValue.rawValue, forKey: Self.key)
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }
}
