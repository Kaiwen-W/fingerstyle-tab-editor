import AppKit

/// The Play menu (S5.4, S5.5). Like the Note menu it shows its keys but never takes them, so a space can
/// be typed in a name; the tab handles them.
@MainActor
enum PlayMenu {
    static func make() -> NSMenu {
        let menu = ShowsKeysOnlyMenu(title: "Play")
        menu.addItem(
            withTitle: "Play", action: #selector(ScoreViewController.togglePlaying(_:)),
            keyEquivalent: " "
        ).keyEquivalentModifierMask = []
        menu.addItem(
            withTitle: "Pause and Go Back",
            action: #selector(ScoreViewController.pauseAndGoBack(_:)), keyEquivalent: " "
        ).keyEquivalentModifierMask = .shift
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Back to Start", action: #selector(ScoreViewController.goBackToStart(_:)),
            keyEquivalent: "")
        func add(
            _ title: String, _ action: Selector, _ key: String = "",
            _ modifiers: NSEvent.ModifierFlags = .option
        ) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key)
                .keyEquivalentModifierMask = modifiers
        }
        menu.addItem(.separator())
        add("Loop", #selector(ScoreViewController.toggleLoop(_:)), "l", .command)
        menu.addItem(.separator())
        add("Slower", #selector(ScoreViewController.playSlower(_:)), "[")
        add("Faster", #selector(ScoreViewController.playFaster(_:)), "]")
        add("Normal Tempo", #selector(ScoreViewController.playAtNormalTempo(_:)), "0")
        menu.addItem(.separator())
        add("Metronome", #selector(ScoreViewController.toggleMetronome(_:)), "m")
        add("Count-in", #selector(ScoreViewController.toggleCountIn(_:)), "c")
        menu.addItem(.separator())
        add("Practice Controls", #selector(ScoreViewController.togglePracticeStrip(_:)))
        return menu
    }
}

extension ScoreViewController {
    /// While a comparison is in the tab's place, that is what plays.
    @objc func togglePlaying(_ sender: Any?) {
        if comparison.isOpen, !playback.isPlaying {
            comparisonPlayback.toggle()
        } else {
            playback.toggle()
        }
    }
    @objc func pauseAndGoBack(_ sender: Any?) {
        if comparison.isOpen, !playback.isPlaying {
            comparisonPlayback.toggle()
        } else {
            playback.toggle(goingBack: true)
        }
    }
    @objc func goBackToStart(_ sender: Any?) { playback.backToStart() }

    @objc func toggleLoop(_ sender: Any?) { playback.toggleLoop() }
    @objc func playSlower(_ sender: Any?) { playback.changeSpeed(faster: false) }
    @objc func playFaster(_ sender: Any?) { playback.changeSpeed(faster: true) }
    @objc func playAtNormalTempo(_ sender: Any?) { playback.set(speed: 1) }
    @objc func toggleMetronome(_ sender: Any?) { playback.toggleMetronome() }
    @objc func toggleCountIn(_ sender: Any?) { playback.toggleCountIn() }

    @objc func togglePracticeStrip(_ sender: Any?) {
        // A field there gives the keyboard back before it goes.
        let editor = view.window?.firstResponder as? NSView
        if isPracticeStripOpen, editor?.isDescendant(of: practiceStrip) == true {
            view.window?.makeFirstResponder(scoreView)
        }
        isPracticeStripOpen.toggle()
    }

    private func connectPracticeStrip() {
        playBar.onPractice = { [weak self] in self?.togglePracticeStrip(nil) }
        scoreView.onLoopDrag = { [weak self] in self?.playback.set(loop: $0) }
        let strip = practiceStrip
        strip.onSpeed = { [weak self] in self?.playback.set(speed: $0) }
        strip.onSwing = { [weak self] in self?.playback.set(swing: $0) }
        strip.onBpm = { [weak self] in self?.playback.set(bpm: $0) }
        strip.onLoop = { [weak self] isOn in
            guard let self else { return }
            let bars = playback.loopBarsShown
            if isOn { select(nil) }
            playback.set(loop: isOn ? bars : nil)
        }
        strip.onFirstBar = { [weak self] in self?.playback.set(firstBar: $0 - 1) }
        strip.onLastBar = { [weak self] in self?.playback.set(lastBar: $0 - 1) }
        strip.onMetronome = { [weak self] _ in self?.playback.toggleMetronome() }
        strip.onCountIn = { [weak self] _ in self?.playback.toggleCountIn() }
        strip.onLeave = { [weak self] in
            guard let self else { return }
            view.window?.makeFirstResponder(scoreView)
        }
    }

    func connectPlayBar() {
        connectPracticeStrip()
        playBar.onPlay = { [weak self] in self?.togglePlaying(nil) }
        comparisonPlayback.score = self
        comparison.onPlay = { [weak self] in self?.comparisonPlayback.toggle() }
        comparison.onSideChange = { [weak self] in self?.comparisonPlayback.sideChanged() }
        playBar.onStart = { [weak self] in self?.playback.backToStart() }
        playBar.songLine.onMove = { [weak self] share in self?.playback.move(toShare: share) }
        playBar.songLine.onStep = { [weak self] bars in
            guard let self else { return }
            _ = handle(KeyStroke(bars > 0 ? .right : .left, .option))
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(pageScrolledByHand),
            name: NSScrollView.didLiveScrollNotification, object: scrollView)
        playback.showSections()
    }

    @objc private func pageScrolledByHand(_ notification: Notification) {
        playback.pageWasScrolledByHand()
    }

    /// Space and ⇧Space, and the practice keys.
    func handlePlayKey(_ key: KeyStroke) -> Bool {
        switch (key.key, key.modifiers) {
        case (.character(" "), []): togglePlaying(nil)
        case (.character(" "), [.shift]): pauseAndGoBack(nil)
        case (.character("l"), [.command]): toggleLoop(nil)
        case (.character("["), [.option]): playSlower(nil)
        case (.character("]"), [.option]): playFaster(nil)
        case (.character("0"), [.option]): playAtNormalTempo(nil)
        case (.character("m"), [.option]): toggleMetronome(nil)
        case (.character("c"), [.option]): toggleCountIn(nil)
        default: return false
        }
        return true
    }

    /// Nil for other menus' items.
    func validatePlayItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(togglePlaying(_:)):
            item.title = playback.isPlaying || comparisonPlayback.isPlaying ? "Pause" : "Play"
        case #selector(pauseAndGoBack(_:)): return playback.isPlaying && !isTypingElsewhere
        case #selector(goBackToStart(_:)), #selector(playSlower(_:)), #selector(playFaster(_:)),
            #selector(playAtNormalTempo(_:)):
            break
        case #selector(toggleLoop(_:)): item.state = playback.loop == nil ? .off : .on
        case #selector(toggleMetronome(_:)): item.state = playback.isMetronomeOn ? .on : .off
        case #selector(toggleCountIn(_:)): item.state = playback.practice.countsIn ? .on : .off
        case #selector(togglePracticeStrip(_:)):
            item.state = isPracticeStripOpen ? .on : .off
            return true
        default: return nil
        }
        return !isTypingElsewhere
    }
}
