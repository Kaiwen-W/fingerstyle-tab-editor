import CoreGraphics
import CoreText

/// Rhythm marks for a line, in one of the three styles (S2.3).
extension LayoutBuilder {
    /// A bar placed on its line: where it starts, and where its columns are from there.
    struct PlacedBar {
        var measured: MeasuredBar
        var left: CGFloat
        var width: CGFloat
        var positions: [CGFloat]

        func x(atTick tick: Int) -> CGFloat? {
            measured.ticks.firstIndex(of: tick).map { left + positions[$0] }
        }
    }

    /// Room for rhythm above and below the strings.
    var rhythmRoom: (above: CGFloat, below: CGFloat) {
        let beside = style.rhythmOffset + style.stemLength + style.tupletRoom
        let onNumbers = style.numbersStemReach + style.tupletRoom + 1
        switch rhythm {
        // The staff shows the rhythm, so little is kept free below the tab.
        case nil: return (0, notation == nil ? style.rhythmSpace : style.notationTail)
        case .underTab: return (0, beside)
        case .aboveAndBelow: return (beside, beside)
        case .onNumbers: return (onNumbers, onNumbers)
        }
    }

    /// Something to draw a rhythm mark for: a beat of one voice, or (style A) a moment where
    /// anything is plucked.
    private struct Event {
        var x: CGFloat
        /// Bar (position on the line) and beam group, so beams never cross either.
        var bar: Int
        var group: Int
        var ticks: Int
        var duration: Int8
        var isDotted: Bool
        var tuplet: (enters: Int, times: Int)
        var isRest: Bool
        var played: [Int]
        var held: [Int]

        var isBeamable: Bool { !isRest && duration >= 1 }
    }

    func rhythmMarks(
        _ rhythmStyle: RhythmStyle, bars: [PlacedBar], line: TabLayout.Line
    ) -> TabLayout.Rhythm {
        var marks = TabLayout.Rhythm()
        let notes = line.bars.flatMap(\.notes)
        switch rhythmStyle {
        case .underTab:
            addMarks(mergedEvents(bars), voice: 0, up: false, rhythmStyle, line, notes, &marks)
        case .aboveAndBelow, .onNumbers:
            for (voice, up) in [(1, true), (2, false)] {
                let events = voiceEvents(bars, voice: voice - 1)
                addMarks(events, voice: voice, up: up, rhythmStyle, line, notes, &marks)
                addTies(events, voice: voice, line, notes, &marks)
            }
        }
        return marks
    }

    // MARK: Events

    private func voiceEvents(_ bars: [PlacedBar], voice: Int) -> [Event] {
        bars.enumerated().flatMap { position, bar -> [Event] in
            guard voice < bar.measured.voices.count else { return [] }
            return bar.measured.voices[voice].compactMap { beat in
                bar.x(atTick: beat.tick).map { x in
                    Event(
                        x: x, bar: position, group: group(of: beat.tick, in: bar.measured),
                        ticks: beat.ticks, duration: beat.duration, isDotted: beat.isDotted,
                        tuplet: beat.tuplet, isRest: beat.isRest, played: beat.played,
                        held: beat.held)
                }
            }
        }
    }

    /// Style A: one event per moment something is plucked (or all voices rest), lasting until
    /// the next. Moments where notes are only held are left out.
    private func mergedEvents(_ bars: [PlacedBar]) -> [Event] {
        var events: [Event] = []
        for (position, bar) in bars.enumerated() {
            var moments: [(tick: Int, plucked: Bool, beats: [MeasuredBar.Beat])] = []
            for tick in bar.measured.ticks {
                let beats = bar.measured.voices.flatMap { $0.filter { $0.tick == tick } }
                let plucked = beats.contains { !$0.isRest && !$0.played.isEmpty }
                if plucked || (!beats.isEmpty && beats.allSatisfy(\.isRest)) {
                    moments.append((tick, plucked, beats))
                }
            }
            for (number, moment) in moments.enumerated() {
                guard let x = bar.x(atTick: moment.tick) else { continue }
                let next =
                    number + 1 < moments.count ? moments[number + 1].tick : bar.measured.length
                let length = max(next - moment.tick, 0)
                // A beat that lasts exactly this long gives its own value (keeps tuplets right).
                let match = moment.beats.first {
                    $0.isRest == !moment.plucked && $0.ticks == length
                }
                let value = match.map { ($0.duration, $0.isDotted) } ?? Self.value(ofTicks: length)
                events.append(
                    Event(
                        x: x, bar: position, group: group(of: moment.tick, in: bar.measured),
                        ticks: length, duration: value.0, isDotted: value.1,
                        tuplet: match?.tuplet ?? (1, 1), isRest: !moment.plucked,
                        played: moment.beats.flatMap(\.played), held: moment.beats.flatMap(\.held)))
            }
        }
        return events
    }

