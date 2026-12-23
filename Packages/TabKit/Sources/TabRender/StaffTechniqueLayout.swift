import CoreGraphics
import CoreText
import TabKit

/// Places one line's techniques on the staff, after its rhythm. In staff spaces, y up from the
/// bottom line.
struct StaffTechniqueBuilder {
    typealias Beat = StaffRhythm.Beat
    typealias Head = StaffRhythmBuilder.Head
    typealias Struck = LayoutBuilder.PlayedNote

    /// A struck note of this line with its head.
    private struct Placed {
        var bar: Int
        var struck: Struck
        var head: Head
    }

    private let staff: StaffRhythmBuilder
    private let rhythm: StaffRhythm
    private let links: [LayoutBuilder.Link]
    /// Where the line's music starts, after the clef and key.
    private let left: CGFloat
    /// A finger's size, for the picking hand when true.
    private let fingerSize: (String, Bool) -> CGSize
    private let notes: [Placed]
    private let stems: [Beat: StaffRhythm.Stem]
    /// Everything on the staff so far, in small boxes.
    private var taken: [CGRect] = []
    private var marks = StaffTechniques()

    init(
        staff: StaffRhythmBuilder, rhythm: StaffRhythm, links: [LayoutBuilder.Link],
        left: CGFloat, fingerSize: @escaping (String, Bool) -> CGSize
    ) {
        self.staff = staff
        self.rhythm = rhythm
        self.links = links
        self.left = left
        self.fingerSize = fingerSize
        notes = staff.bars.flatMap { bar in
            bar.staff.struck.compactMap { struck in
                let beat = Beat(bar: bar.index, tick: struck.tick, voice: struck.voice)
                return staff.headsByBeat[beat]?.first { $0.string == struck.string }
                    .map { Placed(bar: bar.index, struck: struck, head: $0) }
            }
        }
        stems = Dictionary(rhythm.stems.map { ($0.beat, $0) }, uniquingKeysWith: { one, _ in one })
        taken = Self.covered(by: rhythm, staff: staff)
    }

    mutating func techniques() -> StaffTechniques {
        guard !notes.isEmpty || !links.isEmpty else { return marks }
        addNumbers()
        addSlidesInAndOut()
        addGraces()
        addSlides()
        addArticulations(staccato: true)
        addSlurs()
        addArticulations(staccato: false)
        addLetters()
        return marks
    }

    // MARK: What is in the way

    private static func covered(by rhythm: StaffRhythm, staff: StaffRhythmBuilder) -> [CGRect] {
        var boxes: [CGRect] = staff.heads.map(\.box) + staff.signs
        for head in staff.heads {
            for place in ledgerPlaces(head.place) {
                boxes.append(
                    CGRect(
                        x: head.box.minX - 0.4, y: CGFloat(place) / 2 - 0.08,
                        width: head.box.width + 0.8, height: 0.16))
            }
        }
        boxes += rhythm.stems.map(\.frame)
        boxes += (rhythm.flags + rhythm.rests + rhythm.dots).map(\.frame)
        boxes += rhythm.restLines + rhythm.tuplets.map(\.frame)
        for tuplet in rhythm.tuplets { boxes += tuplet.bracket.map(StaffRhythm.bounds) }
        // Slanted beams and curves in slices, not as their whole outline.
        for beam in rhythm.beams {
            let width = beam.end.x - beam.start.x
            let count = max(1, Int(width / 0.3))
            for index in 0..<count {
                func edge(_ step: Int) -> CGFloat {
                    beam.start.y + (beam.end.y - beam.start.y) * CGFloat(step) / CGFloat(count)
                }
                let ys = [edge(index), edge(index + 1)].flatMap { [$0, $0 + beam.depth] }
                let (low, high) = (ys.min() ?? 0, ys.max() ?? 0)
                boxes.append(
                    CGRect(
                        x: beam.start.x + width * CGFloat(index) / CGFloat(count), y: low,
                        width: width / CGFloat(count), height: high - low))
            }
        }
        for tie in rhythm.ties {
            let inset = (tie.end.x - tie.start.x) * StaffRhythm.Tie.shoulder
            let height = tie.bend * 4 / 3
            boxes += slices([
                tie.start, CGPoint(x: tie.start.x + inset, y: tie.start.y + height),
                CGPoint(x: tie.end.x - inset, y: tie.end.y + height), tie.end,
            ])
        }
        return boxes
    }

