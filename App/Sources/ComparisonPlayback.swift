import AppKit
import TabKit
import TabRender

/// Plays the changed bars, and only those, of the version the comparison shows (S9.8), at the
/// practice tempo. It never touches the song or its cursor. One guitar plays for the whole app,
/// so whatever else was heard stops.
@MainActor
final class ComparisonPlayback: NSObject {
    weak var score: ScoreViewController?
    private var length = 0.0
    private var frames: CADisplayLink?

    var isPlaying: Bool { score?.comparison.playing != nil }

    func toggle() {
        if isPlaying { stop() } else { play(from: 0) }
    }

    /// The other version goes on from where the music is.
    func sideChanged() {
        guard isPlaying, let score else { return }
        play(from: score.playback.player.position)
    }

    private func play(from seconds: Double) {
        guard let score, let edit = score.comparison.edit else { return }
        let side = score.comparison.side
        let practice = score.playback.practice
        let performance = PlaybackPerformance(
            song: side == .before ? edit.proposal.before : edit.proposal.after, track: edit.track,
            playing: edit.proposal.changes.shownBars(side), swing: practice.swing)
        let events = performance.events
        guard !events.order.isEmpty else { return stop() }
        score.playback.stop()
        let player = score.playback.player
        (player.speed, player.isMetronomeOn) = (practice.speed, practice.isMetronomeOn)
        length = events.seconds(at: events.length)
        do {
            try player.play(
                PlayedMusic(performance: performance, clicks: events.clicks),
                from: seconds < length ? max(0, seconds) : 0, countIn: [], for: self
            ) { [weak self] in self?.stop() }
        } catch {
            stop()
            return score.show(refusal: PlaybackController.explanation(of: error))
        }
        score.comparison.playing = side
        if frames == nil {
            frames = score.comparison.displayLink(target: self, selector: #selector(nextFrame))
            frames?.add(to: .main, forMode: .common)
        }
        score.clearMessage()
        score.refreshStatus()
    }

    func stop() { end(ringingOut: false) }

    private func end(ringingOut: Bool) {
        frames?.invalidate()
        frames = nil
        guard isPlaying, let score else { return }
        score.comparison.playing = nil
        score.playback.player.stop(ringingOut: ringingOut)
        score.refreshStatus()
    }

    @objc private func nextFrame(_ link: CADisplayLink) { refresh() }

    /// Ends with the music; called for every picture the screen shows.
    func refresh() {
        if isPlaying, let score, score.playback.player.position >= length { end(ringingOut: true) }
    }
}
