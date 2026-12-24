import Foundation
import TabRender

/// Display preferences shared by all song windows. The GP5 song stays unchanged.
@MainActor
final class TechniqueSetting {
    static let shared = TechniqueSetting(defaults: AppSettings.store)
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

    /// How the hits on the guitar are drawn (S8.3); letters until changed.
    var hitLook: HitLook {
        get { defaults.string(forKey: "hitLook").flatMap(HitLook.init) ?? .letters }
        set {
            guard newValue != hitLook else { return }
            defaults.set(newValue.rawValue, forKey: "hitLook")
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    /// The staff above the tab.
    var showStaff: Bool {
        get { defaults.bool(forKey: "showStaff") }
        set { set(newValue, for: "showStaff") }
    }

    /// The dynamic letters (S8.1); on until turned off.
    var showDynamics: Bool {
        get { defaults.object(forKey: "showDynamics") as? Bool ?? true }
        set {
            guard newValue != showDynamics else { return }
            defaults.set(newValue, forKey: "showDynamics")
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    /// New sections run on in the same line instead of starting on a new one (S7.3).
    var sectionsRunOn: Bool {
        get { defaults.bool(forKey: "sectionsRunOn") }
        set { set(newValue, for: "sectionsRunOn") }
    }

    var style: TabStyle {
        var style = TabStyle.standard
        style.boxedHits = boxedHits
        style.hitLook = hitLook
        style.showTabFingering = showTabFingering
        style.showDynamics = showDynamics
        style.showNotation = showStaff
        style.sectionsStartLines = !sectionsRunOn
        return style
    }

    private func set(_ value: Bool, for key: String) {
        guard defaults.bool(forKey: key) != value else { return }
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
