import AppKit
import TabKit

/// The area right of the sidebar. For now it holds the song header (title, artist, tempo,
/// tuning); the tab is drawn below it from S2.2.
final class ScoreViewController: NSViewController {
    let titleLabel = NSTextField(labelWithString: "")
    let bylineLabel = NSTextField(labelWithString: "")
    let tempoLabel = NSTextField(labelWithString: "")
    let tuningLabel = NSTextField(labelWithString: "")
    private let overview: SongOverview

    init(overview: SongOverview) {
        self.overview = overview
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        titleLabel.stringValue = overview.title
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bylineLabel.stringValue = overview.byline
        bylineLabel.font = .systemFont(ofSize: 12)
        bylineLabel.textColor = .secondaryLabelColor
        bylineLabel.lineBreakMode = .byTruncatingTail
        bylineLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tempoLabel.stringValue = overview.tempo
        tempoLabel.font = .systemFont(ofSize: 11)
        tuningLabel.stringValue = overview.guitarTracks.first?.tuningLine ?? ""
        tuningLabel.font = .systemFont(ofSize: 11)
        tuningLabel.textColor = .secondaryLabelColor
        let separator = NSBox()
        separator.boxType = .separator

        let view = PaperView()
        for subview in [titleLabel, bylineLabel, tempoLabel, tuningLabel, separator] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            bylineLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            bylineLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            tuningLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
            tuningLabel.lastBaselineAnchor.constraint(equalTo: bylineLabel.lastBaselineAnchor),
            tempoLabel.trailingAnchor.constraint(equalTo: tuningLabel.trailingAnchor),
            tempoLabel.bottomAnchor.constraint(equalTo: tuningLabel.topAnchor, constant: -3),
            titleLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: tempoLabel.leadingAnchor, constant: -16),
            bylineLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: tuningLabel.leadingAnchor, constant: -16),
            separator.topAnchor.constraint(equalTo: bylineLabel.bottomAnchor, constant: 12),
            separator.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: tuningLabel.trailingAnchor),
        ])
        self.view = view
    }

    /// Shows the tuning of the chosen guitar track.
    func show(_ track: SongOverview.GuitarTrack) {
        tuningLabel.stringValue = track.tuningLine
    }
}

/// The page background: white in light mode, dark in dark mode.
private final class PaperView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
    }
}
