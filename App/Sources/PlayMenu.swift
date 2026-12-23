import AppKit

/// The Play menu (S5.4). Like the Note menu it shows its keys but never takes them, so a space can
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
        return menu
    }
}

extension ScoreViewController {
    @objc func togglePlaying(_ sender: Any?) { playback.toggle() }
    @objc func pauseAndGoBack(_ sender: Any?) { playback.toggle(goingBack: true) }
    @objc func goBackToStart(_ sender: Any?) { playback.backToStart() }

    func connectPlayBar() {
        playBar.onPlay = { [weak self] in self?.playback.toggle() }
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

    /// Space and ⇧Space.
    func handlePlayKey(_ key: KeyStroke) -> Bool {
        switch (key.key, key.modifiers) {
        case (.character(" "), []): togglePlaying(nil)
        case (.character(" "), [.shift]): pauseAndGoBack(nil)
        default: return false
        }
        return true
    }

    /// Nil for other menus' items.
    func validatePlayItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(togglePlaying(_:)): item.title = playback.isPlaying ? "Pause" : "Play"
        case #selector(pauseAndGoBack(_:)): return playback.isPlaying && !isTypingElsewhere
        case #selector(goBackToStart(_:)): break
        default: return nil
        }
        return !isTypingElsewhere
    }
}
