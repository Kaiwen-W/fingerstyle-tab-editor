import AppKit
import TabKit
import TabRender

/// The area right of the sidebar: a scrolling page with the song header and the tab. Handles
/// zoom, jumping to a bar, and reports which bar is at the top as you scroll.
final class ScoreViewController: NSViewController {
    let scrollView = NSScrollView()
    let scoreView: ScoreView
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
        scoreView = ScoreView(song: song, overview: overview)
        super.init(nibName: nil, bundle: nil)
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
        view = scrollView
    }

    private var hasScrolledToTop = false

    override func viewDidLayout() {
        super.viewDidLayout()
        // The page starts at its top (below the toolbar), once the insets are known.
        if !hasScrolledToTop, scoreView.frame.width > 0 {
            hasScrolledToTop = true
            scroll(toPageY: 0, animated: false)
        }
    }

    /// Shows another guitar track.
    func show(_ track: SongOverview.GuitarTrack) {
        scoreView.show(track)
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
        scroll(toBar: bar, animated: animatesScrolling)
        scoreView.flash(bar: bar)
    }

    /// The first bar of the line at the top of the visible page.
    var topBar: Int? {
        scoreView.firstBar(atY: visibleTop + 12)
    }

    private var visibleTop: CGFloat {
        scrollView.contentView.bounds.minY + scrollView.contentView.contentInsets.top
    }

    private func scroll(toBar bar: Int, animated: Bool) {
        guard let lineTop = scoreView.lineTop(ofBar: bar) else { return }
        let isFirstLine = scoreView.layout.lineIndex(ofBar: bar) == 0
        scroll(toPageY: isFirstLine ? 0 : lineTop - 8, animated: animated)
    }

    /// Puts page height `y` just below the toolbar (or as close as the page allows).
    private func scroll(toPageY y: CGFloat, animated: Bool) {
        let clip = scrollView.contentView
        let wanted = NSRect(
            origin: NSPoint(x: 0, y: y - clip.contentInsets.top), size: clip.bounds.size)
        let origin = clip.constrainBoundsRect(wanted).origin
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                clip.animator().setBoundsOrigin(origin)
            }
        } else {
            clip.scroll(to: origin)
        }
        scrollView.reflectScrolledClipView(clip)
    }

    @objc private func didScroll(_ notification: Notification) {
        if let bar = topBar { onTopBarChange?(bar) }
    }
}
