import AppKit
import TabKit
import TabRender

/// What was copied, shared by every song window (S3.9). It is kept until the app quits.
@MainActor
final class TabClipboard {
    static let shared = TabClipboard()
    var clip: TabClip?
}

/// Selecting, copying, cutting and pasting (plan.md §5, S3.9).
extension ScoreViewController {
    /// The keys that select, and those that act on what is selected. Returns false for any other.
    func handleSelectionKey(_ key: KeyStroke) -> Bool {
        switch (key.key, key.modifiers) {
        case (.escape, []) where selection != nil: select(nil)
        case (.delete, []) where selection != nil, (.forwardDelete, []) where selection != nil:
            deleteSelected()
        case (.left, [.shift]): extend(.previousBeat)
        case (.right, [.shift]): extend(.nextBeat)
        case (.up, [.shift]): extend(.stringUp)
        case (.down, [.shift]): extend(.stringDown)
        case (.left, [.shift, .option]): extend(.previousBar)
        case (.right, [.shift, .option]): extend(.nextBar)
        case (.left, [.shift, .command]): extend(lineEnd(first: true).map { .move($0) })
        case (.right, [.shift, .command]): extend(lineEnd(first: false).map { .move($0) })
        case (.up, [.shift, .command]): extend(.move(.songStart))
        case (.down, [.shift, .command]): extend(.move(.songEnd))
        case (.character("b"), [.command]): selectBar(nil)
        case (.character("a"), [.command]): selectAll(nil)
        case (.character("c"), [.command]): copy(nil)
        case (.character("x"), [.command]): cut(nil)
        case (.character("v"), [.command]): paste(nil)
        default: return false
        }
        return true
    }

    /// Moves the end of the selection, and the cursor with it.
    private func extend(_ move: SelectionMove?) {
        guard let move else { return }
        let new = cursorMap.extended(selection, from: cursor, move)
        select(new, cursor: new.head)
    }

    /// ⇧-click: the selection reaches to the moment clicked. The voice and string stay.
    func extendSelection(to target: TabLayout.Target) {
        extend(.moment(bar: target.bar, tick: target.tick))
    }

    /// Edit › Select Bar (⌘B): the cursor's bar in both voices. The cursor stays.
    @objc func selectBar(_ sender: Any?) { select(cursorMap.bar(at: cursor)) }

    /// Edit › Select All (⌘A). The cursor and the page stay where they are.
    @objc override func selectAll(_ sender: Any?) { select(cursorMap.everything) }

    @objc func copy(_ sender: Any?) {
        let (clip, message) = editor.copy(selection)
        if let clip { clipboard.clip = clip }
        show(refusal: message)
    }

    @objc func cut(_ sender: Any?) {
        guard !refusesEdit() else { return }
        let (outcome, clip) = editor.cut(selection, at: cursor)
        if let clip { clipboard.clip = clip }
        edit(outcome)
    }

    /// At the selection's start if there is one, otherwise at the cursor.
    @objc func paste(_ sender: Any?) {
        guard !refusesEdit() else { return }
        var place = cursor
        if let selection {
            place = selection.ends.first
            place.voice = cursor.voice
            if selection.isWholeBars {
                place = cursorMap.moved(place, .firstMoment(ofBar: place.bar))
            }
            place.string = cursor.string
        }
        let outcome = editor.paste(clipboard.clip, at: place)
        guard outcome.changed || outcome.message == nil else {
            show(refusal: outcome.message ?? "")
            return
        }
        edit(outcome)
    }

    private func deleteSelected() {
        guard let selection else { return }
        edit(editor.delete(selection, at: cursor))
    }

    /// Text fields answer these themselves while they have the keyboard. Nil for other items.
    func validateSelectionItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(cut(_:)), #selector(copy(_:)), #selector(paste(_:)),
            #selector(selectAll(_:)), #selector(selectBar(_:)):
            return !isTypingElsewhere
        default: return nil
        }
    }
}

extension ScoreView {
    /// What is selected, for drawing (selection C: a very faint block, and blue numbers).
    struct Selected: Equatable {
        var spans: [SelectedSpan]
        var numbers: Set<SelectedNumber>
        /// nil: all of them.
        var strings: ClosedRange<Int>?
    }

    /// The blocks in layout coordinates, one for each line of tab.
    var selectionBlocks: [CGRect] {
        guard let selected, let first = selected.spans.first, let last = selected.spans.last
        else { return [] }
        return layout.lines.compactMap { line in
            let bars = line.bars.filter { (first.bar...last.bar).contains($0.index) }
            guard let firstBar = bars.first, let lastBar = bars.last,
                let topString = line.stringYs.first, let bottomString = line.stringYs.last
            else { return nil }
            var (left, right) = (firstBar.left, lastBar.right)
            if firstBar.index == first.bar, let from = first.from {
                left = Self.edge(before: from, in: firstBar)
            }
            if lastBar.index == last.bar, let to = last.to {
                right = Self.edge(before: to, in: lastBar)
            }
            var (top, bottom) = (topString, bottomString)
            if let strings = selected.strings,
                line.stringYs.indices.contains(strings.upperBound - 1)
            {
                top = line.stringYs[strings.lowerBound - 1]
                bottom = line.stringYs[strings.upperBound - 1]
            }
            return CGRect(
                x: left, y: top - 6, width: max(0, right - left), height: bottom - top + 12)
        }
    }

    /// Just left of a moment's number, or halfway from the moment before where they are close.
    private static func edge(before tick: Int, in bar: TabLayout.Bar) -> CGFloat {
        let x = bar.x(atTick: tick)
        guard let previous = bar.moments.last(where: { $0.tick < tick }) else { return bar.left }
        return max(x - 12, (previous.x + x) / 2)
    }

    /// Behind the tab.
    func drawSelection(in context: CGContext) {
        let color = selectionColor.cgColor
        context.setFillColor(color.copy(alpha: 0.12) ?? color)
        for block in selectionBlocks {
            context.addPath(
                CGPath(roundedRect: block, cornerWidth: 4, cornerHeight: 4, transform: nil))
        }
        context.fillPath()
    }

    private var selectionColor: NSColor { isActive ? .controlAccentColor : .secondaryLabelColor }

    /// The selected numbers in the accent colour. In the background they are drawn like the
    /// others.
    var selectedNumbers: TabDrawing.Highlight? {
        guard let selected, !selected.numbers.isEmpty, isActive else { return nil }
        let places = Dictionary(grouping: selected.numbers, by: \.bar)
        return TabDrawing.Highlight(color: accentTextColor) { bar, note in
            places[bar.index]?.contains {
                $0.string == note.string && abs(bar.x(atTick: $0.tick) - note.frame.midX) < 0.5
            } == true
        }
    }

    /// The accent, lightened in dark mode so it reads as text.
    var accentTextColor: CGColor {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        var color = NSColor.controlAccentColor.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor
            color =
                (accent.blended(withFraction: isDark ? 0.3 : 0.15, of: isDark ? .white : .black)
                ?? accent).cgColor
        }
        return color
    }
}
