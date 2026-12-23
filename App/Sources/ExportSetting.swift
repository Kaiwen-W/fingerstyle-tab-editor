import Foundation

/// How the last PDF started its new sections and where it went, remembered for all songs (S7.2).
/// Set only when a PDF has been exported.
@MainActor
final class ExportSetting {
    static let shared = ExportSetting(defaults: .standard)

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The folder last exported to.
    var folder: URL? {
        get { defaults.string(forKey: "pdfFolder").map { URL(filePath: $0) } }
        set { defaults.set(newValue?.path, forKey: "pdfFolder") }
    }

    /// New sections run on in the same line instead of starting on a new one.
    var sectionsRunOn: Bool {
        get { defaults.bool(forKey: "pdfSectionsRunOn") }
        set { defaults.set(newValue, forKey: "pdfSectionsRunOn") }
    }
}
