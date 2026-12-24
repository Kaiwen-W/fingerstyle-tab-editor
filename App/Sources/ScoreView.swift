import AppKit
import TabKit
import TabRender

/// The scrolling page right of the sidebar: the song header (title, artist, tempo, tuning), then
/// the tab. The tab is re-laid out whenever the width or the zoom changes, so bars always fit the
/// window and the page never scrolls sideways.
final class ScoreView: NSView {
    /// Space left and right of the header and the tab.
    static let margin: CGFloat = 28

    let titleLabel = NSTextField(labelWithString: "")
    let bylineLabel = NSTextField(labelWithString: "")
    let tempoLabel = NSTextField(labelWithString: "")
    let tuningLabel = NSTextField(labelWithString: "")
    private let separator = NSBox()

    /// Changing it (an edit) lays the tab out again.
    var song: Song {
        didSet { if song != oldValue { relayout() } }
    }
    private(set) var trackIndex: Int
    private(set) var layout: TabLayout
    /// Where the tab's top-left corner sits on the page.
    private(set) var tabOrigin = CGPoint(x: margin, y: 0)
    /// The tint over a bar just jumped to; it fades away by itself.
    private(set) var highlight: NSView?
    /// 1 = 100%. Changing it lays the tab out again.
    var zoom: CGFloat = 1 {
        didSet { if zoom != oldValue { relayout() } }
    }
    /// How rhythm is drawn (S2.3). Changing it lays the tab out again.
    var rhythm: RhythmStyle = .aboveAndBelow {
        didSet { if rhythm != oldValue { relayout() } }
    }
    var tabStyle = TabStyle.standard {
        didSet { if tabStyle != oldValue { relayout() } }
    }
    /// How bars that don't add up are shown (S3.4).
    var barLengths = BarLengthStyle.quiet {
        didSet { if barLengths != oldValue { relayout() } }
    }
    /// Which bars don't add up, worked out with each layout.
    private(set) var barCheck: BarCheck
    /// The editing cursor, drawn as an outlined slot (cursor A); nil draws none.
    var cursor: TabCursor? {
        didSet {
            guard cursor != oldValue else { return }
            for rect in [cursorRegion(for: oldValue), cursorRegion(for: cursor)] {
                if let rect { setNeedsDisplay(rect) }
            }
        }
    }
    /// What is being played; nil when nothing is.
    var playing: Playing? {
        didSet { if playing != oldValue { redrawPlaying(from: oldValue) } }
    }
    /// The looped bars (S5.5; drawn in LoopMarks).
    var loop: ClosedRange<Int>? {
        didSet {
            guard loop != oldValue else { return }
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
    /// An end of the loop was dragged.
    var onLoopDrag: ((ClosedRange<Int>) -> Void)?
    private var draggedLoopEnd: LoopEnd?
    /// One block for each line of tab the selection reaches (page coordinates).
    var selectionFrames: [CGRect] { selectionBlocks.map(pageRect) }
    /// The word being written (S4.4).
    var writtenWord: LyricNote? {
        didSet { if writtenWord != oldValue { needsDisplay = true } }
    }
    var selected: Selected? {
        didSet { if selected != oldValue { needsDisplay = true } }
    }
    /// False while the window is in the background: the cursor turns grey.
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            if let rect = cursorRegion(for: cursor) { setNeedsDisplay(rect) }
            if selected != nil { needsDisplay = true }
            onActiveChange?(isActive)
        }
    }
    var onActiveChange: ((Bool) -> Void)?
    /// A key pressed while the tab has the keyboard; returns false for keys it doesn't use.
    var onKey: ((KeyStroke) -> Bool)?
    /// A click on the tab, as the bar, moment and string nearest to it.
    var onClick: ((TabLayout.Target) -> Void)?
    /// A double click on the section name of a bar.
    var onDoubleClickName: ((_ bar: Int) -> Void)?
    /// A double click on a chord name (S4.3).
    var onDoubleClickChord: ((_ bar: Int, _ tick: Int) -> Void)?
    /// The tab was laid out again: what stands on the page has to move with it.
    var onLayOut: (() -> Void)?
    /// ⇧-click, or dragging to another moment: selects up to there.
    var onSelect: ((_ target: TabLayout.Target, _ isDragging: Bool) -> Void)?
    /// Where the button went down on the tab, until the pointer is dragged to another moment.
    private var pressed: TabLayout.Target?
    private var isDragging = false

    var cursorColor: NSColor { isActive ? .controlAccentColor : .tertiaryLabelColor }

