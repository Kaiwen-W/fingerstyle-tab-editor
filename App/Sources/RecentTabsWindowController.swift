import AppKit
import TabKit

/// A song listed in the Recent window.
struct RecentTab: Equatable {
    var url: URL
    /// "Soft Spot — keshi", or the file name without ".gp5" when the file can't be read.
    var title: String
    var fileName: String

    /// Files that no longer exist are left out. Files are only read, never changed.
    static func list(from urls: [URL]) -> [RecentTab] {
        urls.compactMap { url in
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
                return nil
            }
            let name = url.deletingPathExtension().lastPathComponent
            let header = (try? Data(contentsOf: url)).flatMap {
                try? GP5.readHeader(Array($0)).header
            }
            return RecentTab(
                url: url,
                title: header.map { SongOverview.windowTitle(of: $0, fileName: name) } ?? name,
                fileName: url.lastPathComponent)
        }
    }
}

/// Shown when the app starts without a file: recent songs (one click opens one), New Song, and
/// Open Other… for any other file.
final class RecentTabsWindowController: NSWindowController, NSTableViewDataSource,
    NSTableViewDelegate
{
    let table = NSTableView()
    let emptyLabel = NSTextField(labelWithString: "No recent tabs yet")
    let openOtherButton = NSButton(title: "Open Other…", target: nil, action: nil)
    let newSongButton = NSButton(title: "New Song", target: nil, action: nil)
    private let tabs: [RecentTab]
    private let open: (URL) -> Void
    private let openOther: () -> Void
    private let newSong: () -> Void

    init(
        tabs: [RecentTab], open: @escaping (URL) -> Void, openOther: @escaping () -> Void,
        newSong: @escaping () -> Void = {}
    ) {
        self.tabs = tabs
        self.open = open
        self.openOther = openOther
        self.newSong = newSong
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 380),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Tab Editor"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = makeContent()
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func openTab(at row: Int) {
        guard tabs.indices.contains(row) else { return }
        open(tabs[row].url)
    }

    @objc private func rowClicked() {
        openTab(at: table.clickedRow)
    }

    @objc private func openOtherClicked() {
        openOther()
    }

    @objc private func newSongClicked() {
        newSong()
    }

    private func makeContent() -> NSView {
        let title = NSTextField(labelWithString: "Tab Editor")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        let subtitle = NSTextField(labelWithString: "Recent tabs")
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor

        table.addTableColumn(NSTableColumn(identifier: .init("tab")))
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 44
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.reloadData()
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = !tabs.isEmpty

        openOtherButton.target = self
        openOtherButton.action = #selector(openOtherClicked)
        if tabs.isEmpty { openOtherButton.keyEquivalent = "\r" }
        newSongButton.target = self
        newSongButton.action = #selector(newSongClicked)

        let content = NSView()
        for subview in [title, subtitle, scroll, emptyLabel, newSongButton, openOtherButton] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(subview)
        }
        let safe = content.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            openOtherButton.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            openOtherButton.trailingAnchor.constraint(
                equalTo: content.trailingAnchor, constant: -16),
            openOtherButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            newSongButton.trailingAnchor.constraint(
                equalTo: openOtherButton.leadingAnchor, constant: -8),
            newSongButton.centerYAnchor.constraint(equalTo: openOtherButton.centerYAnchor),
        ])
        return content
    }

    // MARK: List of songs

    func numberOfRows(in tableView: NSTableView) -> Int {
        tabs.count
    }

    func tableView(
        _ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int
    ) -> NSView? {
        let cell =
            tableView.makeView(withIdentifier: RecentTabCellView.identifier, owner: nil)
            as? RecentTabCellView ?? RecentTabCellView()
        cell.titleLabel.stringValue = tabs[row].title
        cell.fileLabel.stringValue = tabs[row].fileName
        return cell
    }
}

/// One song in the Recent window: a note icon, the song and artist, the file name below.
final class RecentTabCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("RecentTabCell")
    let titleLabel = NSTextField(labelWithString: "")
    let fileLabel = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        textField = titleLabel
        let icon = NSImageView(
            image: NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
                ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        icon.contentTintColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        fileLabel.font = .systemFont(ofSize: 11)
        fileLabel.textColor = .secondaryLabelColor
        fileLabel.lineBreakMode = .byTruncatingMiddle
        for subview in [icon, titleLabel, fileLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            titleLabel.bottomAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            fileLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            fileLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            fileLabel.topAnchor.constraint(equalTo: centerYAnchor, constant: 1),
        ])
    }

    required init?(coder: NSCoder) { nil }
}
