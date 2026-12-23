import Foundation
import TabRender

/// Display preferences shared by all song windows. The GP5 song stays unchanged.
@MainActor
final class TechniqueSetting {
    static let shared = TechniqueSetting(defaults: .standard)
    static let didChange = Notification.Name("TechniqueSettingDidChange")

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var boxedHits: Bool {
        get { defaults.bool(forKey: "boxedHits") }
        set { set(newValue, for: "boxedHits") }
    }

    var showTabFingering: Bool {
        get { defaults.bool(forKey: "showTabFingering") }
        set { set(newValue, for: "showTabFingering") }
    }

    /// The staff above the tab.
    var showStaff: Bool {
        get { defaults.bool(forKey: "showStaff") }
        set { set(newValue, for: "showStaff") }
    }

    var style: TabStyle {
        var style = TabStyle.standard
        style.boxedHits = boxedHits
        style.showTabFingering = showTabFingering
        style.showNotation = showStaff
        return style
    }

    private func set(_ value: Bool, for key: String) {
        guard defaults.bool(forKey: key) != value else { return }
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
