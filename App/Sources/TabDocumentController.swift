import AppKit

/// The app's document controller (the first one made becomes `NSDocumentController.shared`).
/// Shows our alert for files that can't be opened, and reports each song that opens.
final class TabDocumentController: NSDocumentController {
    /// Called after a song opens, e.g. to close the Recent window.
    var onDocumentAdded: (() -> Void)?

    /// Unsaved changes are kept every 15 seconds in macOS's Autosave Information folder (never in
    /// the song's file), so they come back after an unexpected quit.
    override init() {
        super.init()
        autosavingDelay = 15
    }

    required init?(coder: NSCoder) { nil }

    override func addDocument(_ document: NSDocument) {
        super.addDocument(document)
        onDocumentAdded?()
    }

    /// File › Open, Open Recent and Finder all end up here when opening fails.
    override func presentError(_ error: Error) -> Bool {
        guard let failure = OpenFailure.find(in: error) else { return super.presentError(error) }
        OpenFailureAlert(failure).run()
        return false
    }

    /// Opens a song, showing the alert if it can't be opened.
    static func open(_ url: URL) {
        Task {
            do {
                _ = try await NSDocumentController.shared.openDocument(
                    withContentsOf: url, display: true)
            } catch {
                NSDocumentController.shared.presentError(error)
            }
        }
    }
}
