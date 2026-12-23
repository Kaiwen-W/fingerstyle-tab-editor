import Foundation

/// How bars that don't add up to their time signature are shown (S3.4, looks A and C).
enum BarLengthStyle: String, CaseIterable {
    /// A soft tint over the bar, with words above it.
    case quiet
    /// A ruler over the cursor's bar; small marks at other bars.
    case ruler

    /// As in View › Bar Lengths.
    var title: String {
        switch self {
        case .quiet: "Quiet"
        case .ruler: "Beat Ruler"
        }
    }
}

/// The style every song window uses: one setting for all songs, remembered by the app between
/// launches (never written into .gp5 files). Quiet until changed.
@MainActor
final class BarLengthSetting {
    static let shared = BarLengthSetting(defaults: AppSettings.store)
    /// Posted (object: the setting) when the style changes, so every open window follows.
    static let didChange = Notification.Name("BarLengthSettingDidChange")

    private static let key = "barLengthStyle"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var style: BarLengthStyle {
        get { defaults.string(forKey: Self.key).flatMap(BarLengthStyle.init) ?? .quiet }
        set {
            guard newValue != style else { return }
            defaults.set(newValue.rawValue, forKey: Self.key)
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }
}
