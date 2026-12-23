import Foundation

/// Where PDFs go, remembered for all songs (S7.2): the folder last exported to, or chosen in the
/// settings.
@MainActor
final class ExportSetting {
    static let shared = ExportSetting(defaults: AppSettings.store)

    /// Posted (object: the setting) when it changes.
    static let didChange = Notification.Name("ExportSettingDidChange")

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var folder: URL? {
        get { defaults.string(forKey: "pdfFolder").map { URL(filePath: $0) } }
        set {
            guard newValue?.path != folder?.path else { return }
            defaults.set(newValue?.path, forKey: "pdfFolder")
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }
}
