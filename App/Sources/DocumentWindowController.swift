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
    private let overview: SongOverview
    /// For the window title (note edits don't change it).
    private let header: SongHeader
    private let rhythmSetting: RhythmSetting
    private let techniqueSetting: TechniqueSetting
    private let barLengthSetting: BarLengthSetting

    let zoomControl = NSSegmentedControl()
    /// Toolbar buttons for the three rhythm styles, in `RhythmStyle.allCases` order.
    let rhythmControl = NSSegmentedControl()

    init(
        song: Song, overview: SongOverview, fileName: String,
        rhythm: RhythmSetting = .shared, techniques: TechniqueSetting = .shared,
        barLengths: BarLengthSetting = .shared
    ) {
        self.overview = overview
        header = song.header
        rhythmSetting = rhythm
        techniqueSetting = techniques
        barLengthSetting = barLengths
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
        score.onCursorBarChange = { [weak self] bar in
            self?.sidebar.showSection(containingBar: bar)
        }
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
        score.tabStyle = techniques.style
        NotificationCenter.default.addObserver(
            self, selector: #selector(techniquesChanged), name: TechniqueSetting.didChange,
            object: techniques)
        score.barLengths = barLengths.style
        NotificationCenter.default.addObserver(
            self, selector: #selector(barLengthsChanged), name: BarLengthSetting.didChange,
            object: barLengths)
        // The tab has the keyboard from the start, so the arrow keys move the cursor.
        window.initialFirstResponder = score.scoreView
        window.makeFirstResponder(score.scoreView)
    }

    required init?(coder: NSCoder) { nil }

    /// "Title — Artist"; a song without a title shows its file's name ("Untitled" until saved).
    override func windowTitle(forDocumentDisplayName displayName: String) -> String {
        let name = document?.fileURL?.deletingPathExtension().lastPathComponent ?? displayName
        return SongOverview.windowTitle(of: header, fileName: name)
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

    @objc func toggleTabFingering(_ sender: NSMenuItem) {
        techniqueSetting.showTabFingering.toggle()
    }

    @objc private func techniquesChanged(_ notification: Notification) {
        score.tabStyle = techniqueSetting.style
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
        if menuItem.action == #selector(setRhythmStyle(_:)) {
            let current = RhythmStyle.allCases.firstIndex(of: rhythmSetting.style)
            menuItem.state = menuItem.tag == current ? .on : .off
        } else if menuItem.action == #selector(setHitStyle(_:)) {
            menuItem.state = menuItem.tag == (techniqueSetting.boxedHits ? 1 : 0) ? .on : .off
        } else if menuItem.action == #selector(setBarLengthStyle(_:)) {
            let current = BarLengthStyle.allCases.firstIndex(of: barLengthSetting.style)
            menuItem.state = menuItem.tag == current ? .on : .off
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
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, .rhythm, .zoom]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        switch itemIdentifier {
        case .zoom:
            item.view = zoomControl
            item.label = "Zoom"
        case .rhythm:
            item.view = rhythmControl
            item.label = "Rhythm"
        default:
            return nil
        }
        item.toolTip = item.label
        return item
    }
}

extension NSToolbarItem.Identifier {
    static let zoom = NSToolbarItem.Identifier("zoom")
    static let rhythm = NSToolbarItem.Identifier("rhythm")
}