    /// The short lines a head off the staff needs.
    private static func ledgerPlaces(_ place: Int) -> [Int] {
        place < 0
            ? Array(stride(from: -2, through: place, by: -2))
            : Array(stride(from: 10, through: place, by: 2))
    }

    /// A point of a straight line (two points) or a curve (four).
    private static func point(_ points: [CGPoint], _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        guard points.count == 4 else {
            return CGPoint(
                x: points[0].x * u + points[1].x * t, y: points[0].y * u + points[1].y * t)
        }
        let shares: [CGFloat] = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
        var sum = CGPoint.zero
        for (point, share) in zip(points, shares) {
            sum.x += point.x * share
            sum.y += point.y * share
        }
        return sum
    }

    /// Small boxes along a line or curve.
    private static func slices(_ points: [CGPoint]) -> [CGRect] {
        let length = (points.last?.x ?? 0) - (points.first?.x ?? 0)
        let count = max(12, Int(abs(length) / 0.2))
        return (0...count).map {
            let point = point(points, CGFloat($0) / CGFloat(count))
            return CGRect(x: point.x - 0.08, y: point.y - 0.1, width: 0.16, height: 0.2)
        }
    }

    /// Moves a box up or down until it touches nothing.
    private func clear(_ box: CGRect, up: Bool, gap: CGFloat = 0.15) -> CGRect {
        let column = taken.filter { $0.minX < box.maxX + gap && $0.maxX > box.minX - gap }
        var box = box
        for _ in 0..<80 {
            let wide = box.insetBy(dx: -gap, dy: -gap)
            guard column.contains(where: { $0.intersects(wide) }) else { break }
            box.origin.y += up ? 0.2 : -0.2
        }
        return box
    }

    /// The left edge of what a moment has so far, and the right edge of a head with its dot.
    private func leftEdge(bar: Int, tick: Int) -> CGFloat {
        let voices = (0...1).map { Beat(bar: bar, tick: tick, voice: $0) }
        var edges = voices.flatMap { staff.headsByBeat[$0] ?? [] }.map { head in
            head.box.minX - (Self.ledgerPlaces(head.place).isEmpty ? 0 : 0.4)
        }
        if let place = staff.bars.first(where: { $0.index == bar }), let x = place.xs[tick] {
            edges += place.staff.signs.filter { $0.tick == tick }.map { x + $0.x }
        }
        edges += marks.fingers.filter { !$0.isPicking && voices.contains($0.beat) }
            .map(\.frame.minX)
        edges += marks.graces.filter { voices.contains($0.beat) }.map {
            $0.sign == nil ? $0.frame.minX : $0.signFrame.minX
        }
        return edges.min() ?? 0
    }

    private func rightEdge(_ head: Head) -> CGFloat {
        let edge = head.box.maxX + (Self.ledgerPlaces(head.place).isEmpty ? 0 : 0.4)
        return rhythm.dots.filter { $0.beat == head.beat }.map(\.frame.maxX).reduce(edge, max)
    }

    /// Above for voice 1 and below for voice 2; a voice alone, on the side without its stem.
    private func isAbove(_ beat: Beat) -> Bool {
        guard let bar = staff.bars.first(where: { $0.index == beat.bar }) else { return true }
        if bar.hasTwoVoices { return beat.voice == 0 }
        return bar.staff.events.first { $0.tick == beat.tick && $0.voice == beat.voice }?.stemUp
            == false
    }

    // MARK: Fingering

    private func groups(_ notes: [Placed], by key: (Placed) -> Beat) -> [[Placed]] {
        Dictionary(grouping: notes, by: key).sorted {
            ($0.key.bar, $0.key.tick, $0.key.voice) < ($1.key.bar, $1.key.tick, $1.key.voice)
        }.map(\.value)
    }

