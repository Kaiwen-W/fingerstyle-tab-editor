import AppKit
import TabKit

/// The window for one song: the sidebar (track picker, sections, summary) beside the score area.
/// Titled "Song — Artist", with the file name underneath.
final class DocumentWindowController: NSWindowController, NSToolbarDelegate {
    let sidebar: SidebarViewController
    let score: ScoreViewController
    private let overview: SongOverview

    let zoomControl = NSSegmentedControl()

    init(song: Song, overview: SongOverview, fileName: String) {
        self.overview = overview
        sidebar = SidebarViewController(overview: overview)
        score = ScoreViewController(song: song, overview: overview)

        let split = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 220
        sidebarItem.maximumThickness = 340
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(NSSplitViewItem(viewController: score))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = split
        window.setContentSize(NSSize(width: 1040, height: 680))
        window.minSize = NSSize(width: 720, height: 420)
        window.subtitle = fileName
        window.toolbarStyle = .unified
        window.center()
        super.init(window: window)

        let toolbar = NSToolbar(identifier: "DocumentWindow")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        sidebar.onTrackChange = { [weak self] track in self?.score.show(track) }
        sidebar.onSectionChosen = { [weak self] bar in self?.score.jump(toBar: bar) }
        score.onTopBarChange = { [weak self] bar in self?.sidebar.showSection(containingBar: bar) }
        score.onZoomChange = { [weak self] zoom in self?.showZoom(zoom) }

        zoomControl.segmentCount = 3
        zoomControl.trackingMode = .momentary
        zoomControl.setImage(
            NSImage(systemSymbolName: "minus", accessibilityDescription: "Zoom Out"), forSegment: 0)
        zoomControl.setImage(
            NSImage(systemSymbolName: "plus", accessibilityDescription: "Zoom In"), forSegment: 2)
        zoomControl.setWidth(28, forSegment: 0)
        zoomControl.setWidth(48, forSegment: 1)
        zoomControl.setWidth(28, forSegment: 2)
        zoomControl.setToolTip("Zoom Out (⌘−)", forSegment: 0)
        zoomControl.setToolTip("Actual Size (⌘0)", forSegment: 1)
        zoomControl.setToolTip("Zoom In (⌘+)", forSegment: 2)
        zoomControl.target = self
        zoomControl.action = #selector(zoomControlClicked)
        showZoom(score.zoom)
    }

    required init?(coder: NSCoder) { nil }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        overview.windowTitle
    }

    // MARK: Zoom (View menu and toolbar)

    @objc func zoomIn(_ sender: Any?) {
        score.zoomIn()
    }

    @objc func zoomOut(_ sender: Any?) {
        score.zoomOut()
    }

    @objc func actualSize(_ sender: Any?) {
        score.resetZoom()
    }

    @objc func zoomControlClicked(_ sender: NSSegmentedControl) {
        zoomSegmentClicked(sender.selectedSegment)
    }

    /// − zooms out, the percentage goes back to 100%, + zooms in.
    func zoomSegmentClicked(_ segment: Int) {
        switch segment {
        case 0: score.zoomOut()
        case 2: score.zoomIn()
        default: score.resetZoom()
        }
    }

    private func showZoom(_ zoom: CGFloat) {
        zoomControl.setLabel("\(Int((zoom * 100).rounded()))%", forSegment: 1)
    }

    // MARK: Toolbar: the sidebar button above the sidebar; zoom on the right.

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .zoom]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == .zoom else { return nil }
        let item = NSToolbarItem(itemIdentifier: .zoom)
        item.view = zoomControl
        item.label = "Zoom"
        item.toolTip = "Zoom"
        return item
    }
}

extension NSToolbarItem.Identifier {
    static let zoom = NSToolbarItem.Identifier("zoom")
}
