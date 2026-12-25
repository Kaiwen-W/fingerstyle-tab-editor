import AppKit
import TabKit
import TabRender

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static let engineVersion = TabKit.version

    private let options: LaunchOptions
    private var recentWindow: RecentTabsWindowController?

    init(options: LaunchOptions) {
        self.options = options
    }

    static func main() {
        let options: LaunchOptions
        do {
            options = try LaunchOptions.parse(CommandLine.arguments)
        } catch {
            fail("error: \(error)", exitCode: 2)
        }
        let app = NSApplication.shared
        if options.screenshotURL != nil {
            app.setActivationPolicy(.accessory)  // no Dock icon, no focus stealing
            // Otherwise macOS takes the flags' values for files to open while a picture is made,
            // and stops at an error box.
            UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        }
        // Made before anything else asks for one, so it becomes NSDocumentController.shared.
        let documents = TabDocumentController()
        let delegate = AppDelegate(options: options)
        documents.onDocumentAdded = { [weak delegate] in delegate?.closeRecentWindow() }
        app.delegate = delegate
        withExtendedLifetime((delegate, documents)) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let appearance = options.appearance {
            NSApp.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
        } else {
            showAppearance()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(showAppearance), name: AppearanceSetting.didChange,
            object: AppearanceSetting.shared)
        let menu = MainMenu.make()
        NSApp.mainMenu = menu
        NSApp.windowsMenu = menu.items.last?.submenu

        if let url = options.screenshotURL {
            Task {
                do {
                    try await saveScreenshot(to: url)
                    exit(0)
                } catch {
                    Self.fail("error: screenshot failed: \(error)", exitCode: 1)
                }
            }
        }
    }

    /// Asked at launch without a file, and when the Dock icon is clicked with no windows open.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        options.screenshotURL == nil
    }

    /// Instead of a new empty song (editing comes later), show the Recent window.
    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        closeRecentWindow()
        let controller = RecentTabsWindowController(
            tabs: RecentTab.list(from: NSDocumentController.shared.recentDocumentURLs),
            open: { TabDocumentController.open($0) },
            openOther: { NSDocumentController.shared.openDocument(nil) },
            newSong: { NSDocumentController.shared.newDocument(nil) })
        recentWindow = controller
        controller.showWindow(nil)
        NSApp.activate()
        return true
    }

    /// Open once asked for, and kept.
    private(set) var settingsWindow: SettingsWindowController?

    /// Tirando › Settings… (⌘,).
    @objc func showSettings(_ sender: Any?) {
        let settings = settingsWindow ?? SettingsWindowController()
        settingsWindow = settings
        settings.showWindow(sender)
    }

    /// Opens the settings at `page`.
    func openSettings(at page: SettingsWindowController.Page) {
        showSettings(nil)
        settingsWindow?.show(page)
    }

    /// View › Appearance; the item's tag is the style's place in `AppearanceStyle.allCases`.
    @objc func setAppearanceStyle(_ sender: NSMenuItem) {
        guard AppearanceStyle.allCases.indices.contains(sender.tag) else { return }
        AppearanceSetting.shared.style = AppearanceStyle.allCases[sender.tag]
    }

    @objc private func showAppearance() {
        NSApp.appearance = AppearanceSetting.shared.style.appearance
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(setAppearanceStyle(_:)) {
            let current = AppearanceStyle.allCases.firstIndex(of: AppearanceSetting.shared.style)
            menuItem.state = menuItem.tag == current ? .on : .off
        }
        return true
    }

    private func closeRecentWindow() {
        recentWindow?.close()
        recentWindow = nil
    }

    private static func fail(_ message: String, exitCode: Int32) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(exitCode)
    }

    // MARK: Screenshot mode

    private enum ScreenshotError: Error {
        case noWindow
    }

    /// The song's window when `--open` is given, zoomed and jumped as `--zoom`/`--jump` say and
    /// with the `--keys` pressed (or,
    /// for a file that can't be opened, its alert), otherwise the Recent window.
    private func saveScreenshot(to url: URL) async throws {
        if options.newSong {
            try await snapshot(try TabDocument(type: TabDocument.typeIdentifier), to: url)
            return
        }
        guard let file = options.openURL else {
            let urls =
                options.recentURLs.isEmpty
                ? NSDocumentController.shared.recentDocumentURLs : options.recentURLs
            let controller = RecentTabsWindowController(
                tabs: RecentTab.list(from: urls), open: { _ in }, openOther: {})
            guard let window = controller.window else { throw ScreenshotError.noWindow }
            try WindowSnapshot.write(window, to: url)
            return
        }
        do {
            try await snapshot(
                try TabDocument(contentsOf: file, ofType: TabDocument.typeIdentifier), to: url)
        } catch let failure as OpenFailure {
            // The alert as it first appears, then with the details folded out. Alerts are
            // see-through; the window colour stands in for whatever is behind them.
            let shown = OpenFailureAlert(failure)
            let detailsURL = url.deletingLastPathComponent()
                .appendingPathComponent(
                    url.deletingPathExtension().lastPathComponent + "-details.png")
            shown.alert.layout()
            try WindowSnapshot.write(shown.alert.window, to: url, backdrop: .windowBackgroundColor)
            shown.toggleDetails()
            try WindowSnapshot.write(
                shown.alert.window, to: detailsURL, backdrop: .windowBackgroundColor)
        }
    }

    /// The song's window, set up as the options say, drawn into a PNG.
    private func snapshot(_ document: TabDocument, to url: URL) async throws {
        let saved = try options.askURL.map(SavedAsk.init(contentsOf:))
        defer { saved?.tidy() }
        document.assistant = saved?.session
        document.makeWindowControllers()
        guard let controller = document.windowControllers.first as? DocumentWindowController,
            let window = controller.window
        else {
            throw ScreenshotError.noWindow
        }
        window.layoutIfNeeded()
        controller.score.animatesScrolling = false
        if let style = options.rhythm {
            // Shown, not saved: the user's setting stays as it is.
            controller.score.rhythm = style
            controller.rhythmControl.selectedSegment =
                RhythmStyle.allCases.firstIndex(of: style) ?? 1
        }
        // Always as asked, whatever the user's own setting is.
        controller.showStaffOnce(options.showsStaff)
        controller.score.tabStyle.sectionsStartLines = !options.sectionsRunOn
        if let style = options.barLengths { controller.score.barLengths = style }
        if let percent = options.zoomPercent {
            controller.score.zoom = CGFloat(percent) / 100
        }
        if let bar = options.jumpBar {
            controller.score.jump(toBar: bar - 1)
        }
        if options.showsPracticeStrip {
            controller.score.isPracticeStripOpen = true
            window.layoutIfNeeded()
        }
        await saved?.play(in: controller)
        if !options.keys.isEmpty {
            // Drawn as in the front window, then the keys pressed as if typed.
            controller.score.scoreView.isActive = true
            KeyReplay.press(options.keys, in: window)
            window.layoutIfNeeded()
        }
        if let seconds = options.playSeconds {
            let player = StillPlayer()
            player.position = seconds
            controller.score.scoreView.isActive = true
            controller.score.playback.player = player
            controller.score.togglePlaying(nil)
        }
        if options.showsExportBox {
            controller.exportPDF(nil)
            guard let box = controller.exportBox?.window else { throw ScreenshotError.noWindow }
            try WindowSnapshot.write(box, to: url, backdrop: .windowBackgroundColor)
            return
        }
        try WindowSnapshot.write(window, to: url)
    }
}
