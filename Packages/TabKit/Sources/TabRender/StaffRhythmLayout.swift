import CoreGraphics
import CoreText

/// Places one line's rhythm on the staff. Everything here is in staff spaces, y up from the
/// bottom line; `StaffRhythm.placed` turns the result into points on the page.
struct StaffRhythmBuilder {
    typealias Beat = StaffRhythm.Beat
    typealias Event = LayoutBuilder.StaffEvent

    /// A bar on this line: its marks, and each moment's x.
    struct Bar {
        var index: Int
        var left: CGFloat
        var staff: LayoutBuilder.StaffBar
        var xs: [Int: CGFloat]
        var hasTwoVoices: Bool { Set(staff.events.map(\.voice)).count > 1 }
    }

    struct Head {
        var beat: Beat
        var string: Int
        var place: Int
        var glyph: StaffGlyph
        var box: CGRect
        var y: CGFloat { CGFloat(place) / 2 }
    }

    private static let beamThickness: CGFloat = 0.5
    /// From one beam to the next.
    private static let beamStep: CGFloat = 0.75
    private static let beamletLength: CGFloat = 1.1
    private static let stemLength: CGFloat = 3.5
    private static let tupletGap: CGFloat = 0.35

    let bars: [Bar]
    /// Where the line's last bar ends.
    let right: CGFloat
    /// Points per staff space: stems are placed on whole half-points, so they stay sharp.
    let space: CGFloat
    /// A tuplet number's size.
    let numberSize: (Int) -> CGSize
    let heads: [Head]
    let signs: [CGRect]
    let headsByBeat: [Beat: [Head]]
    private var marks = StaffRhythm()

    init(bars: [Bar], right: CGFloat, space: CGFloat, numberSize: @escaping (Int) -> CGSize) {
        self.bars = bars
        self.right = right
        self.space = space
        self.numberSize = numberSize
        heads = bars.flatMap { bar in
            bar.staff.heads.compactMap { head in
                bar.xs[head.tick].map { x in
                    Head(
                        beat: Beat(bar: bar.index, tick: head.tick, voice: head.voice),
                        string: head.string, place: head.place, glyph: head.glyph,
                        box: head.glyph.box.offsetBy(
                            dx: x + head.left, dy: CGFloat(head.place) / 2))
                }
            }
        }
        signs = bars.flatMap { bar in
            bar.staff.signs.compactMap { sign in
                bar.xs[sign.tick].map {
                    sign.box.offsetBy(dx: $0 + sign.x, dy: CGFloat(sign.place) / 2)
                }
            }
        }
        headsByBeat = Dictionary(grouping: heads, by: \.beat).mapValues {
            $0.sorted { $0.place < $1.place }
        }
    }

    mutating func rhythm(ties: [LayoutBuilder.StaffTie]) -> StaffRhythm {
        marks = StaffRhythm()
        for bar in bars { addStems(bar) }
        for bar in bars { addDots(bar) }
        for voice in 0...1 {
            for bar in bars { addRests(bar, voice: voice) }
        }
        for bar in bars { addTuplets(bar) }
        addTies(ties)
        return marks
    }

    private func beat(_ event: Event, in bar: Bar) -> Beat {
        Beat(bar: bar.index, tick: event.tick, voice: event.voice)
    }

    // MARK: Stems, flags, beams

    private mutating func addStems(_ bar: Bar) {
        var done: Set<Int> = []
        for event in bar.staff.events where !event.isRest && event.duration >= -1 {
            guard let run = event.run else {
                addStem(event, in: bar)
                continue
            }
            guard done.insert(run).inserted else { continue }
            let members = bar.staff.events.filter { $0.run == run }
            if members.count > 1 { addBeam(members, in: bar) } else { addStem(event, in: bar) }
        }
    }

    /// The middle of the stem: right of the head for one pointing up, left for one pointing down.
    private func stemX(_ heads: [Head], up: Bool) -> CGFloat {
        let x =
            up
            ? (heads.map(\.box.maxX).min() ?? 0) - LayoutBuilder.stemThickness / 2
            : (heads.map(\.box.minX).max() ?? 0) + LayoutBuilder.stemThickness / 2
        return (x * space * 2).rounded() / 2 / space
    }

