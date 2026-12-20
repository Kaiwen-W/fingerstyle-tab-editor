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

    private let song: Song
    private var trackIndex: Int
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
    /// A trackpad pinch: how much bigger (0.1 = 10%) or smaller (negative) to make the tab.
    var onMagnify: ((CGFloat) -> Void)?

    private var laidOutWidth: CGFloat = -1
    private var contentHeight: CGFloat = 0

    init(song: Song, overview: SongOverview) {
        self.song = song
        trackIndex = overview.guitarTracks.first?.trackIndex ?? 0
        layout = TabLayout(song: song, track: trackIndex, width: 0)
        super.init(frame: .zero)

        titleLabel.stringValue = overview.title
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        bylineLabel.stringValue = overview.byline
        bylineLabel.font = .systemFont(ofSize: 12)
        bylineLabel.textColor = .secondaryLabelColor
        tempoLabel.stringValue = [overview.tempo, overview.key].joined(separator: " · ")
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
        layout = TabLayout(
            song: song, track: trackIndex, width: max(100, (right - left) / zoom), style: tabStyle,
            rhythm: rhythm)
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
        TabDrawing.draw(
            layout, in: context, colors: Self.colors(for: effectiveAppearance), rect: visible)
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
