import AppKit
import TabKit
import TabRender

/// The window for one song: the sidebar (track picker, sections, summary) beside the score area.
/// Titled "Song — Artist", with the file name underneath.
final class DocumentWindowController: NSWindowController, NSToolbarDelegate,
    NSMenuItemValidation
{
    let sidebar: SidebarViewController
    let score: ScoreViewController
    let barPanel = BarPanelViewController()
    /// Down the right of the window: the note's techniques or the bar's settings (S3.7).
    let sidePanel: SidePanelViewController
    private let split = NSSplitViewController()
    private let panelItem: NSSplitViewItem
    /// How wide the panel was last, so it opens as it was. Ask needs more room than the others.
    private var panelWidth = BarPanelViewController.width
    private var askWidth = AskPanelViewController.width
    var isPanelOpen: Bool { !panelItem.isCollapsed }
    var isBarPanelOpen: Bool { isPanelOpen && sidePanel.tab == .bar }
    var isTechniquePanelOpen: Bool { isPanelOpen && sidePanel.tab == sidePanel.handTab }
    var isAskOpen: Bool { isPanelOpen && sidePanel.tab == .ask }
    /// For the window title (note edits don't change it).
    let header: SongHeader
    private let rhythmSetting: RhythmSetting
    private let techniqueSetting: TechniqueSetting
    private let barLengthSetting: BarLengthSetting
    let exportSetting: ExportSetting
    /// Where Export as PDF saves (tests use their own folder).
    var exportPlace = ExportPlace.downloads
    /// Open while a PDF is being made.
    var exportBox: ExportBox?

    let zoomControl = NSSegmentedControl()
    /// Toolbar: Tab, or Staff + Tab.
    let staffControl = VoiceSwitch(
        ["Tab", "Staff + Tab"], segmentWidth: 80, label: "Staff",
        toolTip: "The tab alone, or with the staff above it (⇧⌘N switches)")
    /// Toolbar buttons for the three rhythm styles, in `RhythmStyle.allCases` order.
    let rhythmControl = NSSegmentedControl()

    init(
        song: Song, overview: SongOverview, fileName: String,
        rhythm: RhythmSetting = .shared, techniques: TechniqueSetting = .shared,
        barLengths: BarLengthSetting = .shared, exports: ExportSetting = .shared,
        assistant: AssistantSession? = nil
    ) {
        exportSetting = exports
        header = song.header
        rhythmSetting = rhythm
        techniqueSetting = techniques
        barLengthSetting = barLengths
        sidebar = SidebarViewController(overview: overview)
        score = ScoreViewController(song: song, overview: overview)

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 220
        sidebarItem.maximumThickness = 340
        split.addSplitViewItem(sidebarItem)
        let scoreItem = NSSplitViewItem(viewController: score)
        scoreItem.minimumThickness = 240
        split.addSplitViewItem(scoreItem)
        // Its edge can be dragged; past its narrowest it closes. The tab gives it the room, and
        // takes up a bigger or smaller window.
        sidePanel = SidePanelViewController(
            bar: barPanel, ask: AskPanelViewController(session: assistant ?? AssistantSession()))
        panelItem = NSSplitViewItem(viewController: sidePanel)
        panelItem.minimumThickness = SidePanelViewController.narrowest
        panelItem.maximumThickness = SidePanelViewController.widest
        panelItem.holdingPriority = .init(NSLayoutConstraint.Priority.defaultLow.rawValue + 5)
        panelItem.canCollapse = true
        panelItem.isCollapsed = true
        split.addSplitViewItem(panelItem)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = split
        window.setContentSize(NSSize(width: 1040, height: 680))
        window.minSize = NSSize(width: 740, height: 420)  // the toolbar's buttons fit
        window.subtitle = fileName
        window.toolbarStyle = .unified
        window.center()
        super.init(window: window)

        // Toolbars with the same identifier share their items, and the bar panel's divider belongs
        // to one window.
        let toolbar = NSToolbar(identifier: "DocumentWindow-\(UUID().uuidString)")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        sidebar.onTrackChange = { [weak self] track in
            guard let self, score.finishLyrics() else { return false }
            score.show(track)
            return true
        }
        sidebar.onSectionChosen = { [weak self] bar in self?.score.jump(toBar: bar) }
        score.onTopBarChange = { [weak self] bar in self?.sidebar.showSection(containingBar: bar) }
        score.onCursorBarChange = { [weak self] bar in
            self?.sidebar.showSection(containingBar: bar)
        }
        score.onOverviewChange = { [weak self] overview in self?.sidebar.update(overview) }
        connectPanel()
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

        staffControl.isInToolbar = true
        staffControl.target = self
        staffControl.action = #selector(staffControlClicked)

        rhythmControl.segmentCount = RhythmStyle.allCases.count
        rhythmControl.trackingMode = .selectOne
        for (index, style) in RhythmStyle.allCases.enumerated() {
            rhythmControl.setImage(Self.icon(for: style), forSegment: index)
            rhythmControl.setWidth(30, forSegment: index)
            rhythmControl.setToolTip("\(Self.title(of: style)) (⌘\(index + 1))", forSegment: index)
        }
        rhythmControl.target = self
        rhythmControl.action = #selector(rhythmControlClicked)
        score.rhythm = rhythm.style
        rhythmControl.selectedSegment = RhythmStyle.allCases.firstIndex(of: rhythm.style) ?? 1
        NotificationCenter.default.addObserver(
            self, selector: #selector(rhythmSettingChanged), name: RhythmSetting.didChange,
            object: rhythm)
        showTechniqueSetting()
        NotificationCenter.default.addObserver(
            self, selector: #selector(techniquesChanged), name: TechniqueSetting.didChange,
            object: techniques)
        score.barLengths = barLengths.style
        NotificationCenter.default.addObserver(
            self, selector: #selector(barLengthsChanged), name: BarLengthSetting.didChange,
            object: barLengths)
        // The tab has the keyboard from the start, so the arrow keys move the cursor.
        window.initialFirstResponder = score.scoreView
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification,
            object: window)
        window.makeFirstResponder(score.scoreView)
    }

    required init?(coder: NSCoder) { nil }

    /// "Title — Artist"; a song without a title shows its file's name ("Untitled" until saved).
    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        let name = document?.fileURL?.deletingPathExtension().lastPathComponent ?? displayName
        return SongOverview.windowTitle(of: header, fileName: name)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        score.playback.stop()
        score.comparisonPlayback.stop()
        sidePanel.ask.session.close()
        closeExportBox()
    }

    // MARK: The panel (S3.5, S3.7)

    private func connectPanel() {
        score.onCursorShown = { [weak self] in self?.refreshPanel() }
        score.onEditBar = { [weak self] row in self?.openBarPanel(at: row) }
        score.onToggleBarPanel = { [weak self] in self?.toggle(.bar) }
        score.isBarPanelOpen = { [weak self] in self?.isBarPanelOpen ?? false }
        score.onToggleTechniquePanel = { [weak self] in self.map { $0.toggle($0.sidePanel.handTab) }
        }
        score.isTechniquePanelOpen = { [weak self] in self?.isTechniquePanelOpen ?? false }
        barPanel.onEdit = { [weak self] edit in
            guard let self, score.finishLyrics() else { return false }
            return score.edit(edit)
        }
        barPanel.onLeave = { [weak self] in self?.focusTab() }
        barPanel.onKey = { [weak self] key in self?.score.handleBarPanelKey(key) ?? false }
        score.onAsk = { [weak self] in self?.showAsk(nil) }
        let ask = sidePanel.ask
        ask.context = { [weak score] in
            guard let score else { return nil }
            return .init(song: score.song, track: score.editor.track, place: score.placeToAskAbout)
        }
        ask.onLeave = { [weak self] in self?.focusTab() }
        connectEdits(of: ask.session)
        ask.onOpenSettings = {
            (NSApp.delegate as? AppDelegate)?.openSettings(at: .ai)
        }
        barPanel.onClose = { [weak self] in self?.showPanel(false) }
        sidePanel.onTab = { [weak self] tab in
            if tab == .ask { self?.showAsk(nil) } else { self?.turnPanel(to: tab) }
        }
        sidePanel.onOpenRow = { [weak self] row in self?.openBarPanel(at: row) }
        let techniques = sidePanel.techniques
        // Words being written are saved first, as Done does.
        let act = { [weak score] (action: (ScoreViewController) -> Void) in
            if let score, score.finishLyrics() { action(score) }
        }
        techniques.onUse = { technique in act { $0.use(technique) } }
        techniques.onDynamic = { level in act { $0.useDynamic(level) } }
        techniques.onHit = { hit in act { $0.use(hit) } }
        techniques.onBendSize = { size in act { $0.setBend(quarterTones: size) } }
        techniques.onHarmonicPlace = { technique, frets in
            act { $0.setHarmonic(technique, fretsAbove: frets) }
        }
        techniques.onFinger = { finger in act { $0.use(finger) } }
        techniques.onAskForFinger = { hand in act { $0.askForFinger(of: hand) } }
        // A finger just marked is seen, in every window.
        score.onFingerAdded = { [weak self] in self?.techniqueSetting.showTabFingering = true }
        sidebar.onTuning = { act { $0.toggleTuningBox() } }
        score.tuningLine = { [weak self] in self?.sidebar.tuningButton }
        NotificationCenter.default.addObserver(
            self, selector: #selector(panelResized),
            name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
    }

    /// The AI's edits: the lock while it prepares one, then the comparison (S9.7).
    private func connectEdits(of session: AssistantSession) {
        session.onPrepare = { [weak score] in score?.lockForAssistant() }
        session.onEditChange = { [weak score, weak session] in
            guard let score, let session else { return }
            score.isLocked = session.isPreparing
            score.show(session.shownEdit, isAnswering: session.isThinking)
        }
        score.lockNotice.onStop = { [weak session] in session?.stop() }
        score.comparison.onKeep = { [weak score, weak session] in
            guard let score, let edit = session?.keep(in: score.song) else { return }
            score.putIn(edit)
        }
        score.comparison.onDiscard = { [weak session] in session?.discard() }
        score.comparison.onClose = { [weak session] in session?.stopLooking() }
        score.comparison.onHelp = {
            (NSApp.delegate as? AppDelegate)?.openSettings(at: .ai)
        }
    }

    /// The bar's settings, wide enough to use, with the keyboard at `row`.
    private func openBarPanel(at row: BarPanelViewController.Row) {
        turnPanel(to: .bar)
        showPanel(true)
        if sidePanel.view.frame.width < BarPanelViewController.width {
            setPanelWidth(BarPanelViewController.width)
        }
        window?.layoutIfNeeded()
        barPanel.focus(row)
    }

    /// Shows a half of the panel, or hides the panel when it is the one showing.
    private func toggle(_ tab: SidePanelViewController.Tab) {
        let isShowing = isPanelOpen && sidePanel.tab == tab
        turnPanel(to: tab)
        showPanel(!isShowing)
    }

    /// View › Ask About This Song (⌘J).
    @objc func showAsk(_ sender: Any?) {
        guard score.finishLyrics() else { return }
        turnPanel(to: .ask)
        showPanel(true)
        if sidePanel.view.frame.width < SidePanelViewController.narrowestAsk {
            setPanelWidth(AskPanelViewController.width)
        }
        window?.layoutIfNeeded()
        sidePanel.ask.focus()
    }

    /// The toolbar's button: the panel as it was last.
    @objc func toggleSidePanel(_ sender: Any?) {
        showPanel(!isPanelOpen)
    }

    private func turnPanel(to tab: SidePanelViewController.Tab) {
        guard tab != sidePanel.tab else { return refreshPanel() }
        if barPanel.focusedRow != nil || hasKeyboardInAsk { focusTab() }
        let isAskChange = tab == .ask || sidePanel.tab == .ask
        sidePanel.tab = tab
        if isAskChange { setPanelWidth(lastWidth) }
        refreshPanel()
    }

    /// The tab's own, but wide enough to ask.
    private var lastWidth: CGFloat {
        guard sidePanel.tab == .ask else { return panelWidth }
        return askWidth < SidePanelViewController.narrowestAsk
            ? AskPanelViewController.width : askWidth
    }

    private var hasKeyboardInAsk: Bool {
        (window?.firstResponder as? NSView)?.isDescendant(of: sidePanel.ask.view) == true
    }

    /// Gives the panel this width, as dragging its edge does.
    func setPanelWidth(_ width: CGFloat) {
        guard isPanelOpen else { return }
        let view = split.splitView
        let wanted = min(
            max(width, SidePanelViewController.narrowest), SidePanelViewController.widest)
        view.setPosition(view.bounds.width - wanted - view.dividerThickness, ofDividerAt: 1)
    }

    /// The panel's edge was dragged, perhaps so far that the panel closed.
    @objc private func panelResized(_ notification: Notification) {
        if isPanelOpen {
            let width = sidePanel.view.frame.width
            guard width >= SidePanelViewController.narrowest else { return }
            if sidePanel.tab == .ask { askWidth = width } else { panelWidth = width }
            // Too narrow for the question box.
            if width < SidePanelViewController.narrowestAsk, hasKeyboardInAsk { focusTab() }
        } else if hasToolbarSeparator {
            // Not in the middle of the split view's own layout.
            Task { @MainActor [weak self] in
                guard let self, !isPanelOpen else { return }
                showToolbarSeparator(false)
                if window?.firstResponder !== score.scoreView { focusTab() }
            }
        }
    }

    func focusTab() {
        window?.makeFirstResponder(score.scoreView)
    }

    private func showPanel(_ isShown: Bool) {
        guard isShown != isPanelOpen else { return }
        if !isShown { focusTab() }
        let width = lastWidth
        panelItem.isCollapsed = !isShown
        showToolbarSeparator(isShown)
        window?.layoutIfNeeded()
        if isShown { setPanelWidth(width) }
        window?.layoutIfNeeded()
        refreshPanel()
    }

    /// The toolbar's divider above the panel's edge, only while the panel is open.
    private var hasToolbarSeparator: Bool {
        window?.toolbar?.items.contains { $0.itemIdentifier == .barPanelSeparator } == true
    }

    private func showToolbarSeparator(_ isShown: Bool) {
        guard let toolbar = window?.toolbar else { return }
        let place = toolbar.items.firstIndex { $0.itemIdentifier == .barPanelSeparator }
        if isShown, place == nil {
            toolbar.insertItem(
                withItemIdentifier: .barPanelSeparator, at: toolbar.items.count)
        } else if !isShown, let place {
            toolbar.removeItem(at: place)
        }
    }

    private func refreshPanel() {
        guard isPanelOpen else { return }
        sidePanel.showActive(score.scoreView.isActive)
        staffControl.isActive = score.scoreView.isActive
        sidePanel.techniques.show(
            score.editor.techniques(at: score.cursor),
            hits: score.editor.hits(at: score.cursor),
            dynamic: score.editor.dynamic(at: score.cursor),
            title: score.cursorMap.noteTitle(score.cursor), isActive: score.scoreView.isActive,
            asking: score.waitingHand)
        if sidePanel.tab == .ask { sidePanel.ask.show(score.placeToAskAbout) }
        if let settings = score.editor.barSettings(at: score.cursor.bar) {
            barPanel.show(settings, selected: score.selectedFeel)
        }
    }

    /// Undo and the Note and Bar menus act on the tab wherever in the window the keyboard is.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        score.responds(to: action)
            ? score : super.supplementalTarget(forAction: action, sender: sender)
    }

    // MARK: Rhythm style (View menu and toolbar)

    /// View › Rhythm; the item's tag is the style's place in `RhythmStyle.allCases`.
    @objc func setRhythmStyle(_ sender: NSMenuItem) {
        choose(styleAt: sender.tag)
    }

    @objc func rhythmControlClicked(_ sender: NSSegmentedControl) {
        choose(styleAt: sender.selectedSegment)
    }

    private func choose(styleAt index: Int) {
        guard RhythmStyle.allCases.indices.contains(index) else { return }
        rhythmSetting.style = RhythmStyle.allCases[index]  // every window follows
    }

    @objc private func rhythmSettingChanged(_ notification: Notification) {
        score.rhythm = rhythmSetting.style
        rhythmControl.selectedSegment =
            RhythmStyle.allCases.firstIndex(of: rhythmSetting.style) ?? 1
    }

    @objc func setHitStyle(_ sender: NSMenuItem) {
        techniqueSetting.boxedHits = sender.tag == 1
    }

    /// View › New Sections; tag 0 starts them on a new line, 1 runs them on.
    @objc func setNewSections(_ sender: NSMenuItem) {
        techniqueSetting.sectionsRunOn = sender.tag == 1  // every window follows
    }

    /// In the View menu and the settings.
    static let hitTitles = ["Full words", "Boxed initials"]
    /// In the View menu, the export box and the settings.
    static let newSectionTitles = ["Start on a new line", "Run on in the same line"]

    @objc func toggleTabFingering(_ sender: NSMenuItem) {
        techniqueSetting.showTabFingering.toggle()
    }

    @objc func toggleDynamics(_ sender: NSMenuItem) {
        techniqueSetting.showDynamics.toggle()  // every window follows
    }

    @objc private func techniquesChanged(_ notification: Notification) {
        showTechniqueSetting()
    }

    /// The staff shows the rhythm itself, so the tab's rhythm styles are off beside it.
    private func showTechniqueSetting() {
        score.tabStyle = techniqueSetting.style
        sidePanel.techniques.hitLook = techniqueSetting.hitLook
        staffControl.selectedSegment = techniqueSetting.showStaff ? 1 : 0
        rhythmControl.isEnabled = !techniqueSetting.showStaff
    }

    // MARK: Tab, or Staff + Tab (View menu and toolbar)

    /// For a screenshot: this window only, and not remembered.
    func showStaffOnce(_ isShown: Bool) {
        score.tabStyle.showNotation = isShown
        staffControl.selectedSegment = isShown ? 1 : 0
        rhythmControl.isEnabled = !isShown
    }

    @objc func toggleStaff(_ sender: Any?) {
        techniqueSetting.showStaff.toggle()  // every window follows
    }

    @objc func staffControlClicked(_ sender: NSSegmentedControl) {
        techniqueSetting.showStaff = sender.selectedSegment == 1
    }

    /// View › Bar Lengths; the item's tag is the style's place in `BarLengthStyle.allCases`.
    @objc func setBarLengthStyle(_ sender: NSMenuItem) {
        guard BarLengthStyle.allCases.indices.contains(sender.tag) else { return }
        barLengthSetting.style = BarLengthStyle.allCases[sender.tag]  // every window follows
    }

    @objc private func barLengthsChanged(_ notification: Notification) {
        score.barLengths = barLengthSetting.style
    }

    /// Check the current display choices in View.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(exportPDF(_:)) {
            return exportBox == nil && window?.attachedSheet == nil
        } else if menuItem.action == #selector(setRhythmStyle(_:)) {
            let current = RhythmStyle.allCases.firstIndex(of: rhythmSetting.style)
            menuItem.state = menuItem.tag == current ? .on : .off
            return !techniqueSetting.showStaff
        } else if menuItem.action == #selector(toggleStaff(_:)) {
            menuItem.state = techniqueSetting.showStaff ? .on : .off
        } else if menuItem.action == #selector(setHitStyle(_:)) {
            menuItem.state = menuItem.tag == (techniqueSetting.boxedHits ? 1 : 0) ? .on : .off
        } else if menuItem.action == #selector(setNewSections(_:)) {
            menuItem.state = menuItem.tag == (techniqueSetting.sectionsRunOn ? 1 : 0) ? .on : .off
        } else if menuItem.action == #selector(setBarLengthStyle(_:)) {
            let current = BarLengthStyle.allCases.firstIndex(of: barLengthSetting.style)
            menuItem.state = menuItem.tag == current ? .on : .off
        } else if menuItem.action == #selector(toggleDynamics(_:)) {
            menuItem.state = techniqueSetting.showDynamics ? .on : .off
        } else if menuItem.action == #selector(toggleTabFingering(_:)) {
            menuItem.state = techniqueSetting.showTabFingering ? .on : .off
        }
        return true
    }

    static func title(of style: RhythmStyle) -> String {
        switch style {
        case .underTab: "One Line Under the Tab"
        case .aboveAndBelow: "Melody Above, Thumb Below"
        case .onNumbers: "Stems on the Numbers"
        }
    }

    /// Small pictures of the three styles: three strings, with stems below, above and below, or
    /// through them.
    static func icon(for style: RhythmStyle) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            NSColor.black.setFill()
            for y in [5.0, 8, 11] {
                NSRect(x: 1, y: y, width: 16, height: 1).fill()
            }
            let stems: [(x: CGFloat, from: CGFloat, to: CGFloat)]
            switch style {
            case .underTab:
                stems = [(5, 12.5, 16), (12, 12.5, 16)]
            case .aboveAndBelow:
                stems = [(5, 0, 3.5), (12, 0, 3.5), (5, 12.5, 16), (12, 12.5, 16)]
            case .onNumbers:
                stems = [(5, 0, 7), (12, 0, 7), (5, 10, 16), (12, 10, 16)]
            }
            for stem in stems {
                NSRect(x: stem.x, y: stem.from, width: 1.2, height: stem.to - stem.from).fill()
            }
            // Beams at the far ends.
            let beamYs: [CGFloat] = style == .underTab ? [14.5] : [0, 14.5]
            for y in beamYs {
                NSRect(x: 5, y: y, width: 8.2, height: 1.5).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = title(of: style)
        return image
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
        [
            .toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .staff, .rhythm, .zoom,
            .sidePanel,
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.barPanelSeparator]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        // Keeps the buttons over the tab, left of the panel when it is open.
        if itemIdentifier == .barPanelSeparator {
            return NSTrackingSeparatorToolbarItem(
                identifier: itemIdentifier, splitView: split.splitView, dividerIndex: 1)
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        switch itemIdentifier {
        case .zoom:
            item.view = zoomControl
            item.label = "Zoom"
        case .staff:
            item.view = staffControl
            item.label = "Staff"
            // In a narrow window this one goes into the » menu first; View and ⇧⌘N have it too.
            item.visibilityPriority = .low
            let command = NSMenuItem(
                title: "Show Staff Above Tab", action: #selector(toggleStaff(_:)),
                keyEquivalent: "")
            command.target = self
            item.menuFormRepresentation = command
        case .rhythm:
            item.view = rhythmControl
            item.label = "Rhythm"
        case .sidePanel:
            item.image = NSImage(
                systemSymbolName: "sidebar.trailing", accessibilityDescription: "Panel")
            item.isBordered = true
            item.target = self
            item.action = #selector(toggleSidePanel(_:))
            item.label = "Techniques, Bar Settings and Ask"
        default:
            return nil
        }
        item.toolTip = item.label
        return item
    }
}

extension NSToolbarItem.Identifier {
    static let zoom = NSToolbarItem.Identifier("zoom")
    static let staff = NSToolbarItem.Identifier("staff")
    static let rhythm = NSToolbarItem.Identifier("rhythm")
    static let sidePanel = NSToolbarItem.Identifier("sidePanel")
    static let barPanelSeparator = NSToolbarItem.Identifier("barPanelSeparator")
}
