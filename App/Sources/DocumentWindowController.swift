import AppKit
import TabKit

/// The window for one song: the sidebar (track picker, sections, summary) beside the score area.
/// Titled "Song — Artist", with the file name underneath.
final class DocumentWindowController: NSWindowController, NSToolbarDelegate {
    let sidebar: SidebarViewController
    let score: ScoreViewController
    private let overview: SongOverview

    init(overview: SongOverview, fileName: String) {
        self.overview = overview
        sidebar = SidebarViewController(overview: overview)
        score = ScoreViewController(overview: overview)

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
    }

    required init?(coder: NSCoder) { nil }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        overview.windowTitle
    }

    // MARK: Toolbar: just the sidebar button, above the sidebar.

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        nil  // only the system's own items so far
    }
}