    /// From the head furthest from the stem's end to `end`.
    private mutating func addStem(
        _ beat: Beat, heads: [Head], up: Bool, x: CGFloat, end: CGFloat
    ) {
        guard let head = up ? heads.first : heads.last else { return }
        let start = head.y + (up ? 1 : -1) * head.glyph.stemAnchor
        marks.stems.append(
            .init(
                beat: beat, isUp: up,
                frame: CGRect(
                    x: x - LayoutBuilder.stemThickness / 2, y: min(start, end),
                    width: LayoutBuilder.stemThickness, height: abs(end - start))))
    }

    /// A note on its own, with its flags.
    private mutating func addStem(_ event: Event, in bar: Bar) {
        let beat = beat(event, in: bar)
        guard let heads = headsByBeat[beat], let low = heads.first, let high = heads.last else {
            return
        }
        let up = event.stemUp
        let x = stemX(heads, up: up)
        // Far from the staff, a stem still reaches the middle line.
        var end = up ? max(high.y + Self.stemLength, 2) : min(low.y - Self.stemLength, 2)
        if event.duration >= 1 {
            // Longer where the flag would touch the note's own dot or head, and for each flag
            // beyond two.
            let clear: CGFloat = up ? (event.isDotted ? 0.5 : 0) : 0.25
            end += (up ? 1 : -1) * (clear + 0.75 * CGFloat(max(0, Int(event.duration) - 2)))
            let glyph = StaffGlyph.flag(event)
            marks.flags.append(
                .init(
                    beat: beat, glyph: glyph,
                    frame: glyph.box.offsetBy(
                        dx: x - LayoutBuilder.stemThickness / 2, dy: end - glyph.flagAnchor)))
        }
        addStem(beat, heads: heads, up: up, x: x, end: end)
    }

    private struct BeamPiece {
        var first: Int
        var last: Int
        var level: Int
        var from: CGFloat
        var to: CGFloat
    }

    /// Notes joined by a beam that leans the way they go, by at most a space.
    private mutating func addBeam(_ members: [Event], in bar: Bar) {
        let beats = members.map { beat($0, in: bar) }
        let chords = beats.map { headsByBeat[$0] ?? [] }
        guard let up = members.first?.stemUp, chords.allSatisfy({ !$0.isEmpty }) else { return }
        let sign: CGFloat = up ? 1 : -1
        let xs = chords.map { stemX($0, up: up) }
        // Heights towards the beam count up, so both directions read the same.
        let near = chords.map { sign * ((up ? $0.last : $0.first)?.y ?? 0) }
        let (firstX, lastX) = (xs[0], xs[xs.count - 1])
        let (firstY, lastY) = (near[0], near[near.count - 1])
        let deepest = members.map { Int($0.duration) }.max() ?? 1

        let slant = Self.slant(near, width: lastX - firstX)
        let slope = slant / max(lastX - firstX, 0.1)
        let least = Self.stemLength - 0.25 + 0.5 * CGFloat(deepest - 1)
        var start = (firstY + lastY) / 2 + Self.stemLength - slant / 2
        for (x, y) in zip(xs, near) {
            start = max(start, max(y + least, sign * 2) - slope * (x - firstX))
        }
        let pieces = Self.pieces(members, xs: xs)
        func edge(_ x: CGFloat, level: Int) -> CGFloat {
            start + slope * (x - firstX) - CGFloat(level - 1) * Self.beamStep
        }
        // No beam cuts through a head or a sign, of either voice.
        let obstacles = heads.map(\.box) + signs
        func isBlocked() -> Bool {
            pieces.contains { piece in
                obstacles.contains { box in
                    let from = max(piece.from, box.minX + 0.02)
                    let to = min(piece.to, box.maxX - 0.02)
                    guard from < to else { return false }
                    return [from, to].contains { x in
                        let outer = sign * edge(x, level: piece.level)
                        let inner = outer - sign * Self.beamThickness
                        return max(outer, inner) > box.minY - 0.25
                            && min(outer, inner) < box.maxY + 0.25
                    }
                }
            }
        }
        let limit = start + 8
        while start < limit && isBlocked() { start += 0.25 }

        for (index, beat) in beats.enumerated() {
            addStem(
                beat, heads: chords[index], up: up, x: xs[index],
                end: sign * edge(xs[index], level: 1))
        }
        for piece in pieces {
            marks.beams.append(
                .init(
                    first: beats[piece.first], last: beats[piece.last], level: piece.level,
                    start: CGPoint(
                        x: piece.from, y: sign * edge(piece.from, level: piece.level)),
                    end: CGPoint(x: piece.to, y: sign * edge(piece.to, level: piece.level)),
                    depth: -sign * Self.beamThickness))
        }
    }

