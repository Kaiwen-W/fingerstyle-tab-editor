import AppKit
import TabKit
import TabRender

/// Plays a window's song and keeps the cursor, the page and the play bar with the music (S5.4:
/// B, 1c 2a 3a).
@MainActor
final class PlaybackController: NSObject {
    weak var score: ScoreViewController?
    var player: any SoundPlaying = GuitarPlayer.shared
    /// The line steps from beat to beat instead of sweeping (Reduce Motion).
    var stepsFromBeatToBeat = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    private(set) var isPlaying = false
    /// The page goes along with the music, until it is scrolled by hand.
    private(set) var isFollowing = true
    /// The music ran to its end, so Space starts from the top.
    private var hasFinished = false
    /// Which of the played bars the cursor is in: a repeated bar is played more than once.
    private var pass = 0
    /// Where the cursor was when that was worked out.
    private var place = (bar: 0, tick: 0)
    /// Where play was pressed, for ⇧Space.
    private var start: (cursor: TabCursor, pass: Int)?
    /// The line of tab being played.
    private var line: Int?
    private var frames: CADisplayLink?

    // MARK: The song

    private var knownEvents: PlaybackEvents?
    private var knownPerformance: PlaybackPerformance?

    /// The order and times of the bars, worked out again after an edit.
    var events: PlaybackEvents {
        if let knownEvents { return knownEvents }
        guard let score else { return PlaybackEvents() }
        let events = PlaybackEvents(song: score.song, track: score.editor.track)
        knownEvents = events
        return events
    }

    var performance: PlaybackPerformance {
        if let knownPerformance { return knownPerformance }
        guard let score else { return PlaybackPerformance() }
        let performance = PlaybackPerformance(song: score.song, track: score.editor.track)
        knownPerformance = performance
        return performance
    }

    /// Seconds.
    var length: Double { events.seconds(at: events.length) }

    func songChanged() {
        (knownEvents, knownPerformance) = (nil, nil)
        hasFinished = false
        showSections()
    }

    // MARK: Playing and pausing

    /// Space plays, or pauses where the music is; ⇧Space goes back to where play was pressed.
    func toggle(goingBack: Bool = false) {
        if isPlaying { pause(goingBack: goingBack) } else { play() }
    }

    private func play() {
        guard let score, score.finishLyrics() else { return }
        score.prepareToPlay()
        if hasFinished { goToStart() }
        guard let seconds = seconds(of: score.cursor) else {
            return score.show(refusal: Self.neverPlayed(score.cursor))
        }
        start(at: seconds)
    }

