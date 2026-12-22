import AppKit
import TabKit

/// Down the left of the song window: the track picker, the song's sections with their bar
/// numbers, and a one-line summary. Clicking a section jumps there; as the tab scrolls, the
/// section at the top is selected.
final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let trackPopUp = NSPopUpButton()
    let trackDetail = NSTextField(wrappingLabelWithString: "")
    /// Over the tuning line: opens the tuning box.
    let tuningButton = TuningLineButton()
    var onTuning: (() -> Void)?
    let sectionsTable = NSTableView()
    let noSectionsLabel = NSTextField(labelWithString: "No sections in this song")
    let summary = NSTextField(wrappingLabelWithString: "")
    /// Called when another guitar track is chosen.
    /// Returns false when the track can't be left yet.
    var onTrackChange: ((SongOverview.GuitarTrack) -> Bool)?
    /// Called with a section's first bar (0-based) when it's clicked or chosen with the keyboard.
    var onSectionChosen: ((Int) -> Void)?
    /// True while the list follows the scroll, so that doesn't count as choosing a section.
    private var isFollowingScroll = false

    private var overview: SongOverview
    private let sectionsScroll = NSScrollView()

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
        show(overview.guitarTracks.first)
        tuningButton.target = self
        tuningButton.action = #selector(tuningClicked)
        summary.stringValue = overview.summary
        for label in [trackDetail, summary, noSectionsLabel] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
        }

        sectionsTable.addTableColumn(NSTableColumn(identifier: .init("section")))
        sectionsTable.headerView = nil
        sectionsTable.style = .sourceList
        sectionsTable.selectionHighlightStyle = .none  // SectionRowView draws it
        sectionsTable.rowHeight = 24
        sectionsTable.dataSource = self
        sectionsTable.delegate = self
        sectionsTable.target = self
        sectionsTable.action = #selector(sectionClicked)
        sectionsTable.reloadData()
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
            trackHeading, trackPopUp, trackDetail, tuningButton, sectionsHeading,
            sectionsScroll, noSectionsLabel, summary,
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
            tuningButton.topAnchor.constraint(equalTo: trackDetail.topAnchor, constant: -3),
            tuningButton.bottomAnchor.constraint(equalTo: trackDetail.bottomAnchor, constant: 3),
            tuningButton.leadingAnchor.constraint(equalTo: trackDetail.leadingAnchor, constant: -5),
            tuningButton.trailingAnchor.constraint(
                equalTo: trackDetail.trailingAnchor, constant: 5),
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

    private var shownTrack = 0

    @objc private func trackChosen() {
        let track = overview.guitarTracks[trackPopUp.indexOfSelectedItem]
        guard onTrackChange?(track) != false else {
            trackPopUp.selectItem(at: shownTrack)
            return
        }
        shownTrack = trackPopUp.indexOfSelectedItem
        show(track)
    }

    private func show(_ track: SongOverview.GuitarTrack?) {
        trackDetail.stringValue = track?.detail ?? ""
        tuningButton.setAccessibilityValue(trackDetail.stringValue)
        tuningButton.isHidden = track == nil
    }

    @objc private func tuningClicked() { onTuning?() }

    private static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        return label
    }

    /// The song's bars or tuning changed: sections may have moved or gone, and the summary with
    /// them.
    func update(_ overview: SongOverview) {
        self.overview = overview
        summary.stringValue = overview.summary
        if overview.guitarTracks.indices.contains(trackPopUp.indexOfSelectedItem) {
            show(overview.guitarTracks[trackPopUp.indexOfSelectedItem])
        }
        isFollowingScroll = true
        sectionsTable.reloadData()
        isFollowingScroll = false
        sectionsScroll.isHidden = overview.sections.isEmpty
        noSectionsLabel.isHidden = !overview.sections.isEmpty
    }

    // MARK: Section list

    /// Selects the section that `bar` (0-based) belongs to, without jumping.
    func showSection(containingBar bar: Int) {
        guard let row = overview.sections.lastIndex(where: { $0.bar - 1 <= bar }),
            row != sectionsTable.selectedRow
        else { return }
        isFollowingScroll = true
        sectionsTable.selectRowIndexes([row], byExtendingSelection: false)
        sectionsTable.scrollRowToVisible(row)
        isFollowingScroll = false
    }

    /// A click jumps even to the section that is already selected.
    @objc private func sectionClicked() {
        let row = sectionsTable.clickedRow
        guard overview.sections.indices.contains(row) else { return }
        onSectionChosen?(overview.sections[row].bar - 1)
    }

    /// Arrow keys (and code) choose a section; clicks are handled by `sectionClicked`.
    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sectionsTable.selectedRow
        let isClick = [.leftMouseDown, .leftMouseUp].contains(NSApp.currentEvent?.type)
        guard !isFollowingScroll, !isClick, overview.sections.indices.contains(row) else { return }
        onSectionChosen?(overview.sections[row].bar - 1)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        overview.sections.count
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SectionRowView()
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

/// Marks the section you're in with a quiet grey (the system's colour for a selection that isn't
/// focused), as in the mockup. AppKit's own sidebar highlight is switched off: it is a material
/// that comes out black when the window is drawn into a picture.
final class SectionRowView: NSTableRowView {
    override var isSelected: Bool {
        didSet { needsDisplay = true }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard isSelected else { return }
        NSColor.unemphasizedSelectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 6, yRadius: 6).fill()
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