    /// How far a beam rises from its first note to its last: more for a wider interval, less for
    /// notes close together, and not at all when a middle note stands nearest the beam.
    private static func slant(_ near: [CGFloat], width: CGFloat) -> CGFloat {
        let (first, last) = (near[0], near[near.count - 1])
        guard !near.dropFirst().dropLast().contains(where: { $0 >= max(first, last) }) else {
            return 0
        }
        let places = Int(((last - first) * 2).rounded())
        let size: CGFloat = [0, 0.25, 0.5, 0.75, 0.75, 1][min(abs(places), 5)]
        return (places < 0 ? -1 : 1) * (width < 3 ? min(size, 0.5) : size)
    }

    /// The first beam joins them all; further ones join neighbours short enough, or are a stub
    /// towards the beam's inside.
    private static func pieces(_ members: [Event], xs: [CGFloat]) -> [BeamPiece] {
        let half = LayoutBuilder.stemThickness / 2
        var pieces: [BeamPiece] = []
        for level in 1...max(1, members.map { Int($0.duration) }.max() ?? 1) {
            var index = 0
            while index < members.count {
                guard members[index].duration >= level else {
                    index += 1
                    continue
                }
                var last = index
                while last + 1 < members.count, members[last + 1].duration >= level { last += 1 }
                var (from, to) = (xs[index] - half, xs[last] + half)
                if last == index {
                    if last == members.count - 1 {
                        from = xs[last] - beamletLength
                    } else {
                        to = xs[index] + beamletLength
                    }
                }
                pieces.append(.init(first: index, last: last, level: level, from: from, to: to))
                index = last + 1
            }
        }
        return pieces
    }

    // MARK: Dots and rests

    /// Beside each head, in a space: a head on a line has its dot in the space above, or below
    /// for the lower voice.
    private mutating func addDots(_ bar: Bar) {
        for event in bar.staff.events where event.isDotted && !event.isRest {
            let beat = beat(event, in: bar)
            var used: Set<Int> = []
            for head in headsByBeat[beat] ?? [] {
                var place = head.place
                if place.isMultiple(of: 2) { place += event.voice == 0 ? 1 : -1 }
                if used.contains(place) { place += place > head.place ? -2 : 2 }
                guard used.insert(place).inserted else { continue }
                let beside = (0...1).flatMap { voice in
                    (headsByBeat[Beat(bar: beat.bar, tick: beat.tick, voice: voice)] ?? [])
                        .filter { voice == beat.voice || abs($0.place - head.place) <= 2 }
                }
                let x = (beside.map(\.box.maxX).max() ?? 0) + LayoutBuilder.dotGap
                addDot(beat, x: x, y: CGFloat(place) / 2)
            }
        }
    }

    private mutating func addDot(_ beat: Beat, x: CGFloat, y: CGFloat) {
        marks.dots.append(
            .init(beat: beat, glyph: .dot, frame: StaffGlyph.dot.box.offsetBy(dx: x, dy: y)))
    }

