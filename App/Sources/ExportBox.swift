import AppKit
import TabKit
import TabRender
import UniformTypeIdentifiers

/// The box File › Export as PDF… opens over the song's window (S7.2, look A): the pages as they
/// will be on the left, the choices for this PDF on the right. It only shows and asks; saving is
/// `DocumentWindowController`'s.
@MainActor
final class ExportBox: NSObject {
    /// What the PDF is made from, as it was when the box opened.
    struct Source {
        var song: Song
        var track: Int
        /// Stands in for a missing title.
        var fileName: String
        /// As the window is; the box's two choices replace `showNotation` and
        /// `sectionsStartLines`.
        var style: TabStyle
        var rhythm: RhythmStyle
    }

    private static let previewSize = NSSize(width: 300, height: 425)

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 630, height: 560), styleMask: [.titled],
        backing: .buffered, defer: true)
    let preview = NSImageView()
    let previousButton = NSButton()
    let nextButton = NSButton()
    let pageLabel = NSTextField(labelWithString: "")
    let staffSwitch = VoiceSwitch(
        ["Tab", "Staff + Tab"], segmentWidth: 92, label: "Show",
        toolTip: "For this PDF only; the window stays as it is")
    let newLineButton = NSButton(
        radioButtonWithTitle: "Start on a new line", target: nil, action: nil)
    let runOnButton = NSButton(
        radioButtonWithTitle: "Run on in the same line", target: nil, action: nil)
    let fileLabel = NSTextField(wrappingLabelWithString: "")
    /// Save to: the usual folders, one of your own, and Other Folder….
    let folderPopUp = NSPopUpButton()
    /// Why the PDF couldn't be saved.
    let errorLabel = NSTextField(wrappingLabelWithString: "")
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    let exportButton = NSButton(title: "Export", target: nil, action: nil)

    /// The free name for this PDF in a folder.
    var fileName: ((URL) -> String)?
    /// Asks for another folder, starting from this one; nil when cancelled.
    var chooseFolder: ((URL, @escaping (URL?) -> Void) -> Void)?
    var onExport: (() -> Void)?
    var onCancel: (() -> Void)?

    private let source: Source
    private(set) var pages: PageLayout
    private var page = 0
    /// Where the PDF will be saved.
    private(set) var folder: URL
    private var usualFolders: [URL] = []
    /// One picked with Other Folder…, or remembered; it stays in the menu.
    private var ownFolder: URL?
    var sectionsRunOn: Bool { runOnButton.state == .on }

    init(_ source: Source, sectionsRunOn: Bool, usualFolders: [URL], folder: URL) {
        self.source = source
        self.usualFolders = usualFolders
        self.folder = folder
        staffSwitch.selectedSegment = source.style.showNotation ? 1 : 0
        newLineButton.state = sectionsRunOn ? .off : .on
        runOnButton.state = sectionsRunOn ? .on : .off
        pages = Self.pages(
            source, staff: source.style.showNotation, sectionsRunOn: sectionsRunOn)
        super.init()
        window.title = "Export as PDF"
        window.isReleasedWhenClosed = false
        connect()
        window.contentView = makeContent()
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
        showPage()
        show(folder: folder)
    }

    private static func pages(_ source: Source, staff: Bool, sectionsRunOn: Bool) -> PageLayout {
        var style = source.style
        style.showNotation = staff
        style.sectionsStartLines = !sectionsRunOn
        return PageLayout(
            song: source.song, track: source.track, fileName: source.fileName, style: style,
            rhythm: source.rhythm)
    }

    // MARK: What it shows

    /// The menu with this folder chosen, and the name the file will have there.
    func show(folder: URL) {
        self.folder = folder
        if !usualFolders.contains(where: { Self.isSame($0, folder) }) { ownFolder = folder }
        let folders = usualFolders + [ownFolder].compactMap(\.self)
        let menu = NSMenu()
        for each in folders {
            let item = NSMenuItem(
                title: each.lastPathComponent, action: #selector(folderPicked), keyEquivalent: "")
            item.target = self
            item.representedObject = each
            item.toolTip = each.path  // two folders can have the same name
            item.image = Self.folderIcon
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let other = NSMenuItem(
            title: "Other Folder…", action: #selector(otherFolder), keyEquivalent: "")
        other.target = self
        menu.addItem(other)
        folderPopUp.menu = menu
        folderPopUp.selectItem(at: folders.firstIndex { Self.isSame($0, folder) } ?? 0)
        folderPopUp.toolTip = folder.path
        fileLabel.stringValue = fileName?(folder) ?? ""
        showError(nil)
    }

    private static func isSame(_ one: URL, _ other: URL) -> Bool {
        one.standardizedFileURL.path == other.standardizedFileURL.path
    }

    private static let folderIcon: NSImage = {
        let icon = NSWorkspace.shared.icon(for: .folder)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }()

    func showError(_ reason: String?) {
        errorLabel.stringValue = reason ?? ""
        errorLabel.isHidden = reason == nil
    }

    private func showPage() {
        let paper = pages.size
        let room = Self.previewSize
        let scale = min(room.width / paper.width, room.height / paper.height)
        // Two pixels a point, so it is sharp on a Retina screen.
        preview.image = PageDrawing.image(pages, page: page, scale: scale * 2).map {
            NSImage(
                cgImage: $0,
                size: NSSize(width: paper.width * scale, height: paper.height * scale))
        }
        let count = pages.pages.count
        pageLabel.stringValue = "Page \(page + 1) of \(count)"
        preview.setAccessibilityLabel(pageLabel.stringValue)
        previousButton.isEnabled = page > 0
        nextButton.isEnabled = page + 1 < count
    }

    // MARK: What it asks

    private func connect() {
        for (button, symbol, name, action) in [
            (previousButton, "chevron.left", "Previous Page", #selector(previousPage)),
            (nextButton, "chevron.right", "Next Page", #selector(nextPage)),
        ] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            button.imagePosition = .imageOnly
            button.bezelStyle = .push
            button.toolTip = name
            button.target = self
            button.action = action
        }
        for button in [newLineButton, runOnButton] {
            button.target = self
            button.action = #selector(choose)  // the same one, so they switch each other off
        }
        staffSwitch.target = self
        staffSwitch.action = #selector(choose)
        exportButton.keyEquivalent = "\r"
        exportButton.target = self
        exportButton.action = #selector(export)
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
    }

    @objc private func previousPage() {
        page = max(0, page - 1)
        showPage()
    }

    @objc private func nextPage() {
        page = min(pages.pages.count - 1, page + 1)
        showPage()
    }

    /// The pages again with the new choice, still at the same page where there is one.
    @objc private func choose() {
        pages = Self.pages(
            source, staff: staffSwitch.selectedSegment == 1, sectionsRunOn: sectionsRunOn)
        page = min(page, pages.pages.count - 1)
        showPage()
    }

    @objc private func folderPicked(_ sender: NSMenuItem) {
        if let folder = sender.representedObject as? URL { show(folder: folder) }
    }

    @objc private func otherFolder() {
        show(folder: folder)  // not "Other Folder…" while the chooser is open
        chooseFolder?(folder) { [weak self] chosen in
            if let chosen { self?.show(folder: chosen) }
        }
    }

    @objc private func export() { onExport?() }
    @objc private func cancel() { onCancel?() }

    // MARK: Layout

    private func makeContent() -> NSView {
        let title = NSTextField(labelWithString: "Export as PDF")
        title.font = .boldSystemFont(ofSize: 15)
        preview.wantsLayer = true
        preview.shadow = {
            let shadow = NSShadow()
            shadow.shadowColor = .black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 4
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            return shadow
        }()
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        pageLabel.alignment = .center
        fileLabel.textColor = .secondaryLabelColor
        folderPopUp.setAccessibilityLabel("Save to")
        errorLabel.textColor = .systemRed
        errorLabel.isHidden = true

        let turner = NSStackView(views: [previousButton, pageLabel, nextButton])
        turner.spacing = 10
        let choices = NSStackView(views: [
            Self.heading("Show"), staffSwitch, Self.heading("New sections"), newLineButton,
            runOnButton, Self.heading("Save to"), folderPopUp, fileLabel, errorLabel,
        ])
        choices.orientation = .vertical
        choices.alignment = .leading
        choices.spacing = 8
        choices.setCustomSpacing(22, after: staffSwitch)
        choices.setCustomSpacing(22, after: runOnButton)
        let buttons = NSStackView(views: [cancelButton, exportButton])
        buttons.spacing = 10

        let content = NSView()
        for view in [title, preview, turner, choices, buttons] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            preview.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
            preview.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            preview.widthAnchor.constraint(equalToConstant: Self.previewSize.width),
            preview.heightAnchor.constraint(equalToConstant: Self.previewSize.height),
            turner.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 12),
            turner.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
            turner.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            pageLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 90),
            choices.topAnchor.constraint(equalTo: preview.topAnchor),
            choices.leadingAnchor.constraint(equalTo: preview.trailingAnchor, constant: 24),
            choices.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            choices.widthAnchor.constraint(equalToConstant: 266),
            choices.bottomAnchor.constraint(
                lessThanOrEqualTo: buttons.topAnchor, constant: -12),
            buttons.trailingAnchor.constraint(equalTo: choices.trailingAnchor),
            buttons.centerYAnchor.constraint(equalTo: turner.centerYAnchor),
            folderPopUp.widthAnchor.constraint(equalToConstant: 200),
            exportButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 76),
            cancelButton.widthAnchor.constraint(equalTo: exportButton.widthAnchor),
        ])
        return content
    }

    private static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        return label
    }
}