    /// A trackpad pinch: how much bigger (0.1 = 10%) or smaller (negative) to make the tab.
    var onMagnify: ((CGFloat) -> Void)?

    private var laidOutWidth: CGFloat = -1
    private var contentHeight: CGFloat = 0

    init(song: Song, overview: SongOverview) {
        self.song = song
        trackIndex = overview.guitarTracks.first?.trackIndex ?? 0
        layout = TabLayout(song: song, track: trackIndex, width: 0)
        barCheck = BarCheck(song: song, track: trackIndex)
        super.init(frame: .zero)

        titleLabel.stringValue = overview.title
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        bylineLabel.stringValue = overview.byline
        bylineLabel.font = .systemFont(ofSize: 12)
        bylineLabel.textColor = .secondaryLabelColor
        showTempo(of: overview)
        tempoLabel.font = .systemFont(ofSize: 11)
        tuningLabel.stringValue = overview.guitarTracks.first?.tuningLine ?? ""
        tuningLabel.font = .systemFont(ofSize: 11)
        tuningLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, bylineLabel] {
            label.lineBreakMode = .byTruncatingTail
        }
        separator.boxType = .separator
        for subview in [titleLabel, bylineLabel, tempoLabel, tuningLabel, separator] {
            addSubview(subview)
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    /// The tempo and key the song starts with, at the top right.
    func showTempo(of overview: SongOverview) {
        tempoLabel.stringValue = [overview.tempo, overview.key].joined(separator: " · ")
        needsLayout = true
    }

    /// Shows another guitar track's tab and tuning.
    func show(_ track: SongOverview.GuitarTrack) {
        trackIndex = track.trackIndex
        tuningLabel.stringValue = track.tuningLine
        relayout()
    }

    // MARK: Layout

    /// The scroll view sets the width; the height follows from the tab.
    override func setFrameSize(_ newSize: NSSize) {
        if newSize.width != laidOutWidth {
            layOut(width: newSize.width)
        }
        super.setFrameSize(NSSize(width: newSize.width, height: contentHeight))
        onLayOut?()
        if loop != nil { window?.invalidateCursorRects(for: self) }
    }

    private func relayout() {
        laidOutWidth = -1
        setFrameSize(frame.size)
        needsDisplay = true
    }

    private func layOut(width: CGFloat) {
        laidOutWidth = width
        let left = Self.margin
        let right = width - Self.margin
        for label in [titleLabel, bylineLabel, tempoLabel, tuningLabel] {
            label.sizeToFit()
        }
        // Tempo and tuning on the right; title and byline on the left, cut short before them.
        tuningLabel.frame.origin = CGPoint(
            x: right - tuningLabel.frame.width,
            y: 12 + titleLabel.frame.height + 3 + bylineLabel.frame.height
                - tuningLabel.frame.height - 1)
        tempoLabel.frame.origin = CGPoint(
            x: right - tempoLabel.frame.width,
            y: tuningLabel.frame.minY - 3 - tempoLabel.frame.height)
        titleLabel.frame = CGRect(
            x: left, y: 12,
            width: max(0, min(titleLabel.frame.width, tempoLabel.frame.minX - 16 - left)),
            height: titleLabel.frame.height)
        bylineLabel.frame = CGRect(
            x: left, y: titleLabel.frame.maxY + 3,
            width: max(0, min(bylineLabel.frame.width, tuningLabel.frame.minX - 16 - left)),
            height: bylineLabel.frame.height)
        separator.frame = CGRect(
            x: left, y: bylineLabel.frame.maxY + 12, width: max(0, right - left), height: 1)

        tabOrigin = CGPoint(x: left, y: separator.frame.maxY + 18)
        barCheck = BarCheck(song: song, track: trackIndex)
        layout = TabLayout(
            song: song, track: trackIndex, width: max(100, (right - left) / zoom), style: tabStyle,
            rhythm: rhythm, warningRows: warningRows)
        contentHeight = tabOrigin.y + layout.height * zoom + 12
        highlight?.removeFromSuperview()
        highlight = nil
    }

    // MARK: Finding bars (page coordinates)

    /// The top of the line holding `bar` (0-based).
    func lineTop(ofBar bar: Int) -> CGFloat? {
        layout.lineIndex(ofBar: bar).map { tabOrigin.y + layout.lines[$0].top * zoom }
    }

    func frame(ofBar bar: Int) -> CGRect? {
        layout.barFrame(bar).map { frame in
            CGRect(
                x: tabOrigin.x + frame.minX * zoom, y: tabOrigin.y + frame.minY * zoom,
                width: frame.width * zoom, height: frame.height * zoom)
        }
    }

    /// The first bar of the line at height `y`.
    func firstBar(atY y: CGFloat) -> Int? {
        layout.lineIndex(atY: (y - tabOrigin.y) / zoom).flatMap {
            layout.lines[$0].bars.first?.index
        }
    }

    /// Tints `bar` for a moment, so the eye finds it after a jump.
    func flash(bar: Int) {
        highlight?.removeFromSuperview()
        guard let frame = frame(ofBar: bar) else { return }
        let view = HighlightView(frame: frame.insetBy(dx: -4, dy: -2))
        addSubview(view)
        highlight = view
        Task { @MainActor [weak self, weak view] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let view else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.5
                view.animator().alphaValue = 0
            }
            view.removeFromSuperview()
            if self?.highlight === view { self?.highlight = nil }
        }
    }