    /// Fretting-hand numbers, level with their heads and left of everything at that moment.
    private mutating func addNumbers() {
        let numbered = notes.filter { $0.struck.note.staffFinger(.left) != nil }
        for group in groups(
            numbered, by: { Beat(bar: $0.bar, tick: $0.struck.tick, voice: 0) })
        {
            let edge = leftEdge(bar: group[0].bar, tick: group[0].struck.tick)
            let columns = LayoutBuilder.fingerColumns(group.map(\.head.place))
            for note in group {
                guard let text = note.struck.note.staffFinger(.left) else { continue }
                let size = fingerSize(text, false)
                let column = CGFloat(columns[note.head.place] ?? 0)
                let middle = edge - 0.45 - column * LayoutBuilder.fingerStep
                let frame = CGRect(
                    x: middle - size.width / 2, y: note.head.y - size.height / 2,
                    width: size.width, height: size.height)
                marks.fingers.append(
                    .init(
                        beat: note.head.beat, string: note.struck.string, text: text,
                        isPicking: false, frame: frame))
                taken.append(frame)
            }
        }
    }

    /// p i m a: above the notes, below them for the lower of two voices, in the strings' order.
    private mutating func addLetters() {
        let lettered = notes.filter { $0.struck.note.staffFinger(.right) != nil }
        for group in groups(lettered, by: \.head.beat) {
            let beat = group[0].head.beat
            let up = beat.voice == 0
            let sign: CGFloat = up ? 1 : -1
            let chord = staff.headsByBeat[beat] ?? []
            guard let head = chord.first else { continue }
            var edge = chord.map { sign * (up ? $0.box.maxY : $0.box.minY) }.max() ?? 0
            // Where the stem is on that side, past its end.
            if let stem = stems[beat], stem.isUp == up {
                edge = max(edge, sign * (up ? stem.frame.maxY : stem.frame.minY))
            }
            edge += 0.28
            for note in group.sorted(by: { sign * $0.head.y < sign * $1.head.y }) {
                guard let text = note.struck.note.staffFinger(.right) else { continue }
                let size = fingerSize(text, true)
                let box = CGRect(
                    x: head.box.midX - size.width / 2,
                    y: up ? edge : -edge - size.height, width: size.width, height: size.height)
                let frame = clear(box, up: up)
                marks.fingers.append(
                    .init(
                        beat: beat, string: note.struck.string, text: text, isPicking: true,
                        frame: frame))
                taken.append(frame)
                edge = sign * (up ? frame.maxY : frame.minY) + 0.28
            }
        }
    }

    // MARK: Slides

    private mutating func addSlide(
        _ kind: StaffTechniques.Slide.Kind, string: Int, from: Beat?, to: Beat?, start: CGPoint,
        end: CGPoint
    ) {
        marks.slides.append(
            .init(kind: kind, string: string, from: from, to: to, start: start, end: end))
        taken += Self.slices([start, end])
    }

    private mutating func addSlidesInAndOut() {
        for note in notes {
            let bits = note.struck.note.effects?.slide ?? 0
            guard bits & (LayoutBuilder.slideInBits | LayoutBuilder.slideOutBits) != 0 else {
                continue
            }
            let (beat, string, y) = (note.head.beat, note.struck.string, note.head.y)
            let reach = LayoutBuilder.slideReach
            let near = leftEdge(bar: note.bar, tick: note.struck.tick) - 0.25
            let far = rightEdge(note.head) + 0.25
            // Both ways at once are held apart, so they don't look like an accent.
            func gap(_ both: UInt8) -> CGFloat { bits & both == both ? 0.45 : 0.1 }
            for (bit, kind, side) in [
                (0x10, .intoFromBelow, -1), (0x20, .intoFromAbove, 1),
            ] as [(UInt8, StaffTechniques.Slide.Kind, CGFloat)] where bits & bit != 0 {
                let end = CGPoint(x: near, y: y + side * gap(LayoutBuilder.slideInBits))
                addSlide(
                    kind, string: string, from: nil, to: beat,
                    start: CGPoint(x: near - reach, y: end.y + side * 0.65), end: end)
            }
            for (bit, kind, side) in [(0x04, .outDown, -1), (0x08, .outUp, 1)]
                as [(UInt8, StaffTechniques.Slide.Kind, CGFloat)] where bits & bit != 0
            {
                let start = CGPoint(x: far, y: y + side * gap(LayoutBuilder.slideOutBits))
                addSlide(
                    kind, string: string, from: beat, to: nil, start: start,
                    end: CGPoint(x: far + reach, y: start.y + side * 0.65))
            }
        }
    }

    private func beat(_ key: LayoutBuilder.NoteKey, voice: Int) -> Beat {
        Beat(bar: key.bar, tick: key.tick, voice: voice)
    }

