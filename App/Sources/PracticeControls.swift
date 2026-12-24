import TabKit

/// How a window practises: tempo, loop, metronome and count-in. Nothing here changes the song.
struct Practice {
    static let slowest = 0.25
    static let fastest = 1.5

    /// 1 is the song's own tempo.
    var speed = 1.0
    /// The bars last looped, also while the loop is off. 0-based.
    var bars: ClosedRange<Int>?
    var isLooping = false
    var isMetronomeOn = false
    var countsIn = false
    /// 50 is light, 100 full: as the sign says (S8.2).
    var swing = 100

    var loop: ClosedRange<Int>? { isLooping ? bars : nil }
    var isOn: Bool { speed != 1 || loop != nil || isMetronomeOn || countsIn }

    /// Where these bars are after bars were put in or taken out; nil when all are gone.
    static func bars(
        _ bars: ClosedRange<Int>, of old: Song, in new: Song
    ) -> ClosedRange<Int>? {
        let (before, after) = (old.measureHeaders.count, new.measureHeaders.count)
        guard before != after else { return bars }
        let place = (0..<min(before, after)).first { !isSame($0, old, new) } ?? min(before, after)
        if after > before {
            let more = after - before
            let first = bars.lowerBound + (place <= bars.lowerBound ? more : 0)
            let last = bars.upperBound + (place <= bars.upperBound ? more : 0)
            return first...last
        }
        let removed = place..<(place + before - after)
        let left = bars.filter { !removed.contains($0) }.count
        guard left > 0 else { return nil }
        let first = bars.lowerBound - removed.filter { $0 < bars.lowerBound }.count
        return first...(first + left - 1)
    }

    private static func isSame(_ bar: Int, _ old: Song, _ new: Song) -> Bool {
        old.measureHeaders[bar] == new.measureHeaders[bar]
            && zip(old.tracks, new.tracks).allSatisfy { old, new in
                old.measures.indices.contains(bar) && new.measures.indices.contains(bar)
                    && old.measures[bar] == new.measures[bar]
            }
    }
}

extension PlaybackController {
    var loop: ClosedRange<Int>? { practice.loop }
    var speed: Double { practice.speed }
    var isMetronomeOn: Bool { practice.isMetronomeOn }

    // MARK: Tempo

    func set(speed: Double) {
        practice.speed = min(Practice.fastest, max(Practice.slowest, speed))
        practiceChanged()
    }

    /// To the next whole step of 5%.
    func changeSpeed(faster: Bool) {
        let steps = speed * 20
        set(
            speed: (faster ? (steps + 0.01).rounded(.down) + 1 : (steps - 0.01).rounded(.up) - 1)
                / 20)
    }

    /// This many crotchets per minute at the place you are at.
    func set(bpm: Double) {
        if let normal = bpmHere { set(speed: bpm / Double(normal)) }
    }

    // MARK: Loop

    /// ⌘L: the selected bars, or the cursor's bar; again turns it off.
    func toggleLoop() {
        guard let score else { return }
        if let bars = score.selection?.bars, bars != loop {
            score.select(nil)
            set(loop: bars)
        } else {
            set(loop: loop == nil ? score.cursor.bar...score.cursor.bar : nil)
        }
    }

    /// The bars the strip shows: the loop's, or those it would have.
    var loopBarsShown: ClosedRange<Int> {
        let bar = score?.cursor.bar ?? 0
        return loop ?? score?.selection?.bars ?? practice.bars ?? bar...bar
    }

    /// One end, typed in the strip; the other end makes room.
    func set(firstBar: Int) {
        let bar = inSong(firstBar)
        set(loop: bar...max(bar, loopBarsShown.upperBound))
    }

    func set(lastBar: Int) {
        let bar = inSong(lastBar)
        set(loop: min(bar, loopBarsShown.lowerBound)...bar)
    }

    private func inSong(_ bar: Int) -> Int {
        min(max(bar, 0), max(0, (score?.cursorMap.barCount ?? 1) - 1))
    }

    // MARK: Clicks

    func toggleMetronome() {
        practice.isMetronomeOn.toggle()
        practiceChanged()
    }

    func toggleCountIn() {
        practice.countsIn.toggle()
        practiceChanged()
    }

    // MARK: What the window shows

    func showPractice() {
        guard let score else { return }
        let bars = loopBarsShown
        let swings = score.song.hasSwing
        score.practiceStrip.state = PracticeStripView.State(
            speed: speed, bpm: bpmHere, isLooping: loop != nil,
            bars: (bars.lowerBound + 1)...(bars.upperBound + 1), isMetronomeOn: isMetronomeOn,
            countsIn: practice.countsIn, swing: swings ? practice.swing : nil)
        score.playBar.isPracticing = practice.isOn || (swings && practice.swing != 100)
    }

    /// The brackets and tint on the tab, and the part of the song line.
    func showLoop() {
        guard let score else { return }
        score.scoreView.loop = loop
        let length = length
        guard let loop, length > 0,
            let start = events.seconds(ofBar: loop.lowerBound, tick: 0, near: 0),
            let index = events.place(at: start)?.index
        else {
            score.playBar.songLine.loop = nil
            return
        }
        // The bars that follow it in the song, up to the loop's end.
        var last = index
        while last + 1 < events.order.count, events.order[last] < loop.upperBound,
            events.order[last + 1] == events.order[last] + 1
        {
            last += 1
        }
        let end = last + 1 < events.order.count ? events.barStarts[last + 1] : events.length
        score.playBar.songLine.loop = (start / length)...(events.seconds(at: end) / length)
    }
}