    // MARK: The cursor

    /// Where the cursor is on the tab (layout coordinates): its line, its x, and its outline round
    /// the number under it.
    private func cursorGeometry(
        for cursor: TabCursor?
    ) -> (line: TabLayout.Line, x: CGFloat, slot: CGRect)? {
        guard let cursor, let lineIndex = layout.lineIndex(ofBar: cursor.bar) else { return nil }
        let line = layout.lines[lineIndex]
        guard let bar = line.bars.first(where: { $0.index == cursor.bar }),
            line.stringYs.indices.contains(cursor.string - 1)
        else { return nil }
        let x = bar.x(atTick: cursor.tick)
        let number = bar.notes.first {
            $0.kind == .fret && $0.string == cursor.string && abs($0.frame.midX - x) < 0.5
        }
        let width = max(19, (number?.frame.width ?? 12.8) + 6)
        var (left, right) = (x - width / 2, x + width / 2)
        if let number {
            let small = Self.smallMarks(beside: number, in: bar, of: line)
            left = min(left, small.left - 2)
            right = max(right, small.right + 2)
        }
        let y = line.stringYs[cursor.string - 1]
        return (line, x, CGRect(x: left, y: y - 6, width: right - left, height: 12))
    }

    /// How far the small marks that belong to a number reach: a fretting finger and a grace note
    /// before it, a harmonic's touch fret and a picking finger after it. Its neighbours' marks are
    /// on their other sides or further away.
    private static func smallMarks(
        beside number: TabLayout.NoteMark, in bar: TabLayout.Bar, of line: TabLayout.Line
    ) -> (left: CGFloat, right: CGFloat) {
        let fingers = line.techniques.fingers.filter { $0.string == number.string }
        let notes = bar.notes.filter { $0.string == number.string }
        // The furthest a mark stands from the number, or from the mark between them.
        let before =
            fingers.filter { !$0.picking }.map { ($0.frame, CGFloat(3)) }
            + notes.filter { $0.kind == .grace }.map { ($0.frame, 7) }
        let after =
            fingers.filter { $0.picking }.map { ($0.frame, CGFloat(3)) }
            + notes.filter { $0.kind == .touchFret }.map { ($0.frame, 4) }
        var (left, right) = (number.frame.minX, number.frame.maxX)
        for (frame, gap) in before.sorted(by: { $0.0.maxX > $1.0.maxX })
        where frame.maxX <= left + 1 && frame.maxX >= left - gap {
            left = frame.minX
        }
        for (frame, gap) in after.sorted(by: { $0.0.minX < $1.0.minX })
        where frame.minX >= right - 1 && frame.minX <= right + gap {
            right = frame.maxX
        }
        return (left, right)
    }

    func pageRect(_ rect: CGRect) -> CGRect {
        CGRect(
            x: tabOrigin.x + rect.minX * zoom, y: tabOrigin.y + rect.minY * zoom,
            width: rect.width * zoom, height: rect.height * zoom)
    }

    /// The middle of the cursor's chord name and the line its letters stand on, on the page:
    /// where it is, or where it would be.
    func chordNamePlace(at cursor: TabCursor) -> CGPoint? {
        guard let geometry = cursorGeometry(for: cursor) else { return nil }
        let drawn = geometry.line.techniques.chords.first {
            !$0.name.isEmpty && abs($0.frame.midX - geometry.x) < 0.5
        }
        return pageRect(
            CGRect(
                x: geometry.x, y: drawn?.frame.maxY ?? geometry.line.chordBaseline, width: 0,
                height: 0)
        ).origin
    }

    /// The outlined slot on the page.
    var cursorFrame: CGRect? {
        cursorGeometry(for: cursor).map { pageRect($0.slot) }
    }