    /// Everything drawn so far that a rest must keep clear of, with the room it wants.
    private func isClear(_ box: CGRect) -> Bool {
        func isFree(_ frames: [CGRect], gap: CGFloat) -> Bool {
            !frames.contains { $0.insetBy(dx: -0.1, dy: -gap).intersects(box) }
        }
        return isFree(heads.map(\.box), gap: 0.2) && isFree(signs, gap: 0.2)
            && isFree(marks.stems.map(\.frame), gap: 0.2)
            && isFree(marks.flags.map(\.frame), gap: 0.2)
            && isFree(marks.dots.map(\.frame), gap: 0.2)
            && isFree(marks.beams.map { StaffRhythm.bounds($0.corners) }, gap: 0.2)
            && isFree(marks.rests.map(\.frame), gap: 0.5)
    }

    /// In the middle of the staff for one voice; with two, on its voice's side, moved a line at a
    /// time until it's clear of everything.
    private mutating func addRests(_ bar: Bar, voice: Int) {
        let hasTwoVoices = bar.hasTwoVoices
        for event in bar.staff.events where event.isRest && event.voice == voice {
            guard let x = bar.xs[event.tick] else { continue }
            let beat = beat(event, in: bar)
            let glyph = StaffGlyph.rest(event.duration)
            let isBlock = event.duration <= -1
            let usual: CGFloat =
                hasTwoVoices
                ? (voice == 0 ? (isBlock ? 4 : 3) : (isBlock ? 0 : 1))
                : (event.duration <= -2 ? 3 : 2)
            let outward: CGFloat = voice == 0 ? 1 : -1
            let others = headsByBeat[Beat(bar: beat.bar, tick: beat.tick, voice: 1 - voice)] ?? []
            func box(_ step: CGFloat) -> CGRect {
                glyph.box.offsetBy(dx: x - glyph.box.midX, dy: usual + outward * step)
            }
            // Towards the other voice only while its notes stay on their own side.
            let steps: [CGFloat] = [0, 1, -1, 2, -2, 3, 4, 5, 6, 7, 8, 9]
            let step =
                steps.first { step in
                    let box = box(step)
                    let isOnItsSide = others.allSatisfy {
                        voice == 0 ? box.minY > $0.box.maxY : box.maxY < $0.box.minY
                    }
                    return (step >= 0 || isOnItsSide) && isClear(box)
                } ?? 9
            let frame = box(step)
            let y = usual + outward * step
            marks.rests.append(.init(beat: beat, glyph: glyph, frame: frame))
            if isBlock && (y > 4 || y < 0) {
                marks.restLines.append(CGRect(x: x - 1, y: y - 0.08, width: 2, height: 0.16))
            }
            if event.isDotted { addDot(beat, x: frame.maxX + LayoutBuilder.dotGap, y: y + 0.5) }
        }
    }

    // MARK: Tuplets

    /// The number beyond the stems, with a bracket unless one beam joins the notes.
    private mutating func addTuplets(_ bar: Bar) {
        for voice in 0...1 {
            let events = bar.staff.events.filter { $0.voice == voice }
            var index = 0
            while index < events.count {
                let first = events[index]
                guard first.tuplet.enters != 1 else {
                    index += 1
                    continue
                }
                var length = 3840 >> max(0, Int(first.duration) + 2)
                if first.isDotted { length = length * 3 / 2 }
                var end = index
                var total = 0
                while end < events.count, events[end].tuplet == first.tuplet,
                    total < length * first.tuplet.times
                {
                    total += events[end].ticks
                    end += 1
                }
                addTuplet(Array(events[index..<max(end, index + 1)]), in: bar)
                index = max(end, index + 1)
            }
        }
    }