    private func start(at seconds: Double) {
        guard let score else { return }
        do {
            try player.play(performance, from: seconds, for: self) { [weak self] in self?.pause() }
        } catch {
            if isPlaying { end(ringingOut: false) }
            return score.show(refusal: Self.explanation(of: error))
        }
        (isPlaying, isFollowing, hasFinished) = (true, true, false)
        (start, line) = ((score.cursor, pass), nil)
        if frames == nil {
            frames = score.scoreView.displayLink(target: self, selector: #selector(nextFrame))
            frames?.add(to: .main, forMode: .common)
        }
        score.clearMessage()
        refresh()
    }

    /// Leaves the cursor on the beat being played, or takes it back to where play was pressed.
    func pause(goingBack: Bool = false) {
        refresh()
        guard isPlaying, let score else { return }
        end(ringingOut: false)
        if goingBack, let start {
            pass = start.pass
            place = (start.cursor.bar, start.cursor.tick)
            score.place(start.cursor)
        } else {
            score.place(score.cursor)
        }
    }

    /// Before an edit or a box: the cursor stays exactly where the edit was asked for.
    func pauseToEdit() {
        guard isPlaying else { return }
        end(ringingOut: false)
        score?.refreshStatus()
    }

    /// The window closes, or shows another track.
    func stop() {
        guard isPlaying else { return }
        end(ringingOut: false)
        score?.refreshStatus()
    }

    private func finish() {
        guard let score, let last = events.order.last else { return }
        end(ringingOut: true)
        hasFinished = true
        pass = events.order.count - 1
        let tick = score.cursorMap.moments(inBar: last).last ?? 0
        place = (last, tick)
        score.place(score.cursorMap.following(score.cursor, bar: last, tick: tick))
    }

    private func end(ringingOut: Bool) {
        isPlaying = false
        isFollowing = true
        frames?.invalidate()
        frames = nil
        player.stop(ringingOut: ringingOut)
        score?.scoreView.playing = nil
    }

    // MARK: Moving

    /// The start button: the first time bar 1 is played.
    func backToStart() {
        guard let score, score.finishLyrics() else { return }
        score.prepareToPlay()
        goToStart()
        if isPlaying { start(at: 0) }
    }

    private func goToStart() {
        guard let score else { return }
        hasFinished = false
        pass = 0
        let first = events.order.first ?? 0
        let tick = score.cursorMap.moments(inBar: first).first ?? 0
        place = (first, tick)
        score.place(score.cursorMap.following(score.cursor, bar: first, tick: tick))
    }

    /// The song line: the bar played at this share of the song.
    func move(toShare share: Double) {
        guard let score, let there = events.place(at: share * length), score.finishLyrics() else {
            return
        }
        score.prepareToPlay()
        hasFinished = false
        pass = there.index
        let tick = score.cursorMap.moments(inBar: there.bar).first ?? 0
        place = (there.bar, tick)
        score.place(score.cursorMap.following(score.cursor, bar: there.bar, tick: tick))
        if isPlaying, let seconds = seconds(of: score.cursor) { start(at: seconds) }
    }

    /// The user put the cursor on a beat: the music goes on from there.
    func cursorWasPlaced() {
        guard isPlaying, let score else { return }
        notePlace()
        guard let seconds = seconds(of: score.cursor) else {
            pauseToEdit()
            return score.show(refusal: Self.neverPlayed(score.cursor))
        }
        start(at: seconds)
    }

    func pageWasScrolledByHand() {
        guard isPlaying, isFollowing else { return }
        isFollowing = false
        score?.refreshStatus()
    }

    private func seconds(of cursor: TabCursor) -> Double? {
        events.seconds(ofBar: cursor.bar, tick: cursor.tick, near: pass)
    }

    /// The cursor moved while nothing plays: of the times its bar is played, the nearest one, but
    /// the first beat of the song is always its start.
    private func notePlace() {
        guard let score, (score.cursor.bar, score.cursor.tick) != place else { return }
        place = (score.cursor.bar, score.cursor.tick)
        hasFinished = false
        if place == (0, 0) {
            pass = 0
        } else if let seconds = seconds(of: score.cursor),
            let there = events.place(at: seconds)
        {
            pass = there.index
        }
    }

    // MARK: Following the music

    @objc private func nextFrame(_ link: CADisplayLink) { refresh() }

    /// Shows where the music is now: called for every picture the screen shows.
    func refresh() {
        guard isPlaying, let score else { return }
        let now = player.position
        guard now < length, let there = events.place(at: now) else { return finish() }
        let ticks = score.cursorMap.moments(inBar: there.bar)
        let tick = ticks.last { Double($0) <= there.tick + 0.01 } ?? ticks.first ?? 0
        pass = there.index
        place = (there.bar, tick)
        let layout = score.scoreView.layout
        let next = events.order.indices.contains(there.index + 1) ? there.index + 1 : nil
        let x = layout.sweepX(
            bar: there.bar, tick: stepsFromBeatToBeat ? Double(tick) : there.tick,
            length: events.ticks(ofPlayedBar: there.index), next: next.map { events.order[$0] })
        score.scoreView.playing = x.map {
            ScoreView.Playing(bar: there.bar, x: $0, sounding: sounding(at: now))
        }
        if (score.cursor.bar, score.cursor.tick) != place {
            score.moveWithMusic(
                to: score.cursorMap.following(score.cursor, bar: there.bar, tick: tick))
        }
        let newLine = layout.lineIndex(ofBar: there.bar)
        if newLine != line {
            line = newLine
            if isFollowing { score.glide(toLineOf: there.bar) }
        }
        showBar(at: now)
    }

    private func sounding(at now: Double) -> Set<ScoreView.Playing.Fret> {
        var frets: Set<ScoreView.Playing.Fret> = []
        for sound in performance.sounds {
            guard sound.start <= now else { break }  // they are in order
            if now < sound.stop, !sound.isGrace {
                frets.insert(.init(bar: sound.bar, tick: sound.tick, string: sound.string))
            }
        }
        return frets
    }

    // MARK: What the window says

    /// In the status bar while playing.
    var status: String? {
        guard isPlaying else { return nil }
        return isFollowing ? "Playing" : "Playing · not following (click a beat to follow again)"
    }

    /// The play bar, with the cursor's place while nothing plays.
    func showPlace() {
        guard let score, !isPlaying else { return }
        notePlace()
        showBar(at: hasFinished ? length : seconds(of: score.cursor))
    }

    private func showBar(at seconds: Double?) {
        guard let score else { return }
        score.playBar.isPlaying = isPlaying
        score.playBar.show(
            bar: score.cursor.bar + 1, of: score.cursorMap.barCount,
            time: seconds.map(Self.clock) ?? "–:––", length: Self.clock(length),
            share: seconds.map { length > 0 ? min(1, $0 / length) : 0 })
    }

    /// The song line's ticks: the first time each section is played.
    func showSections() {
        guard let score else { return }
        let length = length
        score.playBar.songLine.sections = SongOverview(score.song, fileName: "").sections
            .compactMap { events.seconds(ofBar: $0.bar - 1, tick: 0, near: 0) }
            .map { length > 0 ? $0 / length : 0 }
    }

    /// 65 → "1:05".
    private static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds + 0.001)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }

    private static func neverPlayed(_ cursor: TabCursor) -> String {
        "Bar \(cursor.bar + 1) is never played: the repeats and jumps go past it"
    }

    private static func explanation(of failure: GuitarPlayer.Failure) -> String {
        switch failure {
        case .recordings(let file):
            "Can't play: the guitar recording “\((file as NSString).lastPathComponent)” is "
                + "missing or damaged"
        case .device: "Can't play: the Mac's sound output isn't available"
        }
    }
}