    /// The bracket on the cursor's voice, on the page.
    var cursorBracketFrame: CGRect? {
        guard let cursor, let geometry = cursorGeometry(for: cursor) else { return nil }
        let (top, bottom) = Self.bracket(voice: cursor.voice, x: geometry.x, in: geometry.line)
        return pageRect(CGRect(x: geometry.x - 5, y: top, width: 10, height: bottom - top))
    }

    /// On the voice's own stem where one is drawn there (rhythm style B), otherwise in the space
    /// next to the strings.
    private static func bracket(
        voice: Int, x: CGFloat, in line: TabLayout.Line
    ) -> (top: CGFloat, bottom: CGFloat) {
        let stem = line.rhythm.stems.first { $0.voice == voice + 1 && abs($0.x - x) < 1.5 }
        if let stem { return (stem.top - 2, stem.bottom + 2) }
        guard voice == 0 else {
            // Under a staff and tab the next line is close: the bracket ends with its own line.
            let end = line.staff == nil ? .infinity : line.top + line.height
            return (line.staffBottom + 6, min(line.staffBottom + 30, end))
        }
        // Its hooks end above the hits on the guitar.
        let hits = line.techniques.hits.filter { abs($0.center.x - x) < 1.5 }
        let top = hits.map { $0.frame.minY - 6 }.min() ?? .infinity
        // Under the staff it starts below the stems that hang there.
        let stems = line.staff?.rhythm.stems.map(\.frame) ?? []
        let hanging = stems.filter { abs($0.midX - x) < 7 }.map(\.maxY).max() ?? -.infinity
        let start = min(max(line.staffTop - 30, hanging + 2), top)
        return (start, max(line.staffTop - 6, start + 4))
    }

    /// The six strings of the cursor's line, on the page.
    var cursorStaffFrame: CGRect? {
        cursorGeometry(for: cursor).map {
            pageRect(
                CGRect(
                    x: $0.line.staffLeft, y: $0.line.staffTop,
                    width: $0.line.staffRight - $0.line.staffLeft,
                    height: $0.line.staffBottom - $0.line.staffTop))
        }
    }

    /// Everything the cursor draws, on the page: the band, the stem bracket and the slot, within
    /// the height of its line.
    private func cursorRegion(for cursor: TabCursor?) -> CGRect? {
        cursorGeometry(for: cursor).map { geometry in
            let line = geometry.line
            let left = min(geometry.x - 12, geometry.slot.minX - 2)
            let right = max(geometry.x + 12, geometry.slot.maxX + 2)
            // The ruler, and the marks it replaces, change with the cursor: the whole line.
            if barLengths == .ruler {
                return pageRect(
                    CGRect(x: 0, y: line.top, width: layout.width, height: line.height))
            }
            return pageRect(
                CGRect(x: left, y: line.top, width: right - left, height: line.height))
        }
    }

    /// The line and cursor area on the page, for keeping the cursor in view.
    func cursorLineFrame() -> CGRect? {
        guard let geometry = cursorGeometry(for: cursor), let region = cursorRegion(for: cursor)
        else { return nil }
        let line = geometry.line
        return pageRect(CGRect(x: 0, y: line.top, width: layout.width, height: line.height))
            .union(region)
    }

