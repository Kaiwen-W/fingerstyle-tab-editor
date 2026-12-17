import AppKit
import TabKit

/// Why a file couldn't be opened, worded for the alert. The file itself is never changed.
struct OpenFailure: Error, Equatable {
    enum Kind: Equatable, Sendable {
        /// Cut short or corrupted.
        case damaged
        /// Another Guitar Pro version, or not a Guitar Pro file at all.
        case notGuitarPro5
        /// Readable, but with nothing the app can show (e.g. only bass or drums).
        case noGuitarTrack
    }

    var fileURL: URL
    var kind: Kind
    /// The technical reason, shown under "Details".
    var details: String

    init(fileURL: URL, kind: Kind, details: String) {
        self.fileURL = fileURL
        self.kind = kind
        self.details = details
    }

    init(fileURL: URL, error: GP5Error) {
        let kind: Kind =
            switch error {
            case .unsupportedVersion: .notGuitarPro5
            default: .damaged
            }
        self.init(fileURL: fileURL, kind: kind, details: error.description)
    }

    var fileName: String { fileURL.lastPathComponent }

    /// Our failure, also when AppKit has wrapped it in its own "could not be opened" error.
    static func find(in error: Error) -> OpenFailure? {
        if let failure = error as? OpenFailure { return failure }
        guard let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? Error else {
            return nil
        }
        return find(in: underlying)
    }

    var title: String {
        switch kind {
        case .notGuitarPro5: "“\(fileName)” isn’t a Guitar Pro 5 file"
        case .damaged, .noGuitarTrack: "Can’t open “\(fileName)”"
        }
    }

    var message: String {
        switch kind {
        case .damaged:
            "The file looks damaged or cut short. Nothing was changed."
        case .notGuitarPro5:
            "Tab Editor opens files saved by Guitar Pro 5.00 or 5.10. Nothing was changed."
        case .noGuitarTrack:
            "It has no 6-string guitar track. Nothing was changed."
        }
    }
}

/// Used only if the standard system alert shows instead of ours.
extension OpenFailure: LocalizedError {
    var errorDescription: String? { title }
    var recoverySuggestion: String? { "\(message)\n\n\(details)" }
}

/// The alert for an `OpenFailure`: a plain message, the technical details folded away, and
/// OK / Show in Finder.
@MainActor
final class OpenFailureAlert: NSObject {
    let alert = NSAlert()
    let detailsButton = NSButton()
    let detailsText: NSTextField
    private let failure: OpenFailure
    private let accessory = FlippedView()
    private static let width: CGFloat = 230

    var isShowingDetails: Bool { !detailsText.isHidden }

    init(_ failure: OpenFailure) {
        self.failure = failure
        detailsText = NSTextField(wrappingLabelWithString: failure.details)
        super.init()
        alert.alertStyle = .warning
        alert.messageText = failure.title
        alert.informativeText = failure.message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Show in Finder")

        detailsButton.title = "Details"
        detailsButton.isBordered = false
        detailsButton.imagePosition = .imageLeading
        detailsButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailsButton.target = self
        detailsButton.action = #selector(toggleDetails)
        detailsText.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        detailsText.textColor = .secondaryLabelColor
        detailsText.isSelectable = true
        detailsText.isHidden = true
        accessory.addSubview(detailsButton)
        accessory.addSubview(detailsText)
        layOutDetails()
        alert.accessoryView = accessory
    }

    @objc func toggleDetails() {
        detailsText.isHidden.toggle()
        layOutDetails()
        alert.layout()
    }

    /// Shows the alert and waits; Show in Finder selects the file in a Finder window.
    func run() {
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([failure.fileURL])
        }
    }

    private func layOutDetails() {
        let symbol = isShowingDetails ? "chevron.down" : "chevron.right"
        detailsButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        // The alert places this view a little left of its message text; these insets line the
        // chevron and the details text up with the message (checked in screenshots).
        detailsButton.sizeToFit()
        detailsButton.frame.origin = NSPoint(x: 5, y: 0)
        var height = detailsButton.frame.height
        if isShowingDetails {
            let textWidth = Self.width - 3
            let bounds = NSRect(x: 0, y: 0, width: textWidth, height: .greatestFiniteMagnitude)
            let textHeight = ceil(detailsText.cell?.cellSize(forBounds: bounds).height ?? 0)
            detailsText.frame = NSRect(x: 3, y: height + 4, width: textWidth, height: textHeight)
            height = detailsText.frame.maxY
        }
        accessory.frame = NSRect(x: 0, y: 0, width: Self.width, height: height)
    }
}

/// Lays out top to bottom, the way the alert reads.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