    private func head(_ key: LayoutBuilder.NoteKey, voice: Int) -> Head? {
        staff.headsByBeat[beat(key, voice: voice)]?.first { $0.string == key.string }
    }

    /// A line from head to head, rising or falling with the frets.
    private mutating func addSlides() {
        for link in links where link.kind == .slide {
            let from = head(link.from, voice: link.voice)
            let to = head(link.to, voice: link.voice)
            guard let y = (from ?? to)?.y else { continue }
            let way: CGFloat = link.toFret >= link.fromFret ? 1 : -1
            // Over a line break: to the end of this line, or from the start of it.
            var end = CGPoint(x: staff.right - 0.2, y: y + way)
            if let to {
                end = CGPoint(
                    x: leftEdge(bar: link.to.bar, tick: link.to.tick) - 0.25, y: to.y)
            }
            var start = CGPoint(x: max(left + 0.2, end.x - 2.2), y: y - way)
            if let from { start = CGPoint(x: rightEdge(from) + 0.25, y: from.y) }
            start.y += 0.25 * way
            end.y -= 0.25 * way
            if (end.y - start.y) * way < 0.6 {
                let middle = (start.y + end.y) / 2
                start.y = middle - 0.3 * way
                end.y = middle + 0.3 * way
            }
            let near = taken.filter { $0.maxX > start.x - 0.1 && $0.minX < end.x + 0.1 }
            let shifts: [CGFloat] = [0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 1, -1]
            let shift =
                shifts.first { shift in
                    let line = Self.slices([start, end]).map { $0.offsetBy(dx: 0, dy: shift) }
                    return !line.contains { box in near.contains { $0.intersects(box) } }
                } ?? 0
            start.y += shift
            end.y += shift
            addSlide(
                .between, string: link.from.string, from: from?.beat, to: to?.beat, start: start,
                end: end)
        }
    }

    // MARK: Grace notes

    private mutating func addGraces() {
        for bar in staff.bars {
            for grace in bar.staff.graces {
                let beat = Beat(bar: bar.index, tick: grace.tick, voice: grace.voice)
                guard
                    let head = staff.headsByBeat[beat]?.first(where: { $0.string == grace.string })
                else { continue }
                let edge = leftEdge(bar: bar.index, tick: grace.tick)
                let y = CGFloat(grace.place) / 2
                let x = edge - LayoutBuilder.graceGap(grace.join) - grace.glyph.box.width
                var mark = StaffTechniques.Grace(
                    beat: beat, string: grace.string, place: grace.place, glyph: grace.glyph,
                    frame: grace.glyph.box.offsetBy(dx: x, dy: y))
                if let sign = grace.sign {
                    let scale = LayoutBuilder.graceSignScale
                    let box = sign.box
                    mark.sign = sign
                    mark.signFrame = CGRect(
                        x: x - box.width * scale - 0.15, y: y + box.minY * scale,
                        width: box.width * scale, height: box.height * scale)
                    taken.append(mark.signFrame)
                }
                mark.ledgerLines = Self.ledgerPlaces(grace.place).map {
                    CGRect(x: x - 0.2, y: CGFloat($0) / 2 - 0.07, width: 1.2, height: 0.14)
                }
                switch grace.join {
                case .hammer:
                    // Under both heads, ending short of the note's stem.
                    let start = CGPoint(x: x + 0.4, y: y - 0.55)
                    let end = CGPoint(x: head.box.minX - 0.15, y: head.y - 0.4)
                    let low = min(start.y, end.y) - 0.7
                    mark.join = [
                        start, CGPoint(x: start.x + 0.4, y: low),
                        CGPoint(x: end.x - 0.3, y: low), end,
                    ]
                case .slide:
                    let way: CGFloat = grace.rises ? 1 : -1
                    mark.join = [
                        CGPoint(x: x + 1, y: y + 0.15 * way),
                        CGPoint(x: edge - 0.15, y: head.y - 0.15 * way),
                    ]
                default: break
                }
                if !mark.join.isEmpty { taken += Self.slices(mark.join) }
                marks.graces.append(mark)
                taken += [mark.frame] + mark.ledgerLines
            }
        }
    }

    // MARK: Accents and staccato

