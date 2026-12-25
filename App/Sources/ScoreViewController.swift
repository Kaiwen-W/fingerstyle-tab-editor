import AppKit
import TabKit
import TabRender

/// The area right of the sidebar: a scrolling page with the song header and the tab. Handles
/// zoom, jumping to a bar, and reports which bar is at the top as you scroll.
final class ScoreViewController: NSViewController, NSMenuItemValidation {
    let scrollView = NSScrollView()
    let scoreView: ScoreView
    /// Describes the cursor, along the bottom of the score column.
    let statusBar = NSTextField(labelWithString: "")
    /// Melody | Thumb, at the left end of the status bar (S3.6).
    let voiceSwitch = VoiceSwitch()
    private let statusStrip = StatusStripView()
    /// Play, pause and where the music is, above the status bar (S5.4).
    let playBar = PlayBarView()
    let playback = PlaybackController()
    /// Tempo, loop, metronome and count-in, above the play bar (S5.5).
    let practiceStrip = PracticeStripView()
    var isPracticeStripOpen = false {
        didSet {
            playBar.practiceButton.isOpen = isPracticeStripOpen
            view.needsLayout = true
        }
    }
    /// The Go to box (⌘F), over the page.
    let goTo = GoToPanel()
    /// Asks for a grace note's fret (⇧G).
    let graceBox = GraceNoteBox()
    /// Names the chord above a beat (C, S4.3).
    let chordField = ChordNameField()
    /// The words of the song (⌥L, S4.4).
    let lyricsBox = LyricsBox()
    /// Where the cursor was when the lyrics box was opened.
    var beforeLyrics: TabCursor?
    /// Changes the tuning and capo (S3.8).
    let tuningBox = TuningBox()
    /// The selected beats or bars (S3.9).
    private(set) var selection: TabSelection?
    /// The page follows the pointer while it drags, not the cursor.
    private var isDragging = false
    var clipboard = TabClipboard.shared
    /// F or ⇧W was pressed: the next key is a finger or a hit.
    var waiting: WaitingKey?
    /// A finger was marked, so the tab should show fingers.
    var onFingerAdded: (() -> Void)?
    /// The sidebar's tuning line, which the tuning box opens beside.
    var tuningLine: (() -> NSView?)?
    /// The song as edited so far (S3.2), with its undo list. While it is locked, no edit gets
    /// through, however it was asked for (S9.7).
    var editor: NoteEditor {
        didSet { if isLocked, editor.song != oldValue.song { editor = oldValue } }
    }
    /// The AI is preparing a change (AssistantEditing.swift).
    var isLocked = false {
        didSet { if isLocked != oldValue { lockChanged() } }
    }
    let lockNotice = LockNotice()
    /// The AI's edit beside the song as it is, in the tab's place (S9.7).
    let comparison = ComparisonView()
    let comparisonPlayback = ComparisonPlayback()
    var song: Song { editor.song }
    private(set) var cursorMap: CursorMap
    /// Moving it redraws it, updates the status bar and scrolls the page to keep it in view.
    /// Moving it by hand also makes a half-typed fret final.
    var cursor: TabCursor {
        didSet {
            guard cursor != oldValue else { return }
            if !isEditing {
                editor.stopTyping()
                statusMessage = nil
                waiting = nil
                selection = nil
            }
            chordField.close(returningKeyboard: true)  // it belonged to the old place
            showCursor()
            if isMovingWithMusic {
                onCursorBarChange?(cursor.bar)  // the page follows line by line
            } else {
                keepCursorInView()
            }
        }
    }
    /// Seconds, to tell a quick second digit from a slow one (tests use their own).
    var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    /// Why the last edit couldn't be made; shown instead of the description until the cursor moves.
    var statusMessage: String? {
        didSet { if statusMessage != oldValue { offer([]) } }
    }
    /// Beside a message that offers something to do, at the right end of the status bar.
    let messageButtons = NSStackView()
    private var messageActions: [MessageButton] = []
    private var isEditing = false
    /// The bar the page last scrolled to by itself, until it is scrolled on.
    private var sentTo: (bar: Int, hasArrived: Bool)?
    private var isMovingWithMusic = false

