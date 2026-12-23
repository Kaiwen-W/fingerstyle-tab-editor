import Foundation
import TabRender

/// The rhythm style every song window uses: one setting for all songs, remembered by the app
/// between launches (never written into .gp5 files). Melody above, thumb below until changed.
@MainActor
final class RhythmSetting {
    static let shared = RhythmSetting(defaults: AppSettings.store)
    /// Posted (object: the setting) when the style changes, so every open window follows.
    static let didChange = Notification.Name("RhythmSettingDidChange")

    private static let key = "rhythmStyle"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var style: RhythmStyle {
        get { defaults.string(forKey: Self.key).flatMap(RhythmStyle.init) ?? .aboveAndBelow }
        set {
            guard newValue != style else { return }
            defaults.set(newValue.rawValue, forKey: Self.key)
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }
}