    private mutating func addTuplet(_ members: [Event], in bar: Bar) {
        guard let first = members.first else { return }
        let beats = members.map { beat($0, in: bar) }
        let up = first.stemUp
        let sign: CGFloat = up ? 1 : -1
        var own: [CGRect] = beats.flatMap { headsByBeat[$0] ?? [] }.map(\.box)
        own += marks.stems.filter { beats.contains($0.beat) }.map(\.frame)
        own += marks.flags.filter { beats.contains($0.beat) }.map(\.frame)
        own += marks.rests.filter { beats.contains($0.beat) }.map(\.frame)
        let beams = marks.beams.filter { beats.contains($0.first) }
        let all = own + beams.map { StaffRhythm.bounds($0.corners) }
        guard let left = own.map(\.minX).min(), let right = own.map(\.maxX).max(),
            let far = all.map({ up ? $0.maxY : -$0.minY }).max()
        else { return }
        let size = numberSize(first.tuplet.enters)
        var middle = (left + right) / 2
        var y = sign * (far + Self.tupletGap + size.height / 2)
        let isBeamed =
            members.count > 1 && first.run != nil && members.allSatisfy { $0.run == first.run }
        if isBeamed, let beam = beams.first(where: { $0.level == 1 }) {
            // Along the slanted beam, between the outer stems.
            let stems = marks.stems.filter { beats.contains($0.beat) }.map(\.frame.midX)
            middle = ((stems.min() ?? middle) + (stems.max() ?? middle)) / 2
            let share = (middle - beam.start.x) / (beam.end.x - beam.start.x)
            let lean = abs((beam.end.y - beam.start.y) / (beam.end.x - beam.start.x))
            y =
                beam.start.y + (beam.end.y - beam.start.y) * share
                + sign * (Self.tupletGap + size.height / 2 + lean * size.width / 2)
        }
        var tuplet = StaffRhythm.Tuplet(
            beat: beats[0], number: first.tuplet.enters,
            frame: CGRect(
                x: middle - size.width / 2, y: y - size.height / 2, width: size.width,
                height: size.height), bracket: [])
        if !isBeamed {
            let gap = size.width / 2 + 0.3
            let hook = y - sign * 0.7
            tuplet.bracket = [
                [
                    CGPoint(x: left, y: hook), CGPoint(x: left, y: y),
                    CGPoint(x: max(left, middle - gap), y: y),
                ],
                [
                    CGPoint(x: min(right, middle + gap), y: y),
                    CGPoint(x: right, y: y), CGPoint(x: right, y: hook),
                ],
            ]
        }
        marks.tuplets.append(tuplet)
    }

    // MARK: Ties

    private struct Arc {
        var start: CGFloat
        var end: CGFloat
        var y: CGFloat
        var isAbove: Bool
        var rise: CGFloat { min(1, 0.3 + (end - start) * 0.08) }
    }

    private mutating func addTies(_ ties: [LayoutBuilder.StaffTie]) {
        let here = Set(bars.map(\.index))
        for tie in ties where here.contains(tie.from.bar) || here.contains(tie.to.bar) {
            let from = headsByBeat[tie.from]?.first { $0.string == tie.string }
            let to = headsByBeat[tie.to]?.first { $0.string == tie.string }
            guard let head = from ?? to else { continue }
            let above = curvesUp(tie, at: head)
            // Tight ties reach over a head: voice 1's over the second, voice 2's over the first.
            let borrowing: [Borrow] =
                tie.to.voice == 0 ? [.second, .first, .both] : [.first, .second, .both]
            var best: (arc: Arc, cost: Int)?
            for (rank, side) in [above, !above].enumerated() {
                for (order, borrow) in borrowing.enumerated() {
                    let arc = arc(from: from, to: to, isAbove: side, borrow: borrow)
                    let cost = collisions(of: arc) * 10 + rank * 3 + order
                    if cost < best?.cost ?? .max { best = (arc, cost) }
                }
            }
            guard let arc = best?.arc else { continue }
            marks.ties.append(
                .init(
                    string: tie.string, from: from == nil ? nil : tie.from,
                    to: to == nil ? nil : tie.to, start: CGPoint(x: arc.start, y: arc.y),
                    end: CGPoint(x: arc.end, y: arc.y), bend: arc.isAbove ? arc.rise : -arc.rise))
        }
    }