    /// Called with the song after every edit, undo and redo.
    var onSongChange: ((Song) -> Void)?
    /// Called when bars or song settings changed: section places, bar count, tempo, key.
    var onOverviewChange: ((SongOverview) -> Void)?
    /// Called whenever the cursor or the song may have changed (the bar panel follows).
    var onCursorShown: (() -> Void)?
    /// Opens the chat about the song (S9.6).
    var onAsk: (() -> Void)?
    /// What "this bar" means in a question: the bars selected, else the cursor's.
    var placeToAskAbout: AssistantConversation.Place {
        if let selection { .selection(selection.bars) } else { .cursor(bar: cursor.bar) }
    }
    /// Opens the bar panel at a setting (S3.5).
    var onEditBar: ((BarPanelViewController.Row) -> Void)?
    var onToggleBarPanel: (() -> Void)?
    var isBarPanelOpen: (() -> Bool)?
    /// Turns the panel to the note's techniques, or hides it (S3.7).
    var onToggleTechniquePanel: (() -> Void)?
    var isTechniquePanelOpen: (() -> Bool)?
    /// What the sidebar, the song's header and Go to were last told.
    private var overview: SongOverview
    /// Called with the cursor's bar (0-based) after the cursor moves.
    var onCursorBarChange: ((Int) -> Void)?
    var titleLabel: NSTextField { scoreView.titleLabel }
    var bylineLabel: NSTextField { scoreView.bylineLabel }
    var tempoLabel: NSTextField { scoreView.tempoLabel }
    var tuningLabel: NSTextField { scoreView.tuningLabel }

    /// Zoom levels for − and +; a pinch can stop anywhere between the first and last.
    static let zoomSteps: [CGFloat] = [0.5, 0.75, 0.9, 1, 1.25, 1.5, 2]
    /// Called with the first bar (0-based) of the line at the top, whenever the page scrolls.
    var onTopBarChange: ((Int) -> Void)?
    var onZoomChange: ((CGFloat) -> Void)?
    /// Jumps glide unless the Mac is set to reduce motion (tests turn it off).
    var animatesScrolling = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    init(song: Song, overview: SongOverview) {
        self.overview = overview
        scoreView = ScoreView(song: song, overview: overview)
        let track = overview.guitarTracks.first?.trackIndex ?? 0
        editor = NoteEditor(song: song, track: track)
        cursorMap = CursorMap(song: song, track: track)
        cursor = cursorMap.start
        super.init(nibName: nil, bundle: nil)
        playback.score = self
        goTo.search = GoTo(song: song, title: overview.title)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scoreView.autoresizingMask = [.width]
        scrollView.documentView = scoreView
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        scoreView.onMagnify = { [weak self] amount in
            guard let self else { return }
            zoom = (zoom * (1 + amount) * 100).rounded() / 100
        }
        // The tab scrolls only below the toolbar, which sits on a solid strip in the page's
        // colour with a thin line under it, so the tab never shows through it.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        // A starting size, so the split view gives this column the room left by the sidebar.
        let page = PageBackgroundView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        statusBar.font = .systemFont(ofSize: 12)
        statusBar.lineBreakMode = .byTruncatingTail
        statusBar.cell?.truncatesLastVisibleLine = true
        statusBar.allowsExpansionToolTips = true  // all of it, when the pointer rests on it
        voiceSwitch.target = self
        voiceSwitch.action = #selector(switchVoice(_:))
        for view in [
            scrollView, practiceStrip, playBar, statusStrip, voiceSwitch, statusBar, messageButtons,
            goTo,
        ] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        page.addSubview(scrollView)
        practiceStrip.isHidden = true
        page.addSubview(practiceStrip)
        page.addSubview(playBar)
        page.addSubview(statusStrip)
        statusStrip.addSubview(voiceSwitch)
        statusStrip.addSubview(statusBar)
        messageButtons.spacing = 6
        messageButtons.isHidden = true
        statusStrip.addSubview(messageButtons)
        connectLyricsBox(in: page)
        connectComparison(in: page)
        page.addSubview(goTo)
        page.addSubview(graceBox)
        page.addSubview(tuningBox)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: page.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: practiceStrip.topAnchor),
            practiceStrip.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            practiceStrip.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            practiceStrip.bottomAnchor.constraint(equalTo: playBar.topAnchor),
            practiceStripHeight,
            playBar.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            playBar.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            playBar.bottomAnchor.constraint(equalTo: statusStrip.topAnchor),
            playBarHeight,
            statusStrip.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            statusStrip.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            statusStrip.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            statusStrip.heightAnchor.constraint(equalToConstant: 28),
            voiceSwitch.leadingAnchor.constraint(equalTo: statusStrip.leadingAnchor, constant: 8),
            voiceSwitch.centerYAnchor.constraint(equalTo: statusStrip.centerYAnchor),
            statusBar.leadingAnchor.constraint(equalTo: voiceSwitch.trailingAnchor, constant: 10),
            statusBar.trailingAnchor.constraint(
                lessThanOrEqualTo: messageButtons.leadingAnchor, constant: -4),
            messageButtons.trailingAnchor.constraint(
                equalTo: statusStrip.trailingAnchor, constant: -10),
            messageButtons.centerYAnchor.constraint(equalTo: statusStrip.centerYAnchor),

