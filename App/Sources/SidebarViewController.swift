import AppKit
import TabKit

/// Down the left of the song window: the track picker, the song's sections with their bar
/// numbers, and a one-line summary. (Clicking a section jumps there once the tab is drawn, S2.2.)
final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let trackPopUp = NSPopUpButton()
    let trackDetail = NSTextField(wrappingLabelWithString: "")
    let sectionsTable = NSTableView()
    let noSectionsLabel = NSTextField(labelWithString: "No sections in this song")
    let summary = NSTextField(wrappingLabelWithString: "")
    /// Called when another guitar track is chosen.
    var onTrackChange: ((SongOverview.GuitarTrack) -> Void)?

    private let overview: SongOverview

    init(overview: SongOverview) {
        self.overview = overview
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        // Menu items rather than addItems(withTitles:), which merges tracks with the same name.
        for track in overview.guitarTracks {
            trackPopUp.menu?.addItem(withTitle: track.name, action: nil, keyEquivalent: "")
        }
        trackPopUp.target = self
        trackPopUp.action = #selector(trackChosen)
        trackDetail.stringValue = overview.guitarTracks.first?.detail ?? ""
        summary.stringValue = overview.summary
        for label in [trackDetail, summary, noSectionsLabel] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
        }

        sectionsTable.addTableColumn(NSTableColumn(identifier: .init("section")))
        sectionsTable.headerView = nil
        sectionsTable.style = .sourceList
        sectionsTable.rowHeight = 24
        sectionsTable.dataSource = self
        sectionsTable.delegate = self
        sectionsTable.reloadData()
        let sectionsScroll = NSScrollView()
        sectionsScroll.documentView = sectionsTable
        sectionsScroll.drawsBackground = false
        sectionsScroll.hasVerticalScroller = true
        sectionsScroll.autohidesScrollers = true
        sectionsScroll.isHidden = overview.sections.isEmpty
        noSectionsLabel.isHidden = !overview.sections.isEmpty

        let trackHeading = Self.heading("Track")
        let sectionsHeading = Self.heading("Sections")
        let view = NSView()
        for subview in [
            trackHeading, trackPopUp, trackDetail, sectionsHeading, sectionsScroll,
            noSectionsLabel, summary,
        ] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            trackHeading.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            trackHeading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            trackPopUp.topAnchor.constraint(equalTo: trackHeading.bottomAnchor, constant: 6),
            trackPopUp.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            trackPopUp.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            trackDetail.topAnchor.constraint(equalTo: trackPopUp.bottomAnchor, constant: 5),
            trackDetail.leadingAnchor.constraint(equalTo: trackHeading.leadingAnchor),
            trackDetail.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            sectionsHeading.topAnchor.constraint(equalTo: trackDetail.bottomAnchor, constant: 18),
            sectionsHeading.leadingAnchor.constraint(equalTo: trackHeading.leadingAnchor),
            sectionsScroll.topAnchor.constraint(equalTo: sectionsHeading.bottomAnchor, constant: 4),
            sectionsScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sectionsScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            noSectionsLabel.topAnchor.constraint(
                equalTo: sectionsHeading.bottomAnchor, constant: 6),
            noSectionsLabel.leadingAnchor.constraint(equalTo: trackHeading.leadingAnchor),
            summary.topAnchor.constraint(equalTo: sectionsScroll.bottomAnchor, constant: 8),
            summary.leadingAnchor.constraint(equalTo: trackHeading.leadingAnchor),
            summary.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            summary.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
        ])
        self.view = view
    }

    @objc private func trackChosen() {
        let track = overview.guitarTracks[trackPopUp.indexOfSelectedItem]
        trackDetail.stringValue = track.detail
        onTrackChange?(track)
    }

    private static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    // MARK: Section list

    func numberOfRows(in tableView: NSTableView) -> Int {
        overview.sections.count
    }

    func tableView(
        _ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int
    ) -> NSView? {
        let cell =
            tableView.makeView(withIdentifier: SectionCellView.identifier, owner: nil)
            as? SectionCellView ?? SectionCellView()
        let section = overview.sections[row]
        cell.nameLabel.stringValue = section.name
        cell.barLabel.stringValue = "bar \(section.bar)"
        return cell
    }
}

/// One row of the section list: the name on the left, its bar number on the right.
final class SectionCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SectionCell")
    let nameLabel = NSTextField(labelWithString: "")
    let barLabel = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        textField = nameLabel
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        barLabel.font = .systemFont(ofSize: 11)
        barLabel.textColor = .secondaryLabelColor
        for label in [nameLabel, barLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            barLabel.leadingAnchor.constraint(
                greaterThanOrEqualTo: nameLabel.trailingAnchor, constant: 8),
            barLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            barLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }
}
