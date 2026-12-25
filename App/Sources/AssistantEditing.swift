import AppKit
import TabKit
import TabRender

/// The AI's edits and the tab (S9.7). While the AI prepares one, the song can't be changed; then
/// the comparison takes the tab's place, and only Keep puts the edit in.
extension ScoreViewController {
    static let lockReason = "Locked while the AI prepares a change. Stop unlocks it."

    // MARK: The lock

    /// Says why when the song can't be changed now.
    func refusesEdit() -> Bool {
        if isLocked { show(refusal: Self.lockReason) }
        return isLocked
    }

    /// Locks the tab and gives the song the AI may work on: with the words being written, which
    /// are the player's.
    func lockForAssistant() -> Song {
        _ = finishLyrics()
        chordField.close(returningKeyboard: false)
        graceBox.close(returningKeyboard: false)
        tuningBox.close(returningKeyboard: false)
        editor.stopTyping()
        stopAsking()
        isLocked = true
        return song
    }

    func lockChanged() {
        // Open only with a letter that can't be saved, which then has to wait.
        lyricsBox.textView.isEditable = !isLocked
        if !isLocked, statusMessage == Self.lockReason { clearMessage() }
        showLockNotice()
    }

    private func showLockNotice() { lockNotice.isHidden = !isLocked || comparison.isOpen }

    // MARK: The comparison

    /// Over the page, under the boxes.
    func connectComparison(in page: NSView) {
        for view in [comparison, lockNotice] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isHidden = true
            page.addSubview(view)
        }
        NSLayoutConstraint.activate([
            comparison.topAnchor.constraint(equalTo: scrollView.topAnchor),
            comparison.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            comparison.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            comparison.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            lockNotice.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            lockNotice.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -12),
            lockNotice.widthAnchor.constraint(
                lessThanOrEqualTo: scrollView.widthAnchor, constant: -16),
        ])
        comparison.onClick = { [weak self] in
            guard let self else { return }
            view.window?.makeFirstResponder(scoreView)  // whose keys then come here
        }
        showLookInComparison()
    }

    /// Opens, changes or closes it.
    func show(_ edit: AssistantSession.Edit?, isAnswering: Bool) {
        if let edit {
            if comparison.edit != edit {
                comparisonPlayback.stop()
                select(nil)
                stopAsking()
                comparison.open(edit)
                comparison.songChanged(to: song)
            }
            comparison.isAnswering = isAnswering
        } else if comparison.isOpen {
            comparisonPlayback.stop()
            comparison.close()
        }
        showLockNotice()
    }

    /// Keep: the whole edit, as one step for ⌘Z.
    func putIn(_ kept: AssistantSession.Edit) {
        edit(editor.replaceSong(with: kept.proposal.after, named: "AI Edit", at: cursor))
    }

    func showLookInComparison() {
        comparison.look = .init(
            style: scoreView.tabStyle.forChanges, rhythm: scoreView.rhythm, zoom: scoreView.zoom)
    }

    /// The tab behind the comparison can't be seen, so no key changes it or moves its cursor.
    func handleComparisonKey(_ key: KeyStroke) -> Bool {
        switch (key.key, key.modifiers) {
        case (.left, []): comparison.show(.before)
        case (.right, []): comparison.show(.after)
        case (.up, []): comparison.scroll(by: -40)
        case (.down, []): comparison.scroll(by: 40)
        case (.pageUp, []): comparison.scroll(by: -comparison.pageStep)
        case (.pageDown, []): comparison.scroll(by: comparison.pageStep)
        case (.home, []), (.up, [.command]): comparison.scroll(by: -.greatestFiniteMagnitude)
        case (.end, []), (.down, [.command]): comparison.scroll(by: .greatestFiniteMagnitude)
        case (.escape, []): if !comparison.closeButton.isHidden { comparison.onClose?() }
        case (.character("j"), [.command]): onAsk?()
        case (.character("z"), [.command]): undoEdit(nil)
        case (.character("z"), [.shift, .command]): redoEdit(nil)
        default:
            // Other shortcuts belong to the app's menus.
            return handlePlayKey(key) || !key.modifiers.contains(.command)
        }
        return true
    }
}

/// "Locked while the AI prepares a change", over the foot of the tab.
final class LockNotice: NSView {
    let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    var onStop: (() -> Void)?

    init() {
        super.init(frame: .zero)
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        let title = NSTextField(labelWithString: "Locked while the AI prepares a change")
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        let note = NSTextField(labelWithString: "You can still scroll, play and save.")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        for label in [title, note] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let words = NSStackView(views: [title, note])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        stopButton.controlSize = .small
        stopButton.refusesFirstResponder = true  // the tab keeps the keyboard
        stopButton.target = self
        stopButton.action = #selector(stop)
        let row = NSStackView(views: [icon, words, stopButton])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        wantsLayer = true
        shadow = NSShadow()
        shadow?.shadowBlurRadius = 9
        shadow?.shadowOffset = NSSize(width: 0, height: -3)
        shadow?.shadowColor = .black.withAlphaComponent(0.25)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func stop() { onStop?() }

    /// Clicks on it don't reach the tab behind it.
    override func mouseDown(with event: NSEvent) {}

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor.windowBackgroundColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()
    }
}