    /// Away from the other voice, or from the stem of a voice alone. In a chord the upper ties
    /// curve up and the lower ones down.
    private func curvesUp(_ tie: LayoutBuilder.StaffTie, at head: Head) -> Bool {
        guard let bar = bars.first(where: { $0.index == head.beat.bar }) else { return true }
        let event = bar.staff.events.first {
            $0.tick == head.beat.tick && $0.voice == head.beat.voice
        }
        let above = bar.hasTwoVoices ? tie.to.voice == 0 : !(event?.stemUp ?? true)
        let chord = headsByBeat[head.beat] ?? []
        let target = bars.first { $0.index == tie.to.bar } ?? bar
        let held =
            target.staff.events.first {
                $0.tick == tie.to.tick && $0.voice == tie.to.voice
            }?.held ?? []
        let tied = chord.filter { held.contains($0.string) }
        if tied.count > 1, let index = tied.firstIndex(where: { $0.string == head.string }) {
            return 2 * index + 1 == tied.count ? above : 2 * index + 1 > tied.count
        }
        func isCrowded(_ up: Bool) -> Bool {
            chord.contains {
                let distance = ($0.place - head.place) * (up ? 1 : -1)
                return $0.string != head.string && distance > 0 && distance <= 2
            }
        }
        return isCrowded(above) && !isCrowded(!above) ? !above : above
    }

    private enum Borrow { case first, second, both }

    private func arc(from: Head?, to: Head?, isAbove: Bool, borrow: Borrow) -> Arc {
        let shortest = LayoutBuilder.shortestTie
        let side: CGFloat = isAbove ? 1 : -1
        let middle = (from ?? to)?.y ?? 0
        var arc = Arc(start: 0, end: 0, y: middle + side * 0.45, isAbove: isAbove)
        if let from {
            arc.start = from.box.maxX + 0.1
            for dot in marks.dots
            where dot.beat == from.beat && dot.frame.minY < arc.y + 0.3
                && dot.frame.maxY > arc.y - 0.3
            {
                arc.start = max(arc.start, dot.frame.maxX + 0.1)
            }
        }
        if let to {
            arc.end = to.box.minX - 0.1
            let start = from == nil ? arc.end - 2 : arc.start
            for sign in signs
            where sign.maxX > arc.end - 0.6 && sign.minX < arc.end
                && sign.minY < arc.y + (isAbove ? 0.5 : 0)
                && sign.maxY > arc.y - (isAbove ? 0 : 0.5)
                && sign.minX - 0.1 - start > shortest
            {
                arc.end = sign.minX - 0.1
            }
        }
        // Half a tie: from the start of the line, or to its end.
        if from == nil {
            arc.start = min(max((bars.first?.left ?? 0) - 0.3, arc.end - 2.5), arc.end - 1.4)
        }
        if to == nil { arc.end = right - 0.1 }
        guard arc.end - arc.start < shortest else { return arc }
        // Too tight to fit between the heads: lifted clear, and over one of them a little.
        arc.y = middle + side * 0.72
        guard let from, let to else {
            arc.start = arc.end - shortest
            return arc
        }
        switch borrow {
        case .second: arc.end = min(to.box.midX + 0.2, arc.start + shortest)
        case .first: arc.start = max(from.box.midX - 0.2, arc.end - shortest)
        case .both:
            let more = (shortest - (arc.end - arc.start)) / 2
            arc.start -= more
            arc.end += more
        }
        return arc
    }

    /// How many marks an arc runs into; heads and signs count twice.
    private func collisions(of arc: Arc) -> Int {
        let height = arc.rise * 4 / 3 * (arc.isAbove ? 1 : -1)
        let points = (0...24).map { step -> CGPoint in
            let t = CGFloat(step) / 24
            let u = 1 - t
            let inset = (arc.end - arc.start) * StaffRhythm.Tie.shoulder
            let middle = 3 * u * u * t * (arc.start + inset) + 3 * u * t * t * (arc.end - inset)
            return CGPoint(
                x: u * u * u * arc.start + middle + t * t * t * arc.end,
                y: arc.y + 3 * u * t * height)
        }
        func hits(_ frames: [CGRect]) -> Int {
            frames.filter { frame in
                frame.minX < arc.end && frame.maxX > arc.start
                    && points.contains { frame.insetBy(dx: 0.04, dy: 0.04).contains($0) }
            }.count
        }
        var others: [CGRect] = marks.stems.map(\.frame)
        others += marks.flags.map(\.frame)
        others += marks.rests.map(\.frame)
        others += marks.dots.map(\.frame)
        others += marks.beams.map { StaffRhythm.bounds($0.corners) }
        others += marks.tuplets.map(\.frame)
        others += marks.ties.map(\.frame)
        return 2 * (hits(heads.map(\.box)) + hits(signs)) + hits(others)
    }
}