            statusBar.centerYAnchor.constraint(equalTo: statusStrip.centerYAnchor, constant: 0.5),
            goTo.topAnchor.constraint(equalTo: scrollView.topAnchor),
            goTo.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            goTo.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            goTo.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
        ])
        statusBar.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view = page

        scoreView.onKey = { [weak self] key in self?.handle(key) ?? false }
        scoreView.onClick = { [weak self] target in self?.click(target) }
        scoreView.onDoubleClickName = { [weak self] bar in
            guard let self, finishLyrics() else { return }
            editSectionName(ofBar: bar)
        }
        scoreView.onSelect = { [weak self] target, isDragging in
            guard self?.lyricsBox.isOpen == false else {
                self?.lyricsBox.focus()
                return
            }
            self?.isDragging = isDragging
            self?.extendSelection(to: target)
            self?.isDragging = false
        }
        scoreView.onActiveChange = { [weak self] _ in self?.showCursor() }
        goTo.onGo = { [weak self] result in
            if let note = result.note {
                self?.go(to: note)
            } else {
                self?.go(toBar: result.bar)
            }
        }
        goTo.onClose = { [weak self] in
            guard let self else { return }
            view.window?.makeFirstResponder(scoreView)
        }
        graceBox.onAdd = { [weak self] fret, join in
            self?.addGrace(fret: fret, join: join) ?? false
        }
        graceBox.onClose = { [weak self] returnsKeyboard in
            guard let self, returnsKeyboard else { return }
            view.window?.makeFirstResponder(scoreView)
        }
        connectTuningBox()
        connectChordField()
        connectPlayBar()
        showCursor()
    }

    // MARK: The cursor

    private func showCursor() {
        scoreView.cursor = playback.isPlaying ? nil : cursor
        scoreView.selected = selection.map {
            ScoreView.Selected(
                spans: cursorMap.spans(of: $0), numbers: cursorMap.numbers(in: $0),
                strings: $0.strings(of: scoreView.layout.lines.first?.stringYs.count ?? 0))
        }
        voiceSwitch.selectedSegment = cursor.voice
        voiceSwitch.isActive = scoreView.isActive
        let hint = editor.waitingHint(at: cursor, time: clock())
        statusBar.stringValue =
            statusMessage ?? playback.status ?? lyricsPrompt ?? chordPrompt ?? waiting?.prompt
            ?? selection.map(
                cursorMap.status)
            ?? cursorMap.status(cursor)
            + (hint.map { " · type another digit within a moment for \($0)" } ?? "")
        statusBar.textColor = scoreView.isActive ? .labelColor : .secondaryLabelColor
        playback.showPlace()
        onCursorShown?()
    }

    /// What a key does to the cursor (plan.md §5, "S3.1 Move" and "Go to"). Returns false for
    /// keys the tab doesn't use, so they reach the rest of the app.
    func handle(_ key: KeyStroke) -> Bool {
        if comparison.isOpen { return handleComparisonKey(key) }
        if lyricsBox.isOpen {  // the keyboard belongs to the box
            lyricsBox.focus()
            return !key.modifiers.contains(.command)
        }
        if handleWaitedForKey(key) || handleSelectionKey(key) { return true }
        let modifiers = key.modifiers
        switch (key.key, modifiers) {
        case (.character("z"), [.command]):
            undoEdit(nil)
            return true
        case (.character("j"), [.command]):
            onAsk?()
            return true
        case (.character("z"), [.shift, .command]):
            redoEdit(nil)
            return true
        case (.character(let character), []) where character.isASCII && character.isWholeNumber:
            type(digit: character.wholeNumberValue ?? 0)
            return true
        case (.delete, []), (.forwardDelete, []):
            edit(editor.deleteNote(at: cursor))
            return true
        case (.escape, []):
            if let outcome = editor.cancelTyping(time: clock()) { edit(outcome) }
            return true
        default:
            break
        }
        if handlePlayKey(key) || handleNoteKey(key) || handleTechniqueKey(key)
            || handleHitKey(key) || handleDynamicKey(key)
            || handleChordKey(key) || handleLyricsKey(key) || handleBarKey(key)
        {
            return true
        }
        // ⇧ only ever extends a selection (SelectionEditing.swift); ⌃ belongs to macOS.
        guard !modifiers.contains(.shift), !modifiers.contains(.control) else { return false }
        let move: CursorMove?
        switch (key.key, modifiers) {
        case (.left, []): move = .previousMoment
        case (.right, []): move = .nextMoment
        case (.up, []): move = .stringUp
        case (.down, []): move = .stringDown
        case (.left, [.option]): move = .previousBar
        case (.right, [.option]): move = .nextBar
        case (.left, [.command]): move = lineEnd(first: true)
        case (.right, [.command]): move = lineEnd(first: false)
        case (.up, [.command]), (.home, []): move = .songStart
        case (.down, [.command]), (.end, []): move = .songEnd
        case (.tab, []): move = .otherVoice
        case (.up, [.option]): move = .voice(0)
        case (.down, [.option]): move = .voice(1)
        case (.left, [.option, .command]): move = .previousSection
        case (.right, [.option, .command]): move = .nextSection
        case (.pageUp, []):
            scrollPage(down: false)
            return true
        case (.pageDown, []):
            scrollPage(down: true)
            return true
        case (.character("f"), [.command]):
            // Words move with their notes.
            goTo.search = GoTo(song: song, title: overview.title)
            goTo.open()
            return true
        default: move = nil
        }
        guard let move else { return false }
        select(nil)  // even where the cursor can go no further
        cursor = cursorMap.moved(cursor, move)
        switch move {
        case .stringUp, .stringDown, .otherVoice, .voice: break  // the music plays on
        default: playback.cursorWasPlaced()
        }
        return true
    }

    // MARK: Selecting (S3.9; the keys and commands are in SelectionEditing.swift)

    /// Selects this, or nothing, and moves the cursor there if it should go along.
    func select(_ new: TabSelection?, cursor place: TabCursor? = nil) {
        if new != nil { playback.pauseToEdit() }
        guard new != nil || selection != nil else { return }
        editor.stopTyping()
        statusMessage = nil
        waiting = nil
        selection = new
        if let place, place != cursor {
            isEditing = true
            cursor = place
            isEditing = false
        } else {
            showCursor()
        }
    }

    // MARK: Voices (S3.6)

    /// Puts the cursor in voice 1 (0) or 2 (1), at the beat sounding there or in the same place.
    func choose(voice: Int) {
        select(nil)
        cursor = cursorMap.moved(cursor, .voice(voice))
        showCursor()
    }

    /// The Melody | Thumb switch. The keyboard goes back to the tab.
    @objc private func switchVoice(_ sender: NSSegmentedControl) {
        choose(voice: sender.selectedSegment)
        view.window?.makeFirstResponder(scoreView)
    }

    // MARK: Editing (S3.2)

    /// A digit goes into the tab at once; a 1 or a 2 shows a hint while a second digit can
    /// still join it, and the hint goes when that moment has passed.
    private func type(digit: Int) {
        select(nil)
        edit(editor.type(digit: digit, at: cursor, time: clock()))
        guard editor.waitingHint(at: cursor, time: clock()) != nil else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(NoteEditor.joinWindow + 0.05))
            self?.refreshStatus()
        }
    }

    /// Why something can't be done here, until the cursor moves.
    func show(refusal: String) {
        statusMessage = refusal
        showCursor()
    }

    func clearMessage() {
        statusMessage = nil
        showCursor()
    }

    func edit(_ outcome: EditOutcome) {
        guard !refusesEdit() else { return }
        playback.pauseToEdit()
        waiting = nil
        statusMessage = outcome.message
        if outcome.changed { songChanged() }
        place(outcome.cursor)
    }

    /// The tab is laid out again and the cursor's moments worked out again.
    private func songChanged() {
        chordField.close(returningKeyboard: true)
        selection = nil
        cursorMap = CursorMap(song: editor.song, track: editor.track)
        playback.songChanged()
        let structureChanged =
            scoreView.song.measureHeaders != editor.song.measureHeaders
            || scoreView.song.header != editor.song.header
        let tuningChanged =
            scoreView.song.tracks.map(\.tuning) != editor.song.tracks.map(\.tuning)
            || scoreView.song.tracks.map(\.capo) != editor.song.tracks.map(\.capo)
        // Before the tab is laid out, which also places the header's words.
        if structureChanged || tuningChanged { showOverview() }
        scoreView.song = editor.song
        tuningBox.show(editor.trackSettings)
        comparison.songChanged(to: editor.song)
        onSongChange?(editor.song)
    }

    /// Bars or the tuning were changed: the sidebar, the song's header and Go to follow.
    private func showOverview() {
        overview = SongOverview(editor.song, fileName: overview.title)
        scoreView.showTempo(of: overview)
        if let track = overview.guitarTracks.first(where: { $0.trackIndex == editor.track }) {
            scoreView.tuningLabel.stringValue = track.tuningLine
        }
        goTo.search = GoTo(song: editor.song, title: overview.title)
        onOverviewChange?(overview)
    }

    /// Shows `text` in the status bar for `seconds`, or until the cursor moves.
    struct MessageButton {
        var title: String
        var action: () -> Void
    }

    func showMessage(_ text: String, seconds: Double, buttons: [MessageButton] = []) {
        statusMessage = text
        offer(buttons)
        showCursor()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, statusMessage == text else { return }
            statusMessage = nil
            showCursor()
        }
    }

    /// The buttons beside the message; they go when it goes.
    private func offer(_ buttons: [MessageButton]) {
        messageActions = buttons
        for view in messageButtons.arrangedSubviews { view.removeFromSuperview() }
        for (index, button) in buttons.enumerated() {
            let view = NSButton(
                title: button.title, target: self, action: #selector(messageButtonPressed))
            view.controlSize = .small
            view.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            view.refusesFirstResponder = true  // the tab keeps the keyboard
            view.tag = index
            messageButtons.addArrangedSubview(view)
        }
        messageButtons.isHidden = buttons.isEmpty
    }

    @objc private func messageButtonPressed(_ sender: NSButton) {
        guard messageActions.indices.contains(sender.tag) else { return }
        messageActions[sender.tag].action()
    }

    /// Moves the cursor for an edit, without ending a half-typed fret.
    func place(_ cursor: TabCursor) {
        isEditing = true
        self.cursor = cursor
        isEditing = false
        showCursor()
        keepCursorInView()  // its line may have moved or grown
    }

    func refreshStatus() {
        showCursor()
    }

    /// Edit › Undo (⌘Z): takes back the last edit and puts the cursor back where it was.
    @objc func undoEdit(_ sender: Any?) {
        guard !refusesEdit() else { return }
        if lyricsBox.isOpen { return lyricsBox.undo() }
        if chordField.restore() { return }  // first what is being typed
        chordField.close(returningKeyboard: true)
        guard let cursor = editor.undo() else { return }
        playback.pauseToEdit()
        statusMessage = nil
        waiting = nil
        songChanged()
        place(cursor)
    }

    /// Edit › Redo (⇧⌘Z).
    @objc func redoEdit(_ sender: Any?) {
        guard !refusesEdit() else { return }
        if lyricsBox.isOpen { return lyricsBox.redo() }
        guard let cursor = editor.redo() else { return }
        playback.pauseToEdit()
        statusMessage = nil
        waiting = nil
        songChanged()
        place(cursor)
    }

    /// Undo and Redo are named after the edit ("Undo Typing") and greyed out with nothing to do.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoEdit(_:)):
            if lyricsBox.isOpen {
                menuItem.title = "Undo Typing"
                return lyricsBox.canUndo
            }
            if chordField.hasTyped {
                menuItem.title = "Undo Typing"
                return true
            }
            menuItem.title = editor.undoName.map { "Undo \($0)" } ?? "Undo"
            return editor.undoName != nil
        case #selector(redoEdit(_:)):
            if lyricsBox.isOpen {
                menuItem.title = "Redo Typing"
                return lyricsBox.canRedo
            }
            menuItem.title = editor.redoName.map { "Redo \($0)" } ?? "Redo"
            return editor.redoName != nil
        default:
            return validatePlayItem(menuItem) ?? validateSelectionItem(menuItem)
                ?? validateNoteItem(menuItem)
                ?? validateVoiceItem(menuItem)
                ?? validateHitItem(menuItem) ?? validateDynamicItem(menuItem)
                ?? validateChordItem(menuItem)
                ?? validateLyricsItem(menuItem)
                ?? validateTechniqueItem(menuItem)
                ?? validateBarItem(menuItem) ?? true
        }
    }

    /// ⌘← and ⌘→: the first moment of the cursor's line, or the last.
    func lineEnd(first: Bool) -> CursorMove? {
        let layout = scoreView.layout
        guard let line = layout.lineIndex(ofBar: cursor.bar).map({ layout.lines[$0] }),
            let bar = first ? line.bars.first?.index : line.bars.last?.index
        else { return nil }
        return first ? .firstMoment(ofBar: bar) : .lastMoment(ofBar: bar)
    }

    /// A click on a number moves there and takes its voice; a click among the stems above or
    /// below the strings chooses voice 1 or 2 at that moment, keeping the string.
    private func click(_ target: TabLayout.Target) {
        if lyricsBox.isOpen { return moveTextCursor(to: target) }
        select(nil)
        stopAsking()
        if let voice = target.voice {
            let there = cursorMap.cursor(
                bar: target.bar, tick: target.tick, string: cursor.string, voice: voice)
            cursor = cursorMap.moved(there, .voice(voice))
        } else {
            cursor = cursorMap.cursor(
                bar: target.bar, tick: target.tick, string: target.string, voice: cursor.voice)
        }
        playback.cursorWasPlaced()
    }

    /// Go to: the bar's first moment, keeping the string, scrolled to and highlighted.
    private func go(toBar bar: Int) {
        select(nil)
        let index = min(max(bar - 1, 0), cursorMap.barCount - 1)
        cursor = cursorMap.moved(cursor, .firstMoment(ofBar: index))
        jump(toBar: index)
        onCursorBarChange?(index)
        playback.cursorWasPlaced()
    }

    // MARK: Playing (S5.4; see PlaybackController)

    /// What belongs to editing is put away.
    func prepareToPlay() {
        select(nil)
        editor.stopTyping()
        chordField.close(returningKeyboard: true)
        stopAsking()
    }

    /// The cursor goes along with the music, on its string and in its voice.
    func moveWithMusic(to place: TabCursor) {
        isMovingWithMusic = true
        cursor = place
        isMovingWithMusic = false
    }

    /// The line being played goes to the top of the page.
    func glide(toLineOf bar: Int) {
        scroll(toBar: bar, animated: animatesScrolling, seconds: 0.35)
    }

    /// Scrolls just enough to show the cursor's whole line (the first line scrolls to the very
    /// top, so the song's title shows too), then tells the sidebar where the cursor is.
    func keepCursorInView() {
        defer { onCursorBarChange?(cursor.bar) }
        guard !isDragging, let wanted = scoreView.cursorLineFrame() else { return }
        if lyricsBox.isOpen { return keepAboveLyricsBox(wanted) }
        let visible = scrollView.documentVisibleRect
        guard !visible.contains(wanted) else { return }
        if scoreView.layout.lineIndex(ofBar: cursor.bar) == 0 {
            scroll(toPageY: 0, animated: false)
        } else if wanted.minY < visible.minY || wanted.height > visible.height {
            scroll(toPageY: wanted.minY - 8, animated: false)
        } else {
            scroll(toPageY: wanted.maxY + 8 - visible.height, animated: false)
        }
    }

    /// The line with its words, which stand lowest in it, above the lyrics box.
    private func keepAboveLyricsBox(_ line: CGRect) {
        let clip = scrollView.contentView.bounds
        let room = clip.height - scrollView.contentInsets.bottom
        let isFirst = scoreView.layout.lineIndex(ofBar: cursor.bar) == 0
        if isFirst, line.maxY <= room {
            scroll(toPageY: 0, animated: false)
        } else if line.maxY + 8 > clip.minY + room || line.height > room {
            scroll(toPageY: line.maxY + 8 - room, animated: false)
        } else if line.minY < clip.minY {
            scroll(toPageY: line.minY - 8, animated: false)
        }
    }

    /// Page Up and Page Down: a screen at a time, keeping a little of the last one.
    private func scrollPage(down: Bool) {
        let visible = scrollView.documentVisibleRect
        let step = max(40, visible.height - 40)
        playback.pageWasScrolledByHand()
        scroll(toPageY: visible.minY + (down ? step : -step), animated: false)
    }

    /// The least the page keeps: the tuning box has to fit on it.
    private static let leastPage = TuningBox.size.height + 16
    private lazy var playBarHeight = playBar.heightAnchor.constraint(
        equalToConstant: PlayBarView.height)
    private lazy var practiceStripHeight = practiceStrip.heightAnchor.constraint(
        equalToConstant: 0)

    /// In a very short window the practice controls and then the play bar leave their room to the
    /// page (the keys still work).
    override func viewWillLayout() {
        super.viewWillLayout()
        let room = view.bounds.height - view.safeAreaInsets.top - 28
        let fits = room - PlayBarView.height >= Self.leastPage
        if fits == playBar.isHidden {
            playBar.isHidden = !fits
            playBarHeight.constant = fits ? PlayBarView.height : 0
        }
        let wanted = practiceStrip.height(forWidth: view.bounds.width)
        let shows =
            isPracticeStripOpen && room - PlayBarView.height - wanted >= Self.leastPage
        let height = shows ? wanted : 0
        if practiceStripHeight.constant != height {
            practiceStrip.isHidden = !shows
            practiceStripHeight.constant = height
        }
    }

    private var hasScrolledToTop = false

    override func viewDidLayout() {
        super.viewDidLayout()
        if graceBox.isOpen { placeGraceBox() }
        if tuningBox.isOpen { placeTuningBox() }
        // The page starts at its top (below the toolbar), once the insets are known.
        if !hasScrolledToTop, scoreView.frame.width > 0 {
            hasScrolledToTop = true
            scroll(toPageY: 0, animated: false)
        }
    }

    /// Shows another guitar track.
    func show(_ track: SongOverview.GuitarTrack) {
        playback.stop()
        comparisonPlayback.stop()
        tuningBox.close(returningKeyboard: true)
        chordField.close(returningKeyboard: true)
        waiting = nil
        selection = nil
        // Another track: its own cursor and undo list (one guitar track is edited at a time).
        editor = NoteEditor(song: editor.song, track: track.trackIndex)
        cursorMap = CursorMap(song: editor.song, track: track.trackIndex)
        statusMessage = nil
        playback.songChanged()
        scoreView.show(track)
        cursor = cursorMap.start
        showCursor()
    }

    // MARK: Zoom

    /// 1 = 100%, kept between 50% and 200%. The bar at the top stays at the top.
    var zoom: CGFloat {
        get { scoreView.zoom }
        set {
            let clamped = min(max(newValue, Self.zoomSteps[0]), Self.zoomSteps.last ?? 2)
            guard clamped != scoreView.zoom else { return }
            let bar = topBar
            scoreView.zoom = clamped
            showLookInComparison()
            if let bar, scoreView.layout.lineIndex(ofBar: bar) != 0 {
                scroll(toBar: bar, animated: false)
            }
            onZoomChange?(clamped)
        }
    }

    /// How rhythm is drawn. The bar at the top stays at the top.
    var rhythm: RhythmStyle {
        get { scoreView.rhythm }
        set {
            guard newValue != scoreView.rhythm else { return }
            let bar = topBar
            scoreView.rhythm = newValue
            showLookInComparison()
            if let bar, scoreView.layout.lineIndex(ofBar: bar) != 0 {
                scroll(toBar: bar, animated: false)
            }
        }
    }

    /// How bars that don't add up are shown. The bar at the top stays at the top.
    var barLengths: BarLengthStyle {
        get { scoreView.barLengths }
        set {
            guard newValue != scoreView.barLengths else { return }
            let bar = topBar
            scoreView.barLengths = newValue
            if let bar, scoreView.layout.lineIndex(ofBar: bar) != 0 {
                scroll(toBar: bar, animated: false)
            }
        }
    }

    /// Turning fingerings on can change how many bars fit on a line.
    var tabStyle: TabStyle {
        get { scoreView.tabStyle }
        set {
            guard newValue != scoreView.tabStyle else { return }
            let bar = topBar
            scoreView.tabStyle = newValue
            showLookInComparison()
            if let bar, scoreView.layout.lineIndex(ofBar: bar) != 0 {
                scroll(toBar: bar, animated: false)
            }
        }
    }

    func zoomIn() {
        zoom = Self.zoomSteps.first { $0 > zoom + 0.001 } ?? zoom
    }

    func zoomOut() {
        zoom = Self.zoomSteps.last { $0 < zoom - 0.001 } ?? zoom
    }

    func resetZoom() {
        zoom = 1
    }

    // MARK: Scrolling

    /// Scrolls the line holding `bar` (0-based) to the top and highlights the bar. The first line
    /// scrolls all the way up, so the song's title shows too.
    func jump(toBar bar: Int) {
        playback.pageWasScrolledByHand()
        scroll(toBar: bar, animated: animatesScrolling)
        scoreView.flash(bar: bar)
    }

    /// The bar at the top of the visible page: the one the page was sent to while its line is
    /// there (a section can start in the middle of a line), otherwise the line's first.
    var topBar: Int? {
        let first = scoreView.firstBar(atY: visibleTop + 12)
        guard let first, let sentTo, isSameLine(first, sentTo.bar) else { return first }
        return sentTo.bar
    }

    private func isSameLine(_ one: Int, _ other: Int) -> Bool {
        scoreView.layout.lineIndex(ofBar: one) == scoreView.layout.lineIndex(ofBar: other)
    }

    private var visibleTop: CGFloat {
        scrollView.contentView.bounds.minY + scrollView.contentView.contentInsets.top
    }

    private func scroll(toBar bar: Int, animated: Bool, seconds: Double = 0.25) {
        guard let lineTop = scoreView.lineTop(ofBar: bar) else { return }
        sentTo = (bar, false)
        let isFirstLine = scoreView.layout.lineIndex(ofBar: bar) == 0
        scroll(toPageY: isFirstLine ? 0 : lineTop - 8, animated: animated, seconds: seconds)
    }

    /// Puts page height `y` just below the toolbar (or as close as the page allows).
    private func scroll(toPageY y: CGFloat, animated: Bool, seconds: Double = 0.25) {
        let clip = scrollView.contentView
        let wanted = NSRect(
            origin: NSPoint(x: 0, y: y - clip.contentInsets.top), size: clip.bounds.size)
        let origin = clip.constrainBoundsRect(wanted).origin
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = seconds
                clip.animator().setBoundsOrigin(origin)
            }
        } else {
            clip.scroll(to: origin)
        }
        scrollView.reflectScrolledClipView(clip)
    }

    @objc private func didScroll(_ notification: Notification) {
        guard let bar = topBar else { return }
        // Once it has been there, scrolling on ends it.
        if let sent = sentTo {
            if isSameLine(bar, sent.bar) {
                sentTo?.hasArrived = true
            } else if sent.hasArrived {
                sentTo = nil
            }
        }
        onTopBarChange?(bar)
    }
}

/// The strip under the page holding the status bar: the window's colour with a line on top.
private final class StatusStripView: NSView {
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // Views aren't clipped to their bounds, and dirtyRect can reach past them.
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.minX, y: bounds.maxY - 1, width: bounds.width, height: 1)
            .fill(using: .sourceOver)
    }
}

/// The page's colour across the whole score column, including behind the toolbar, with a thin
/// line along the toolbar's bottom edge.
private final class PageBackgroundView: NSView {
    override var isOpaque: Bool { true }

    override func layout() {
        super.layout()
        needsDisplay = true  // the toolbar's height may have changed
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        NSColor.separatorColor.setFill()
        NSRect(
            x: bounds.minX, y: bounds.maxY - safeAreaInsets.top, width: bounds.width, height: 1
        ).fill(using: .sourceOver)
    }
}