    /// The longest plain or dotted note that fits in `ticks`.
    private static func value(ofTicks ticks: Int) -> (Int8, Bool) {
        let table: [(Int, Int8, Bool)] = [
            (3840, -2, false), (2880, -1, true), (1920, -1, false), (1440, 0, true),
            (960, 0, false),
            (720, 1, true), (480, 1, false), (360, 2, true), (240, 2, false), (180, 3, true),
            (120, 3, false), (60, 4, false),
        ]
        let hit = table.first { $0.0 <= ticks } ?? table[table.count - 1]
        return (hit.1, hit.2)
    }

    private func group(of tick: Int, in bar: MeasuredBar) -> Int {
        bar.beamGroupEnds.firstIndex { tick < $0 } ?? bar.beamGroupEnds.count
    }

    // MARK: Stems, rests, beams, flags, dots, tuplets

    private func addMarks(
        _ events: [Event], voice: Int, up: Bool, _ rhythmStyle: RhythmStyle,
        _ line: TabLayout.Line, _ notes: [TabLayout.NoteMark], _ marks: inout TabLayout.Rhythm
    ) {
        let beside = rhythmStyle != .onNumbers
        let away: CGFloat = up ? -1 : 1  // away from the strings
        // Style B: voice 1's rhythm sits above the technique row when the line has one.
        let top =
            beside
            ? min(line.techniques.row?.lowerBound ?? line.staffTop, line.staffTop) : line.staffTop
        let edge = up ? top : line.staffBottom
        let beamLine =
            beside
            ? edge + away * (style.rhythmOffset + style.stemLength)
            : edge + away * style.numbersStemReach
        let restY =
            beside
            ? edge + away * (style.rhythmOffset + style.stemLength / 2)
            : edge + away * (style.numbersStemReach / 2 + 3)
        let digitHeight = CTFontGetCapHeight(fonts.fret)

        for event in events {
            if event.isRest {
                let center = CGPoint(x: event.x, y: restY)
                marks.rests.append(.init(voice: voice, center: center, duration: event.duration))
                if event.isDotted {
                    marks.dots.append(
                        .init(voice: voice, center: CGPoint(x: event.x + 6, y: restY - 2)))
                }
                continue
            }
            let strings = event.played.isEmpty ? event.held : event.played
            var anchor = edge + away * style.rhythmOffset
            if !beside, let outer = up ? strings.min() : strings.max() {
                let clearance = event.played.isEmpty ? 2 : digitHeight / 2 + 2.5
                anchor = line.stringYs[outer - 1] + away * clearance
            }
            let isLong = event.duration <= -1  // half or whole
            var end = beamLine
            if beside && isLong { end = anchor + (beamLine - anchor) / 2 }
            if !beside && isLong, let outer = up ? event.played.min() : event.played.max(),
                let number = notes.first(where: {
                    $0.string == outer && abs($0.frame.midX - event.x) < 0.01
                })
            {
                marks.circles.append(
                    .init(voice: voice, frame: number.frame.insetBy(dx: -3, dy: -3)))
            }
            if !(beside && event.duration <= -2) {
                let crossed = notes.filter {
                    $0.frame.minX < event.x + 0.5 && $0.frame.maxX > event.x - 0.5
                }.map { ($0.frame.minY - 1)...($0.frame.maxY + 1) }
                for piece in Self.segments(
                    from: min(anchor, end), to: max(anchor, end), avoiding: crossed)
                where piece.upperBound - piece.lowerBound > 0.5 {
                    marks.stems.append(
                        .init(
                            voice: voice, x: event.x, top: piece.lowerBound,
                            bottom: piece.upperBound, width: style.stemWidth))
                }
            }
            if event.isDotted {
                marks.dots.append(
                    .init(voice: voice, center: CGPoint(x: event.x + 3.5, y: end - away * 5)))
            }
        }
        addBeams(events, voice: voice, up: up, beamLine: beamLine, &marks)
        addTuplets(events, voice: voice, up: up, beamLine: beamLine, &marks)
    }