extension StaffRhythm {
    static func bounds(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }
    }

    /// Everything the rhythm covers; null when there is none.
    var bounds: CGRect {
        var frames: [CGRect] = stems.map(\.frame) + restLines
        frames += beams.map { Self.bounds($0.corners) }
        frames += (flags + rests + dots).map(\.frame)
        frames += ties.map(\.frame)
        for tuplet in tuplets {
            frames.append(tuplet.frame)
            frames += tuplet.bracket.map(Self.bounds)
        }
        return frames.reduce(.null) { $0.union($1) }
    }

    /// From staff spaces above the bottom line to points on the page.
    func placed(space: CGFloat, bottomLine: CGFloat) -> StaffRhythm {
        func point(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * space, y: bottomLine - point.y * space)
        }
        func frame(_ frame: CGRect) -> CGRect {
            CGRect(
                x: frame.minX * space, y: bottomLine - frame.maxY * space,
                width: frame.width * space, height: frame.height * space)
        }
        var result = self
        for index in stems.indices { result.stems[index].frame = frame(stems[index].frame) }
        for index in beams.indices {
            result.beams[index].start = point(beams[index].start)
            result.beams[index].end = point(beams[index].end)
            result.beams[index].depth = -beams[index].depth * space
        }
        for index in flags.indices { result.flags[index].frame = frame(flags[index].frame) }
        for index in rests.indices { result.rests[index].frame = frame(rests[index].frame) }
        for index in dots.indices { result.dots[index].frame = frame(dots[index].frame) }
        for index in tuplets.indices {
            result.tuplets[index].frame = frame(tuplets[index].frame)
            result.tuplets[index].bracket = tuplets[index].bracket.map { $0.map(point) }
        }
        for index in ties.indices {
            result.ties[index].start = point(ties[index].start)
            result.ties[index].end = point(ties[index].end)
            result.ties[index].bend = -ties[index].bend * space
        }
        result.restLines = restLines.map(frame)
        return result
    }
}

extension LayoutBuilder {
    /// The rhythm and techniques of a line's bars, in staff spaces above the bottom line.
    /// `left`: where the music starts, after the clef and key.
    func staffMarks(
        _ bars: [PlacedBar], links: [Link], left: CGFloat, right: CGFloat
    ) -> (rhythm: StaffRhythm, techniques: StaffTechniques) {
        guard notation != nil else { return (StaffRhythm(), StaffTechniques()) }
        let space = style.staffSpace
        let font = fonts.symbols(size: 4 * space)
        var builder = StaffRhythmBuilder(
            bars: bars.compactMap { bar in
                bar.measured.staff.map { staff in
                    .init(
                        index: bar.measured.index, left: bar.left / space, staff: staff,
                        xs: Dictionary(
                            zip(bar.measured.ticks, bar.positions.map { (bar.left + $0) / space }),
                            uniquingKeysWith: { first, _ in first }))
                }
            }, right: right / space, space: space,
            numberSize: { number in
                let text = TabFonts.line(Self.tupletDigits(number), font: font, color: nil)
                let size = CTLineGetBoundsWithOptions(text, .useGlyphPathBounds).size
                return CGSize(width: size.width / space, height: size.height / space)
            })
        let rhythm = builder.rhythm(ties: staffTies)
        var techniques = StaffTechniqueBuilder(
            staff: builder, rhythm: rhythm, links: links, left: left / space,
            fingerSize: { text, isPicking in
                let line = TabFonts.line(text, font: fonts.staffFinger(isPicking), color: nil)
                let size = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).size
                return CGSize(width: size.width / space, height: size.height / space)
            })
        return (rhythm, techniques.techniques())
    }

    /// Bravura's slanted tuplet digits.
    static func tupletDigits(_ number: Int) -> String {
        String(
            String(number).compactMap { $0.wholeNumberValue }.compactMap {
                Unicode.Scalar(0xE880 + $0).map(Character.init)
            })
    }
}