    private mutating func addArticulations(staccato: Bool) {
        var done: Set<Beat> = []
        for placed in notes {
            let note = placed.struck.note
            let isWanted =
                staccato
                ? note.effects?.isStaccato == true : note.isAccent || note.isHeavyAccent
            let beat = placed.head.beat
            guard isWanted, done.insert(beat).inserted else { continue }
            let above = isAbove(beat)
            let chord = staff.headsByBeat[beat] ?? []
            guard let head = above ? chord.last : chord.first else { continue }
            let glyph: StaffGlyph =
                staccato
                ? .staccato(isAbove: above)
                : (note.isHeavyAccent ? .heavyAccent(isAbove: above) : .accent(isAbove: above))
            let size = glyph.box.size
            var box = CGRect(
                x: head.box.midX - size.width / 2,
                y: above ? head.box.maxY + 0.25 : head.box.minY - 0.25 - size.height,
                width: size.width, height: size.height)
            if staccato && box.midY > -0.2 && box.midY < 4.2 {
                // In a space, never on a line.
                let space = above ? box.midY.rounded(.up) : (box.midY - 0.5).rounded(.down)
                box.origin.y = space + 0.5 - size.height / 2
            }
            box = clear(box, up: above)
            marks.articulations.append(.init(beat: beat, glyph: glyph, frame: box))
            taken.append(box)
        }
    }

    // MARK: Slurs

    /// A run of hammer-ons and pull-offs on one string.
    private struct Run {
        var voice: Int
        var keys: [LayoutBuilder.NoteKey]
        var first: LayoutBuilder.NoteKey { keys[0] }
        var last: LayoutBuilder.NoteKey { keys[keys.count - 1] }
    }

    private func runs() -> [Run] {
        struct Place: Hashable {
            var voice: Int
            var key: LayoutBuilder.NoteKey
        }
        let hammers = links.filter { $0.kind == .hammer }
        let next = Dictionary(
            hammers.map { (Place(voice: $0.voice, key: $0.from), $0.to) },
            uniquingKeysWith: { one, _ in one })
        let targets = Set(hammers.map { Place(voice: $0.voice, key: $0.to) })
        return hammers.filter { !targets.contains(Place(voice: $0.voice, key: $0.from)) }.map {
            var keys = [$0.from]
            while let key = next[Place(voice: $0.voice, key: keys[keys.count - 1])] {
                keys.append(key)
            }
            return Run(voice: $0.voice, keys: keys)
        }
    }

    /// One slur over each run; runs that start and end together share one.
    private mutating func addSlurs() {
        let groups = Dictionary(grouping: runs()) {
            [$0.voice, $0.first.bar, $0.first.tick, $0.last.bar, $0.last.tick]
        }.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.value)
        let here = Set(staff.bars.map(\.index))
        for group in groups {
            let run = group[0]
            let from = here.contains(run.first.bar) ? beat(run.first, voice: run.voice) : nil
            let to = here.contains(run.last.bar) ? beat(run.last, voice: run.voice) : nil
            guard let near = from ?? to else { continue }
            let onLine = run.keys.filter { here.contains($0.bar) }
            let hasTwoVoices = staff.bars.first { $0.index == near.bar }?.hasTwoVoices ?? false
            // Beside the heads when it can be: a lone voice's slur is on the stems' side only
            // when every stem would otherwise be crossed.
            let above =
                hasTwoVoices
                ? run.voice == 0
                : onLine.contains { isAbove(beat($0, voice: run.voice)) }
            let first = from.flatMap { slurEnd(group.map(\.first), $0, above: above) }
            let last = to.flatMap { slurEnd(group.map(\.last), $0, above: above) }
            guard let points = curve(from: first, to: last, above: above) else { continue }
            marks.slurs.append(.init(from: from, to: to, isAbove: above, points: points))
            taken += Self.slices(points)
        }
    }

    /// Over the outer head, or past the end of a stem on that side.
    private func slurEnd(
        _ keys: [LayoutBuilder.NoteKey], _ beat: Beat, above: Bool
    ) -> CGPoint? {
        let sign: CGFloat = above ? 1 : -1
        let heads = keys.compactMap { head($0, voice: beat.voice) }
        guard let head = heads.max(by: { sign * $0.y < sign * $1.y }) else { return nil }
        if let stem = stems[beat], stem.isUp == above {
            return CGPoint(
                x: stem.frame.midX,
                y: (above ? stem.frame.maxY : stem.frame.minY) + sign * 0.45)
        }
        return CGPoint(x: head.box.midX, y: head.y + sign * 0.75)
    }

    /// The flattest curve near its notes that touches nothing, else the one that touches least.
    private func curve(from: CGPoint?, to: CGPoint?, above: Bool) -> [CGPoint]? {
        guard let near = from ?? to else { return nil }
        let start = from ?? CGPoint(x: max(left - 0.3, near.x - 4), y: near.y)
        let end = to ?? CGPoint(x: staff.right - 0.15, y: near.y)
        let sign: CGFloat = above ? 1 : -1
        let width = end.x - start.x
        let obstacles = taken.filter { $0.maxX > start.x - 0.2 && $0.minX < end.x + 0.2 }
            .map { $0.insetBy(dx: -0.1, dy: -0.12) }
        let lifts: [CGFloat] = [0, 0.3, 0.7, 1.2, 2, 3]
        let rises: [CGFloat] = [0.9, 1.2, 1.6, 2.1, 2.8, 3.6, 4.6]
        var choices: [(lift: CGFloat, rise: CGFloat, cost: CGFloat)] = []
        for lift in lifts {
            for rise in rises { choices.append((lift, rise, lift * 3 + rise)) }
        }
        choices.sort { $0.cost < $1.cost }
        var best: (points: [CGPoint], hits: Int)?
        for choice in choices {
            func point(_ share: CGFloat, _ height: CGFloat) -> CGPoint {
                CGPoint(
                    x: start.x + width * share,
                    y: start.y + (end.y - start.y) * share + sign * (choice.lift + height))
            }
            let shoulder = StaffRhythm.Tie.shoulder
            let points = [
                point(0, 0), point(shoulder, choice.rise), point(1 - shoulder, choice.rise),
                point(1, 0),
            ]
            let hits = (1..<40).filter { step in
                let place = Self.point(points, CGFloat(step) / 40)
                return obstacles.contains { $0.contains(place) }
            }.count
            if hits < best?.hits ?? .max { best = (points, hits) }
            if hits == 0 { break }
        }
        return best?.points
    }
}