    /// Eighths and shorter in the same beam group are joined; a lone one gets a flag. Sixteenths
    /// get a second beam (a short one when alone), and so on.
    private func addBeams(
        _ events: [Event], voice: Int, up: Bool, beamLine: CGFloat,
        _ marks: inout TabLayout.Rhythm
    ) {
        let primaryTop = up ? beamLine : beamLine - style.beamThickness
        var run: [Event] = []
        func finish() {
            defer { run = [] }
            guard let first = run.first, let last = run.last else { return }
            guard run.count > 1 else {
                marks.flags.append(
                    .init(
                        voice: voice, x: first.x, y: beamLine, stemUp: up,
                        count: Int(first.duration)))
                return
            }
            marks.beams.append(
                .init(
                    voice: voice,
                    frame: CGRect(
                        x: first.x - 0.5, y: primaryTop, width: last.x - first.x + 1,
                        height: style.beamThickness)))
            let deepest = Int(run.map(\.duration).max() ?? 1)
            guard deepest >= 2 else { return }
            for level in 2...deepest {
                let offset = CGFloat(level - 1) * (style.beamThickness + style.beamGap)
                let top = up ? primaryTop + offset : primaryTop - offset
                for (index, event) in run.enumerated() where event.duration >= level {
                    let next = index + 1 < run.count ? run[index + 1] : nil
                    let previous = index > 0 ? run[index - 1] : nil
                    var span: (CGFloat, CGFloat)?
                    if let next, next.duration >= level {
                        span = (event.x - 0.5, next.x + 0.5)
                    } else if (previous?.duration ?? 0) < level {
                        span =
                            index == run.count - 1
                            ? (event.x + 0.5 - style.beamletLength, event.x + 0.5)
                            : (event.x - 0.5, event.x - 0.5 + style.beamletLength)
                    }
                    if let span {
                        marks.beams.append(
                            .init(
                                voice: voice,
                                frame: CGRect(
                                    x: span.0, y: top, width: span.1 - span.0,
                                    height: style.beamThickness)))
                    }
                }
            }
        }
        for event in events {
            if !event.isBeamable
                || run.last.map({ $0.bar != event.bar || $0.group != event.group })
                    == true
            {
                finish()
            }
            if event.isBeamable { run.append(event) }
        }
        finish()
    }

    /// Each group of tuplet notes gets its number beyond the beams, with a bracket unless one
    /// beam already joins them.
    private func addTuplets(
        _ events: [Event], voice: Int, up: Bool, beamLine: CGFloat,
        _ marks: inout TabLayout.Rhythm
    ) {
        var index = 0
        while index < events.count {
            let first = events[index]
            guard first.tuplet.enters != 1 else {
                index += 1
                continue
            }
            var nominal = 3840 >> max(0, Int(first.duration) + 2)
            if first.isDotted { nominal = nominal * 3 / 2 }
            let target = nominal * first.tuplet.times
            var end = index
            var total = 0
            while end < events.count, events[end].tuplet == first.tuplet,
                events[end].bar == first.bar,
                total < target
            {
                total += events[end].ticks
                end += 1
            }
            let members = events[index..<end]
            let last = members.last ?? first
            let oneBeam =
                members.allSatisfy(\.isBeamable) && Set(members.map(\.group)).count == 1
            marks.tuplets.append(
                .init(
                    voice: voice, number: first.tuplet.enters,
                    center: CGPoint(x: (first.x + last.x) / 2, y: beamLine + (up ? -6.5 : 6.5)),
                    bracket: oneBeam ? nil : first.x...last.x, stemUp: up))
            index = end
        }
    }

    // MARK: Ties (styles B and C)

    /// A beat that only holds notes gets an arc over each held string, from the number it holds
    /// (or the start of the line) to the beat.
    private func addTies(
        _ events: [Event], voice: Int, _ line: TabLayout.Line, _ notes: [TabLayout.NoteMark],
        _ marks: inout TabLayout.Rhythm
    ) {
        let digitHeight = CTFontGetCapHeight(fonts.fret)
        var lastRight: [Int: CGFloat] = [:]
        for event in events where !event.isRest {
            guard event.played.isEmpty else {
                for string in event.played {
                    if let number = notes.first(where: {
                        $0.string == string && abs($0.frame.midX - event.x) < 0.01
                    }) {
                        lastRight[string] = number.frame.maxX
                    }
                }
                continue
            }
            for string in event.held {
                let from = (lastRight[string] ?? line.staffLeft) + 1
                let to = event.x - 4
                guard to > from + 2 else { continue }
                marks.ties.append(
                    .init(
                        voice: voice, string: string, from: from, to: to,
                        y: line.stringYs[string - 1] - digitHeight / 2 - 1.5))
                lastRight[string] = event.x - 2
            }
        }
    }
}
