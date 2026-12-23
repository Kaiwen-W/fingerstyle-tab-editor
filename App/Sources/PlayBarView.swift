import AppKit

/// The strip above the status bar: back to start, play or pause, the bar, the time, and a line for
/// the whole song (S5.4, B). In a narrow window the line goes first, then the time.
final class PlayBarView: NSView {
    static let height: CGFloat = 36

    let startButton = NSButton()
    let playButton = NSButton()
    let barLabel = NSTextField(labelWithString: "")
    let timeLabel = NSTextField(labelWithString: "")
    let songLine = SongLineView()
    /// Opens the practice controls, at the right end (S5.5).
    let practiceButton = PracticeButton()
    var onPlay: (() -> Void)?
    var onStart: (() -> Void)?
    var onPractice: (() -> Void)?
    /// Something in the practice controls is on.
    var isPracticing: Bool {
        get { practiceButton.hasDot }
        set { practiceButton.hasDot = newValue }
    }

    var isPlaying = false {
        didSet { if isPlaying != oldValue { showPlayButton() } }
    }
    private var widest = (bar: "", time: "")
    private var widths: (bar: CGFloat, time: CGFloat) = (0, 0)

    override init(frame: NSRect) {
        super.init(frame: frame)
        for button in [startButton, playButton] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.contentTintColor = .labelColor
            button.refusesFirstResponder = true  // the tab keeps the keyboard
            button.target = self
        }
        startButton.image = Self.symbol("backward.end.fill")
        startButton.action = #selector(startPressed)
        startButton.toolTip = "Back to Start"
        startButton.setAccessibilityLabel("Back to Start")
        playButton.action = #selector(playPressed)
        showPlayButton()
        for label in [barLabel, timeLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        }
        timeLabel.textColor = .secondaryLabelColor
        practiceButton.target = self
        practiceButton.action = #selector(practicePressed)
        for view in [startButton, playButton, barLabel, timeLabel, songLine, practiceButton] {
            addSubview(view)
        }
        setAccessibilityRole(.group)
        setAccessibilityLabel("Play bar")
    }

    required init?(coder: NSCoder) { nil }

    /// `share` is how much of the song has gone by; nil when the bar is never played.
    func show(bar: Int, of count: Int, time: String, length: String, share: Double?) {
        let words = "Bar \(bar) of \(count)"
        if barLabel.stringValue != words { barLabel.stringValue = words }
        let times = "\(time) / \(length)"
        if timeLabel.stringValue != times { timeLabel.stringValue = times }
        songLine.share = share
        songLine.bar = bar
        // Room for the longest, so nothing shifts while the numbers change.
        let widest = (bar: "Bar \(count) of \(count)", time: "\(length) / \(length)")
        guard widest != self.widest else { return }
        self.widest = widest
        let font = barLabel.font ?? .systemFont(ofSize: 12)
        let width = { (text: String) in
            ((text as NSString).size(withAttributes: [.font: font]).width + 6).rounded(.up)
        }
        widths = (width(widest.bar), width(widest.time))
        needsLayout = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let middle = ((bounds.height - 1) / 2).rounded()
        startButton.frame = NSRect(x: 8, y: middle - 13, width: 28, height: 26)
        playButton.frame = NSRect(x: 36, y: middle - 13, width: 30, height: 26)
        let height = barLabel.fittingSize.height
        let y = (middle - height / 2).rounded()
        barLabel.frame = NSRect(x: 76, y: y, width: widths.bar, height: height)
        timeLabel.frame = NSRect(
            x: barLabel.frame.maxX + 10, y: y, width: widths.time, height: height)
        timeLabel.isHidden = timeLabel.frame.maxX > bounds.width - 8
        let left = timeLabel.frame.maxX + 12
        let room = bounds.width - 10 - left
        let isSmall = room < PracticeButton.width
        let width = isSmall ? PracticeButton.smallWidth : PracticeButton.width
        practiceButton.frame = NSRect(
            x: bounds.width - 10 - width, y: middle - 12, width: width, height: 24)
        practiceButton.isHidden = room < width
        songLine.frame = NSRect(
            x: left, y: middle - 11, width: max(0, practiceButton.frame.minX - 10 - left),
            height: 22)
        songLine.isHidden = songLine.frame.width < 70
    }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.minX, y: bounds.maxY - 1, width: bounds.width, height: 1)
            .fill(using: .sourceOver)
    }

    private func showPlayButton() {
        let name = isPlaying ? "Pause" : "Play"
        playButton.image = Self.symbol(isPlaying ? "pause.fill" : "play.fill")
        playButton.toolTip = "\(name) (Space)"
        playButton.setAccessibilityLabel(name)
    }

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
    }

    @objc private func playPressed() { onPlay?() }
    @objc private func startPressed() { onStart?() }
    @objc private func practicePressed() { onPractice?() }
}

/// The whole song as a thin line, with a tick where each section starts. Click or drag to move.
final class SongLineView: NSView {
    /// Where the music is; nil hides the knob.
    var share: Double? {
        didSet {
            // Only when it moves by part of a pixel, not for every picture.
            let step = 0.25 / max(1, bounds.width)
            if share.map({ abs($0 - (drawn ?? -1)) >= step }) ?? (drawn != nil) {
                needsDisplay = true
            }
        }
    }
    var sections: [Double] = [] {
        didSet { if sections != oldValue { needsDisplay = true } }
    }
    /// The part that is looped.
    var loop: ClosedRange<Double>? {
        didSet { if loop != oldValue { needsDisplay = true } }
    }
    /// For VoiceOver.
    var bar = 1
    var onMove: ((Double) -> Void)?
    /// One bar back or on (VoiceOver).
    var onStep: ((Int) -> Void)?
    private var drawn: Double?

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Click to move in the song"
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Place in the song")
    }

    required init?(coder: NSCoder) { nil }

    private static let inset: CGFloat = 5
    private var rail: NSRect {
        NSRect(
            x: Self.inset, y: bounds.midY - 1, width: max(1, bounds.width - 2 * Self.inset),
            height: 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawn = share
        let rail = rail
        NSColor.tertiaryLabelColor.setFill()
        rail.fill(using: .sourceOver)
        if let loop {
            let part = NSRect(
                x: rail.minX + rail.width * loop.lowerBound, y: rail.midY - 5,
                width: max(3, rail.width * (loop.upperBound - loop.lowerBound)), height: 10)
            NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
            NSBezierPath(roundedRect: part, xRadius: 1.5, yRadius: 1.5).fill()
            NSColor.tertiaryLabelColor.setFill()
        }
        for section in sections {
            NSRect(
                x: rail.minX + rail.width * section - 0.5, y: rail.midY - 5, width: 1, height: 10
            )
            .fill(using: .sourceOver)
        }
        guard let share else { return }
        let x = rail.minX + rail.width * share
        NSColor.controlAccentColor.setFill()
        NSRect(x: rail.minX, y: rail.minY, width: x - rail.minX, height: rail.height).fill()
        NSBezierPath(ovalIn: NSRect(x: x - 5, y: rail.midY - 5, width: 10, height: 10)).fill()
    }

    override func mouseDown(with event: NSEvent) { move(event) }
    override func mouseDragged(with event: NSEvent) { move(event) }

    private func move(_ event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        onMove?(min(1, max(0, (x - rail.minX) / rail.width)))
    }

    override func accessibilityValue() -> Any? { "Bar \(bar)" }

    override func accessibilityPerformIncrement() -> Bool {
        onStep?(1)
        return onStep != nil
    }

    override func accessibilityPerformDecrement() -> Bool {
        onStep?(-1)
        return onStep != nil
    }
}
