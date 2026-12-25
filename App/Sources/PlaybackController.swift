import AppKit
import TabKit
import TabRender

/// Plays a window's song and keeps the cursor, the page and the play bar with the music (S5.4:
/// B, 1c 2a 3a). Tempo, loop, metronome and count-in are in PracticeControls (S5.5).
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
    var practice = Practice()
    /// Where the music starts, while its count-in is heard.
    private var countInEnd: Double?
    /// The song's tempo where the music is.
    private var bpmPlaying: Int?

    // MARK: The song

    private var knownEvents: PlaybackEvents?
    private var knownPerformance: PlaybackPerformance?
    private var knownLoop: PlaybackPerformance?
    /// The song the loop's bars were chosen in.
    private var loopSong: Song?

    /// The order and times of the bars, worked out again after an edit.
    var events: PlaybackEvents {
        if let knownEvents { return knownEvents }
        guard let score else { return PlaybackEvents() }
        let events = PlaybackEvents(
            song: score.song, track: score.editor.track, swing: practice.swing)
        knownEvents = events
        return events
    }

    var performance: PlaybackPerformance {
        if let knownPerformance { return knownPerformance }
        guard let score else { return PlaybackPerformance() }
        let performance = PlaybackPerformance(
            song: score.song, track: score.editor.track, swing: practice.swing)
        knownPerformance = performance
        return performance
    }

    /// What is played: the loop, whose times start at 0, or the song.
    private var playedPerformance: PlaybackPerformance {
        guard let loop, let score else { return performance }
        if let knownLoop { return knownLoop }
        let performance = PlaybackPerformance(
            song: score.song, track: score.editor.track, bars: loop, swing: practice.swing)
        knownLoop = performance
        return performance
    }
    private var playedEvents: PlaybackEvents {
        loop == nil ? events : playedPerformance.events
    }
    private var music: PlayedMusic {
        let events = playedEvents
        return PlayedMusic(
            performance: playedPerformance,
            loopLength: loop == nil ? nil : events.seconds(at: events.length),
            clicks: events.clicks)
    }

    /// Seconds.
    var length: Double { events.seconds(at: events.length) }

    func songChanged() {
        (knownEvents, knownPerformance, knownLoop) = (nil, nil, nil)
        hasFinished = false
        if let song = score?.song, let old = loopSong, let bars = practice.bars {
            practice.bars = Practice.bars(bars, of: old, in: song)
            if practice.bars == nil { practice.isLooping = false }
            loopSong = song
        }
        showSections()
        showLoop()
    }

    // MARK: Playing and pausing

    /// Space plays, or pauses where the music is; ⇧Space goes back to where play was pressed.
    func toggle(goingBack: Bool = false) {
        if isPlaying { pause(goingBack: goingBack) } else { play() }
    }

    private func play() {
        guard let score, score.finishLyrics() else { return }
        score.prepareToPlay()
        if hasFinished || loop?.contains(score.cursor.bar) == false { goToStart() }
        guard let seconds = playedSeconds(of: score.cursor) else {
            return score.show(refusal: Self.neverPlayed(score.cursor))
        }
        start(at: seconds, countingIn: true)
    }

    private func start(at seconds: Double, countingIn: Bool = false) {
        guard let score else { return }
        let countIn = countingIn && practice.countsIn ? playedEvents.countIn(before: seconds) : []
        (player.speed, player.isMetronomeOn) = (practice.speed, practice.isMetronomeOn)
        do {
            try player.play(music, from: seconds, countIn: countIn, for: self) { [weak self] in
                self?.pause()
            }
        } catch {
            if isPlaying { end(ringingOut: false) }
            return score.show(refusal: Self.explanation(of: error))
        }
        (isPlaying, isFollowing, hasFinished) = (true, true, false)
        (start, line) = ((score.cursor, pass), nil)
        countInEnd = countIn.isEmpty ? nil : seconds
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
        countInEnd = nil
        frames?.invalidate()
        frames = nil
        player.stop(ringingOut: ringingOut)
        score?.scoreView.playing = nil
    }

    // MARK: Moving

    /// The start button: the first time bar 1 is played, or the loop's first bar.
    func backToStart() {
        guard let score, score.finishLyrics() else { return }
        score.prepareToPlay()
        goToStart()
        if isPlaying { start(at: 0) }
    }

    private func goToStart() {
        guard let score else { return }
        hasFinished = false
        let first = loop?.lowerBound ?? events.order.first ?? 0
        pass = events.order.firstIndex(of: first) ?? 0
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
        guard isPlaying else { return }
        leaveLoop(at: there.bar)
        if let seconds = playedSeconds(of: score.cursor) { start(at: seconds) }
    }

    /// The user put the cursor on a beat: the music goes on from there.
    func cursorWasPlaced() {
        guard isPlaying, let score else { return }
        notePlace()
        leaveLoop(at: score.cursor.bar)
        guard let seconds = playedSeconds(of: score.cursor) else {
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

    /// The same in the time of what is played.
    private func playedSeconds(of cursor: TabCursor) -> Double? {
        playedEvents.seconds(ofBar: cursor.bar, tick: cursor.tick, near: loop == nil ? pass : 0)
    }

    // MARK: Practising (see PracticeControls)

    /// The music goes on from a place outside the loop: the loop is off.
    private func leaveLoop(at bar: Int) {
        guard let loop, !loop.contains(bar) else { return }
        practice.isLooping = false
        knownLoop = nil
        showLoop()
    }

    /// Loops these bars, or nothing. Music inside them goes on without a break; otherwise it goes
    /// to the loop's start.
    func set(loop new: ClosedRange<Int>?) {
        guard let score, new != loop else { return showPractice() }
        refresh()
        let now = player.position
        let there = isPlaying ? playedEvents.place(at: now) : nil
        if let new { (practice.bars, loopSong) = (new, score.song) }
        practice.isLooping = new != nil
        knownLoop = nil
        showLoop()
        guard isPlaying, let there else { return showPlace() }
        let isInside = new?.contains(there.bar) != false
        if countInEnd != nil || !isInside {
            // The music hasn't started, or it has to move.
            if !isInside { goToStart() }
            guard let seconds = playedSeconds(of: score.cursor) else { return pauseHere() }
            return start(at: seconds, countingIn: countInEnd != nil)
        }
        guard
            let seconds = playedEvents.seconds(
                ofBar: there.bar, tick: there.tick, near: new == nil ? pass : 0)
        else { return pauseHere() }
        player.carryOn(with: music, shiftedBy: seconds - now)
        refresh()
    }

    /// How strongly swung bars swing: 50 (light) to 100 (as the sign says). Music goes on from the
    /// same place on the tab.
    func set(swing: Int) {
        let swing = min(100, max(50, swing))
        guard let score, swing != practice.swing else { return showPractice() }
        refresh()
        let now = player.position
        let there = isPlaying ? playedEvents.place(at: now) : nil
        practice.swing = swing
        (knownEvents, knownPerformance, knownLoop) = (nil, nil, nil)
        guard isPlaying, let there else { return showPlace() }
        if countInEnd != nil {
            guard let seconds = playedSeconds(of: score.cursor) else { return pauseHere() }
            return start(at: seconds, countingIn: true)
        }
        guard
            let seconds = playedEvents.seconds(
                ofBar: there.bar, tick: there.tick, near: loop == nil ? pass : 0)
        else { return pauseHere() }
        player.carryOn(with: music, shiftedBy: seconds - now)
        refresh()
    }

    /// The song never gets to the bar that was looped.
    private func pauseHere() {
        guard let score else { return }
        pauseToEdit()
        score.show(refusal: Self.neverPlayed(score.cursor))
    }

    func practiceChanged() {
        if isPlaying || score?.comparisonPlayback.isPlaying == true {
            (player.speed, player.isMetronomeOn) = (practice.speed, practice.isMetronomeOn)
        }
        showPractice()
    }

    /// The song's tempo at the place you are at.
    var bpmHere: Int? {
        if isPlaying, let bpmPlaying { return bpmPlaying }
        guard let score else { return nil }
        if let seconds = seconds(of: score.cursor) { return events.bpm(at: seconds) }
        let bar = score.cursor.bar  // never played
        return PlaybackEvents(song: score.song, track: score.editor.track, bars: bar...bar)
            .bpm(at: 0)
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
        var now = player.position
        if let end = countInEnd {
            if now < end - 1e-6 {
                now = end  // the cursor waits for the music
            } else {
                countInEnd = nil
                score.refreshStatus()
            }
        }
        let events = playedEvents
        guard loop != nil || now < length, let there = events.place(at: now) else {
            return finish()
        }
        let ticks = score.cursorMap.moments(inBar: there.bar)
        let tick = ticks.last { Double($0) <= there.tick + 0.01 } ?? ticks.first ?? 0
        pass = loop == nil ? there.index : passNow(ofBar: there.bar)
        place = (there.bar, tick)
        bpmPlaying = events.bpm(at: now)
        let layout = score.scoreView.layout
        let next = events.order.indices.contains(there.index + 1) ? there.index + 1 : nil
        let x = layout.sweepX(
            bar: there.bar, tick: stepsFromBeatToBeat ? Double(tick) : there.tick,
            length: events.ticks(ofPlayedBar: there.index), next: next.map { events.order[$0] })
        score.scoreView.playing = x.map {
            ScoreView.Playing(
                bar: there.bar, x: $0, sounding: countInEnd == nil ? sounding(at: now) : [])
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
        // The song's own time, also in a loop.
        showBar(
            at: loop == nil
                ? now : self.events.seconds(ofBar: there.bar, tick: there.tick, near: pass))
    }

    /// Of the times the song plays this bar, the nearest.
    private func passNow(ofBar bar: Int) -> Int {
        events.seconds(ofBar: bar, tick: 0, near: pass).flatMap { events.place(at: $0)?.index }
            ?? pass
    }

    private func sounding(at now: Double) -> Set<ScoreView.Playing.Fret> {
        var frets: Set<ScoreView.Playing.Fret> = []
        for sound in playedPerformance.sounds {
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
        if countInEnd != nil { return "Count-in" }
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
        score.playBar.isPlaying = isPlaying || score.comparisonPlayback.isPlaying
        score.playBar.show(
            bar: score.cursor.bar + 1, of: score.cursorMap.barCount,
            time: seconds.map(Self.clock) ?? "–:––", length: Self.clock(length),
            share: seconds.map { length > 0 ? min(1, $0 / length) : 0 })
        showPractice()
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

    static func explanation(of failure: GuitarPlayer.Failure) -> String {
        switch failure {
        case .recordings(let file):
            "Can't play: the guitar recording “\((file as NSString).lastPathComponent)” is "
                + "missing or damaged"
        case .device: "Can't play: the Mac's sound output isn't available"
        }
    }
}