extension StaffTechniques {
    /// Everything the techniques cover; null when there are none.
    var bounds: CGRect {
        var frames: [CGRect] = articulations.map(\.frame) + fingers.map(\.frame)
        frames += slides.map { StaffRhythm.bounds([$0.start, $0.end]) }
        for slur in slurs {
            // The curve itself reaches three quarters of the way to the points that pull it.
            let (start, end) = (slur.points[0], slur.points[3])
            let base: CGFloat = slur.isAbove ? max(start.y, end.y) : min(start.y, end.y)
            var points = [start, end]
            for pull in slur.points[1...2] {
                points.append(CGPoint(x: pull.x, y: pull.y * 0.75 + base * 0.25))
            }
            frames.append(StaffRhythm.bounds(points))
        }
        for grace in graces {
            frames.append(grace.frame)
            frames += grace.ledgerLines
            if grace.sign != nil { frames.append(grace.signFrame) }
            if !grace.join.isEmpty { frames.append(StaffRhythm.bounds(grace.join)) }
        }
        return frames.reduce(.null) { $0.union($1) }
    }

    /// From staff spaces above the bottom line to points on the page.
    func placed(space: CGFloat, bottomLine: CGFloat) -> StaffTechniques {
        func point(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * space, y: bottomLine - point.y * space)
        }
        func frame(_ frame: CGRect) -> CGRect {
            CGRect(
                x: frame.minX * space, y: bottomLine - frame.maxY * space,
                width: frame.width * space, height: frame.height * space)
        }
        var result = self
        for index in slurs.indices { result.slurs[index].points = slurs[index].points.map(point) }
        for index in slides.indices {
            result.slides[index].start = point(slides[index].start)
            result.slides[index].end = point(slides[index].end)
        }
        for index in graces.indices {
            let grace = graces[index]
            result.graces[index].frame = frame(grace.frame)
            if grace.sign != nil { result.graces[index].signFrame = frame(grace.signFrame) }
            result.graces[index].ledgerLines = grace.ledgerLines.map(frame)
            result.graces[index].join = grace.join.map(point)
        }
        for index in articulations.indices {
            result.articulations[index].frame = frame(articulations[index].frame)
        }
        for index in fingers.indices { result.fingers[index].frame = frame(fingers[index].frame) }
        return result
    }
}