    /// Cursor A: a faint band through the strings, a bracket on the voice's stems (above the tab
    /// for voice 1, below for voice 2) and a rounded outline on the string, dashed where the
    /// voice has no beat. Drawn in layout coordinates.
    private func drawCursor(in context: CGContext) {
        guard let cursor, let geometry = cursorGeometry(for: cursor) else { return }
        let color = cursorColor.cgColor
        let (top, bottom, x) = (geometry.line.staffTop, geometry.line.staffBottom, geometry.x)
        context.saveGState()
        context.setFillColor(color.copy(alpha: 0.09) ?? color)
        context.addPath(
            CGPath(
                roundedRect: CGRect(x: x - 10, y: top - 3, width: 20, height: bottom - top + 6),
                cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.fillPath()
        let above = cursor.voice == 0
        let (stemTop, stemBottom) = Self.bracket(voice: cursor.voice, x: x, in: geometry.line)
        context.setFillColor(color.copy(alpha: 0.2) ?? color)
        context.addPath(
            CGPath(
                roundedRect: CGRect(x: x - 5, y: stemTop, width: 10, height: stemBottom - stemTop),
                cornerWidth: 2, cornerHeight: 2, transform: nil))
        context.fillPath()
        context.setStrokeColor(color)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(1.5)
        let end = above ? stemTop : stemBottom
        let hook: CGFloat = above ? 3.5 : -3.5
        context.move(to: CGPoint(x: x - 5, y: end + hook))
        context.addLine(to: CGPoint(x: x - 5, y: end))
        context.addLine(to: CGPoint(x: x + 5, y: end))
        context.addLine(to: CGPoint(x: x + 5, y: end + hook))
        context.strokePath()
        context.setLineWidth(1.6)
        if cursor.beat == nil { context.setLineDash(phase: 0, lengths: [3, 2]) }
        context.addPath(
            CGPath(
                roundedRect: geometry.slot, cornerWidth: 3.4, cornerHeight: 3.4, transform: nil))
        context.strokePath()
        context.restoreGState()
    }

    // MARK: Keys and clicks

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        // Held down, Space doesn't play and pause again and again.
        if event.isARepeat, event.charactersIgnoringModifiers == " " { return }
        if let key = KeyStroke(event: event), onKey?(key) == true { return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        (pressed, isDragging) = (nil, false)
        let point = convert(event.locationInWindow, from: nil)
        draggedLoopEnd = loopEnd(at: point)
        guard draggedLoopEnd == nil else { return }
        // Clicks on the song's header above the tab don't move the cursor.
        guard point.y >= tabOrigin.y - 8, let target = target(at: point) else { return }
        if event.clickCount == 2, let bar = layout.namedBar(at: tabPoint(point)) {
            onDoubleClickName?(bar)
            return
        }
        if event.clickCount == 2, let place = layout.namedChord(at: tabPoint(point)) {
            onDoubleClickChord?(place.bar, place.tick)
            return
        }
        pressed = target
        if event.modifierFlags.contains(.shift) {
            onSelect?(target, false)
        } else {
            onClick?(target)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if let draggedLoopEnd {
            autoscroll(with: event)
            let point = convert(event.locationInWindow, from: nil)
            if let new = loop(movingEnd: draggedLoopEnd, to: point) { onLoopDrag?(new) }
            return
        }
        guard let pressed else { return }
        autoscroll(with: event)
        guard let target = target(at: convert(event.locationInWindow, from: nil)) else { return }
        if (target.bar, target.tick) != (pressed.bar, pressed.tick) { isDragging = true }
        if isDragging { onSelect?(target, true) }
    }

    override func mouseUp(with event: NSEvent) {
        (pressed, isDragging, draggedLoopEnd) = (nil, false, nil)
    }

    private func target(at point: CGPoint) -> TabLayout.Target? {
        layout.target(at: tabPoint(point))
    }

    /// A point on the page, in the tab's own measure.
    private func tabPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - tabOrigin.x) / zoom, y: (point.y - tabOrigin.y) / zoom)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowBecameKey), name: NSWindow.didBecomeKeyNotification,
            object: window)
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowResignedKey), name: NSWindow.didResignKeyNotification,
            object: window)
        isActive = window.isKeyWindow
    }

    @objc private func windowBecameKey(_ notification: Notification) { isActive = true }
    @objc private func windowResignedKey(_ notification: Notification) { isActive = false }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: tabOrigin.x, y: tabOrigin.y)
        context.scaleBy(x: zoom, y: zoom)
        let visible = CGRect(
            x: (dirtyRect.minX - tabOrigin.x) / zoom, y: (dirtyRect.minY - tabOrigin.y) / zoom,
            width: dirtyRect.width / zoom, height: dirtyRect.height / zoom)
        drawBarTints()
        drawLoopTint(in: context)
        drawSelection(in: context)
        drawWrittenWord(in: context)
        drawMarker(in: context)
        TabDrawing.draw(
            layout, in: context, colors: Self.colors(for: effectiveAppearance), rect: visible,
            highlight: soundingNumbers ?? selectedNumbers)
        drawLoopBrackets(in: context)
        drawCursor(in: context)
        drawBarFlags()
        context.restoreGState()
    }

    /// The tab's colours in light or dark mode: the system's text colour for numbers, strings
    /// and bar lines (black as in printed music, light in dark mode), grey string names.
    static func colors(for appearance: NSAppearance) -> TabColors {
        var colors = TabColors.light
        appearance.performAsCurrentDrawingAppearance {
            colors = TabColors(
                ink: NSColor.labelColor.cgColor, secondary: NSColor.secondaryLabelColor.cgColor,
                strings: NSColor.labelColor.cgColor, barLines: NSColor.labelColor.cgColor,
                fingering: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                    ? TabColors.dark.fingering : TabColors.light.fingering)
        }
        return colors
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        onMagnify?(event.magnification)
    }
}

/// A rounded tint in the system accent colour.
private final class HighlightView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}
