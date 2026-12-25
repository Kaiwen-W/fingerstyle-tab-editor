import AppKit
import TabKit
import TabRender

/// Tirando › Settings… (S7.5, C): every setting the app remembers, on one page, with a sample
/// of tab beside it that follows them. A change works at once in every open song; the menus and
/// buttons do the same, and both always agree. The AI has a page of its own (S9.5, B).
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    enum Page: String, CaseIterable {
        case tab, ai

        var title: String { self == .tab ? "Tab" : "AI" }
        var symbol: String { self == .tab ? "slider.horizontal.3" : "sparkles" }
        var identifier: NSToolbarItem.Identifier { .init(rawValue) }
    }

    /// The settings with a list of choices.
    enum Row: CaseIterable {
        case show, rhythm, newSections, barLengths, hits, guitarHits
    }

    private static let sampleSize = NSSize(width: 396, height: 560)
    /// 425 points of tab across: room for the Verse and the Chorus on one line, but not more.
    private static let sampleZoom = sampleSize.width / 425

    private(set) var appearanceTiles: [NSButton] = []
    private(set) var choices: [Row: [NSButton]] = [:]
    let fingeringBox = NSButton(
        checkboxWithTitle: "Show fingering on tab", target: nil, action: nil)
    let dynamicsBox = NSButton(checkboxWithTitle: "Show dynamics", target: nil, action: nil)
    let rhythmNote = SettingsWindowController.note("The staff shows the rhythm itself.")
    let folderPopUp: FolderPopUp
    let sample: ScoreView

    let assistantPage: AssistantSettingsViewController
    private var tabPage = NSView()

    private let appearance: AppearanceSetting
    private let techniques: TechniqueSetting
    private let rhythm: RhythmSetting
    private let barLengths: BarLengthSetting
    private let exports: ExportSetting
    private let place: ExportPlace

    init(
        appearance: AppearanceSetting = .shared, techniques: TechniqueSetting = .shared,
        rhythm: RhythmSetting = .shared, barLengths: BarLengthSetting = .shared,
        exports: ExportSetting = .shared, assistant: AssistantSetting = .shared,
        place: ExportPlace = .downloads
    ) {
        self.appearance = appearance
        self.techniques = techniques
        self.rhythm = rhythm
        self.barLengths = barLengths
        self.exports = exports
        self.place = place
        assistantPage = AssistantSettingsViewController(setting: assistant)
        folderPopUp = FolderPopUp(usualFolders: place.common)
        let song = Song.sample()
        sample = ScoreView(song: song, overview: SongOverview(song, fileName: ""))
        sample.zoom = Self.sampleZoom

        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        connect()
        tabPage = makeContent()
        let toolbar = NSToolbar(identifier: "Settings")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar
        window.toolbarStyle = .preference
        show(.tab)
        window.center()
        showSettings()
        let changes: [(Notification.Name, AnyObject)] = [
            (AppearanceSetting.didChange, appearance), (TechniqueSetting.didChange, techniques),
            (RhythmSetting.didChange, rhythm), (BarLengthSetting.didChange, barLengths),
            (ExportSetting.didChange, exports),
            (NSWindow.didBecomeKeyNotification, window),  // the folder may be gone meanwhile
        ]
        NotificationCenter.default.addObserver(
            self, selector: #selector(stopChecking), name: NSWindow.willCloseNotification,
            object: window)
        for (name, object) in changes {
            NotificationCenter.default.addObserver(
                self, selector: #selector(showSettings), name: name, object: object)
        }
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Its pages

    /// The window's top stays where it is.
    func show(_ page: Page) {
        guard let window else { return }
        let view = page == .tab ? tabPage : assistantPage.view
        window.title = page.title
        window.toolbar?.selectedItemIdentifier = page.identifier
        guard window.contentView !== view else { return }
        let size = page == .tab ? tabPage.fittingSize : AssistantSettingsViewController.size
        // First out of the way: a page doesn't let the window be smaller than it is.
        window.contentView = NSView()
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true)
        window.contentView = view
    }

    @objc private func pageClicked(_ sender: NSToolbarItem) {
        if let page = Page(rawValue: sender.itemIdentifier.rawValue) { show(page) }
    }

    @objc private func stopChecking() { assistantPage.stop() }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Page.allCases.map(\.identifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Page.allCases.map(\.identifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Page.allCases.map(\.identifier)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let page = Page(rawValue: identifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = page.title
        item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.title)
        item.target = self
        item.action = #selector(pageClicked)
        return item
    }

    // MARK: What it shows

    private func current(_ row: Row) -> Int? {
        switch row {
        case .show: techniques.showStaff ? 1 : 0
        case .rhythm: RhythmStyle.allCases.firstIndex(of: rhythm.style)
        case .newSections: techniques.sectionsRunOn ? 1 : 0
        case .barLengths: BarLengthStyle.allCases.firstIndex(of: barLengths.style)
        case .hits: techniques.boxedHits ? 1 : 0
        case .guitarHits: HitLook.allCases.firstIndex(of: techniques.hitLook)
        }
    }

    @objc private func showSettings() {
        for (tile, style) in zip(appearanceTiles, AppearanceStyle.allCases) {
            tile.state = style == appearance.style ? .on : .off
        }
        for (row, buttons) in choices {
            let chosen = current(row)
            for (index, button) in buttons.enumerated() {
                button.state = index == chosen ? .on : .off
                if row == .rhythm { button.isEnabled = !techniques.showStaff }
            }
        }
        rhythmNote.isHidden = !techniques.showStaff
        dynamicsBox.state = techniques.showDynamics ? .on : .off
        fingeringBox.state = techniques.showTabFingering ? .on : .off
        folderPopUp.show(folder: place.start(after: exports.folder))

        sample.tabStyle = techniques.style
        sample.rhythm = rhythm.style
        sample.barLengths = barLengths.style
        // The ruler belongs to the cursor's bar: the one that is short.
        sample.cursor =
            barLengths.style == .ruler
            ? TabCursor(bar: 2, tick: 0, string: 2, voice: 0, beat: 0) : nil
        sample.setFrameOrigin(NSPoint(x: 0, y: 10 - sample.tabOrigin.y))
    }

    // MARK: What it changes

    private func choose(_ index: Int, in row: Row) {
        switch row {
        case .show: techniques.showStaff = index == 1
        case .rhythm: rhythm.style = RhythmStyle.allCases[index]
        case .newSections: techniques.sectionsRunOn = index == 1
        case .barLengths: barLengths.style = BarLengthStyle.allCases[index]
        case .hits: techniques.boxedHits = index == 1
        case .guitarHits: techniques.hitLook = HitLook.allCases[index]
        }
    }

    @objc private func tileClicked(_ sender: NSButton) {
        appearance.style = AppearanceStyle.allCases[sender.tag]
        showSettings()  // also when it was on already
    }

    @objc private func choiceClicked(_ sender: NSButton) {
        guard let row = choices.first(where: { $0.value.contains(sender) })?.key else { return }
        choose(sender.tag, in: row)
        showSettings()
    }

    @objc private func fingeringClicked() {
        techniques.showTabFingering = fingeringBox.state == .on
    }

    @objc private func dynamicsClicked() {
        techniques.showDynamics = dynamicsBox.state == .on
    }

    private func connect() {
        appearanceTiles = AppearanceStyle.allCases.enumerated().map { index, style in
            let tile = AppearanceTile(style)
            tile.tag = index
            tile.target = self
            tile.action = #selector(tileClicked)
            return tile
        }
        let titles: [Row: [String]] = [
            .show: ["Tab", "Staff + Tab"],
            .rhythm: RhythmStyle.allCases.map(DocumentWindowController.title(of:)),
            .newSections: DocumentWindowController.newSectionTitles,
            .barLengths: BarLengthStyle.allCases.map(\.title),
            .hits: DocumentWindowController.hitTitles,
            .guitarHits: ["Shapes", "Letters in a ring", "Words"],
        ]
        choices = titles.mapValues { titles in
            titles.enumerated().map { index, title in
                let button = NSButton(
                    radioButtonWithTitle: title, target: self, action: #selector(choiceClicked))
                button.tag = index
                return button
            }
        }
        dynamicsBox.target = self
        dynamicsBox.action = #selector(dynamicsClicked)
        fingeringBox.target = self
        fingeringBox.action = #selector(fingeringClicked)
        folderPopUp.onPick = { [weak self] in self?.exports.folder = $0 }
        folderPopUp.chooseFolder = { [weak self] folder, done in
            guard let self, let window else { return }
            place.choose(window, folder, done)
        }
    }

    // MARK: Layout

    static func note(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }

    private static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .bold)
        label.textColor = .secondaryLabelColor
        return label
    }

    private static func stack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.detachesHiddenViews = false  // nothing moves when a note comes and goes
        return stack
    }

    /// Names on the left, what they set on the right.
    private func grid(_ rows: [(String, NSView)]) -> NSGridView {
        let grid = NSGridView(views: rows.map { [NSTextField(labelWithString: $0.0), $0.1] })
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = 110
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 12
        grid.columnSpacing = 8
        return grid
    }

    private func makeContent() -> NSView {
        let tiles = NSStackView(views: appearanceTiles)
        tiles.spacing = 6
        let tab = grid([
            ("Show:", Self.stack(choices[.show] ?? [])),
            ("Rhythm:", Self.stack((choices[.rhythm] ?? []) + [rhythmNote])),
            ("New sections:", Self.stack(choices[.newSections] ?? [])),
            (
                "Bar lengths:",
                Self.stack(
                    (choices[.barLengths] ?? [])
                        + [Self.note("How bars that don’t add up are shown.")])
            ),
            ("Tap, slap & pop:", Self.stack(choices[.hits] ?? [])),
            ("Guitar hits:", Self.stack(choices[.guitarHits] ?? [])),
            ("Dynamics:", dynamicsBox),
            ("Fingering:", fingeringBox),
        ])
        let folder = Self.stack([folderPopUp, Self.note("The folder the export box starts on.")])
        let pdfs = grid([("Save to:", folder)])
        let settings = Self.stack([
            Self.heading("Appearance"), tiles, Self.line(), Self.heading("Tab"), tab, Self.line(),
            Self.heading("PDFs"), pdfs,
        ])
        settings.spacing = 12
        let page = SamplePage(sample)

        let content = NSView()
        for view in [settings, page] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            settings.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            settings.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            settings.widthAnchor.constraint(equalToConstant: 344),
            settings.bottomAnchor.constraint(
                lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            folderPopUp.widthAnchor.constraint(equalToConstant: 190),
            page.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            page.leadingAnchor.constraint(equalTo: settings.trailingAnchor, constant: 20),
            page.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            page.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            page.widthAnchor.constraint(equalToConstant: Self.sampleSize.width),
            page.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.sampleSize.height),
        ])
        for view in settings.arrangedSubviews where view is NSBox {
            view.widthAnchor.constraint(equalTo: settings.widthAnchor).isActive = true
        }
        sample.setFrameSize(NSSize(width: Self.sampleSize.width, height: 0))
        return content
    }

    private static func line() -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        return line
    }
}

/// Settings never stand in for the song: its menus go on working beside them.
private final class SettingsWindow: NSWindow {
    override var canBecomeMain: Bool { false }
}

/// The sample on a sheet of its own: only the tab, to look at and not to click.
private final class SamplePage: NSView {
    init(_ sample: ScoreView) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        clipsToBounds = true
        addSubview(sample)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Sample of tab with these settings")
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
