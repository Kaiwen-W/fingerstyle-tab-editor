import CoreGraphics
import CoreText
import TabKit

/// The staff above the tab (S6.1). Sizes here are in staff spaces unless they say otherwise. Staff
/// and tab share their spacing: every gap is the larger of what the two need, and a note's head
/// and its number are centred on the same x.
extension LayoutBuilder {
    /// Clear room between the marks of two moments, and in front of a line's first note.
    private static let staffGap: CGFloat = 0.5
    /// From the left edge to the clef, from the clef to the key signature, and after that.
    private static let clefLead: CGFloat = 0.4
    private static let keyGap: CGFloat = 0.4
    private static let headerTail: CGFloat = 0.5
    /// From one sign of a key signature to the next.
    private static let keyStep: CGFloat = 1
    /// How far a short line reaches past its head, and how thick it is.
    private static let ledgerReach: CGFloat = 0.4
    private static let ledgerThickness: CGFloat = 0.16
    /// Reminder signs are this much smaller.
    static let reminderScale: CGFloat = 0.8
    static let bracketGap: CGFloat = 0.06

    /// One bar's notes on the staff, measured from each moment's x.
    struct StaffBar {
        struct Head {
            var tick: Int
            var voice: Int
            var string: Int
            var place: Int
            var glyph: StaffGlyph
            /// Its middle, right of the moment: 0 unless it stands beside another head.
            var x: CGFloat = 0
            var left: CGFloat { x - glyph.box.width / 2 }
            var right: CGFloat { x + glyph.box.width / 2 }
            var hasLedgerLines: Bool { place <= -2 || place >= 10 }
        }

        struct Sign {
            var tick: Int
            var place: Int
            var glyph: StaffGlyph
            var isReminder: Bool
            /// Its left edge.
            var x: CGFloat = 0
            var box: CGRect {
                isReminder ? LayoutBuilder.reminderBox(glyph) : glyph.box
            }
        }

        var heads: [Head] = []
        var signs: [Sign] = []
        var events: [StaffEvent] = []
        /// Its struck notes with their techniques, and its grace notes.
        var struck: [PlayedNote] = []
        var graces: [StaffGrace] = []
        /// What the staff needs either side of each moment.
        var needs: [Int: (left: CGFloat, right: CGFloat)] = [:]
    }

    /// A reminder sign with its brackets.
    static func reminderBox(_ glyph: StaffGlyph) -> CGRect {
        let bracket = StaffGlyph.openBracket.box
        let sign = glyph.box
        let bottom = min(sign.minY, bracket.minY)
        return CGRect(
            x: 0, y: bottom * reminderScale,
            width: (2 * bracket.width + sign.width + 2 * bracketGap) * reminderScale,
            height: (max(sign.maxY, bracket.maxY) - bottom) * reminderScale)
    }

    // MARK: Measuring

    func staffBar(_ beats: [StaffNotes.Beat], events: [StaffEvent]) -> StaffBar {
        var bar = StaffBar()
        bar.events = events
        for tick in Set(beats.map(\.tick)).sorted() {
            let together = beats.filter { $0.tick == tick }
            let groups = together.map { beat in
                heads(
                    of: beat,
                    stemUp: events.first { $0.tick == tick && $0.voice == beat.voice }?.stemUp
                        ?? true)
            }
            let heads = Self.apart(groups)
            let signs = Self.placed(
                together.flatMap(\.notes).compactMap { note in
                    note.sign.map {
                        StaffBar.Sign(
                            tick: tick, place: note.pitch.place,
                            glyph: StaffGlyph(alteration: $0.alteration),
                            isReminder: $0.isReminder)
                    }
                }, leftOf: heads)
            let reach = heads.map { $0.hasLedgerLines ? Self.ledgerReach : 0 }
            let left = zip(heads, reach).map { $1 - $0.left } + signs.map { -$0.x }
            let right = zip(heads, reach).map { $1 + $0.right }
            bar.needs[tick] = (left.max() ?? 0, right.max() ?? 0)
            bar.heads += heads
            bar.signs += signs
        }
        Self.addRhythmRoom(to: &bar)
        return bar
    }

    /// A cross for a dead note, a diamond for a harmonic; hollow from a minim on.
    private static func headGlyph(_ note: StaffNotes.Note, duration: Int8) -> StaffGlyph {
        if note.isDead { return .deadHead }
        switch duration {
        case ...(-2): return note.isHarmonic ? .wholeDiamond : .wholeHead
        case -1: return note.isHarmonic ? .halfDiamond : .halfHead
        default: return note.isHarmonic ? .blackDiamond : .blackHead
        }
    }

    /// A chord's heads, lowest first. Two on neighbouring places stand either side of the stem:
    /// the upper one on its right.
    private func heads(of beat: StaffNotes.Beat, stemUp: Bool) -> [StaffBar.Head] {
        var heads = beat.notes.map { note in
            StaffBar.Head(
                tick: beat.tick, voice: beat.voice, string: note.string, place: note.pitch.place,
                glyph: Self.headGlyph(note, duration: beat.duration))
        }
        let order = stemUp ? Array(heads.indices) : heads.indices.reversed()
        var isBeside = false
        for (one, next) in zip(order, order.dropFirst()) {
            isBeside = !isBeside && abs(heads[one].place - heads[next].place) <= 1
            if isBeside {
                heads[next].x = (stemUp ? 1 : -1) * (heads[next].glyph.box.width - 0.12)
            }
        }
        return heads
    }

    /// Both voices' heads at one moment, moved apart where they would cover each other: the lower
    /// voice goes right when it is a step below, the upper voice when it crosses under. The same
    /// note with the same head is shared.
    private static func apart(_ groups: [[StaffBar.Head]]) -> [StaffBar.Head] {
        guard var upper = groups.first(where: { $0.first?.voice == 0 }),
            var lower = groups.first(where: { $0.first?.voice == 1 }),
            let low = upper.first, let high = lower.last
        else { return groups.joined().map { $0 } }
        let distance = low.place - high.place
        if distance == 1 || (distance == 0 && low.glyph != high.glyph) {
            let shift = (upper.map(\.right).max() ?? 0) - (lower.map(\.left).min() ?? 0) + 0.1
            for index in lower.indices { lower[index].x += shift }
        } else if distance < 0 {
            let shift = (lower.map(\.right).max() ?? 0) - (upper.map(\.left).min() ?? 0) + 0.1
            for index in upper.indices { upper[index].x += shift }
        }
        return upper + lower
    }

    /// Signs left of the heads, from the top down; one that would cover another goes further left.
    private static func placed(
        _ signs: [StaffBar.Sign], leftOf heads: [StaffBar.Head]
    ) -> [StaffBar.Sign] {
        let edge = heads.map { $0.left - ($0.hasLedgerLines ? ledgerReach : 0) }.min() ?? 0
        var done: [(sign: StaffBar.Sign, box: CGRect)] = []
        for var sign in signs.sorted(by: { $0.place > $1.place }) {
            var box = sign.box.offsetBy(dx: 0, dy: CGFloat(sign.place) / 2)
            box.origin.x = edge - 0.2 - box.width
            while let hit = done.first(where: { $0.box.intersects(box) }) {
                box.origin.x = hit.box.minX - 0.15 - box.width
            }
            sign.x = box.minX
            done.append((sign, box))
        }
        return done.map(\.sign)
    }

    /// Widens a bar's gaps to what the staff needs.
    func share(_ spacing: inout BarSpacing, with bar: StaffBar, ticks: [Int]) {
        guard let first = ticks.first else { return }
        let space = style.staffSpace
        spacing.lead = max(
            spacing.lead, ((bar.needs[first]?.left ?? 0) + Self.staffGap) * space)
        for (index, tick) in ticks.enumerated() {
            let right = bar.needs[tick]?.right ?? 0
            let left = index + 1 < ticks.count ? bar.needs[ticks[index + 1]]?.left ?? 0 : 0
            let needed = (left + right + Self.staffGap) * space
            spacing.gaps[index].minimum = max(spacing.gaps[index].minimum, needed)
            spacing.gaps[index].natural = max(spacing.gaps[index].natural, needed)
        }
    }

    // MARK: Clef and key

    /// Room for the clef and the key signature at the start of a line, in points.
    func staffHeader(_ key: StaffKey) -> CGFloat {
        let signs = CGFloat(abs(key.sharps)) * Self.keyStep
        return
            (Self.clefLead + StaffGlyph.clef.box.width + (signs > 0 ? Self.keyGap + signs : 0)
            + Self.headerTail) * style.staffSpace
    }

    /// The signs that take one key to another: the new key's, or naturals back to no signs.
    private static func keySigns(
        _ key: StaffKey, after before: StaffKey?
    ) -> [(place: Int, glyph: StaffGlyph)] {
        guard key.sharps != before?.sharps else { return [] }
        if key.sharps == 0 { return (before?.places ?? []).map { ($0, .natural) } }
        return key.places.map { ($0, key.sharps > 0 ? .sharp : .flat) }
    }

    /// Room for a key change in front of a bar, in points.
    func keyChangeRoom(bar: Int) -> CGFloat {
        guard let notation, bar > 0, notation.keys.indices.contains(bar) else { return 0 }
        let signs = Self.keySigns(notation.keys[bar], after: notation.keys[bar - 1])
        guard !signs.isEmpty else { return 0 }
        return (CGFloat(signs.count) * Self.keyStep + Self.keyGap) * style.staffSpace
    }

    // MARK: Placing

    /// Room above and below the staff's bottom line, in points.
    func staffRoom(_ bars: [MeasuredBar], marks: CGRect) -> (above: CGFloat, below: CGFloat) {
        let clef = StaffGlyph.clef.box.offsetBy(dx: 0, dy: 1)
        var (top, bottom) = (clef.maxY, clef.minY)
        for bar in bars.compactMap(\.staff) {
            let boxes =
                bar.heads.map { ($0.place, $0.glyph.box) } + bar.signs.map { ($0.place, $0.box) }
            for (place, box) in boxes {
                top = max(top, CGFloat(place) / 2 + box.maxY)
                bottom = min(bottom, CGFloat(place) / 2 + box.minY)
            }
        }
        if !marks.isNull {
            top = max(top, marks.maxY)
            bottom = min(bottom, marks.minY)
        }
        return ((top + 0.6) * style.staffSpace, (1 - bottom) * style.staffSpace)
    }

    func placeStaff(
        _ bars: [PlacedBar], plans: [BarPlan], line: TabLayout.Line, top: CGFloat,
        room: (above: CGFloat, below: CGFloat), rhythm: StaffRhythm,
        techniques: StaffTechniques
    ) -> TabLayout.Staff? {
        guard let notation, let first = bars.first?.measured.index,
            notation.keys.indices.contains(first)
        else { return nil }
        let space = style.staffSpace
        let bottomLine = top + room.above
        /// A box in staff spaces, on a line or space, with its left edge at `x`.
        func frame(_ box: CGRect, place: Int, x: CGFloat) -> CGRect {
            CGRect(
                x: x, y: bottomLine - (CGFloat(place) / 2 + box.maxY) * space,
                width: box.width * space, height: box.height * space)
        }
        func keySigns(_ signs: [(place: Int, glyph: StaffGlyph)], from x: CGFloat)
            -> [TabLayout.Staff.Sign]
        {
            signs.enumerated().map { index, sign in
                .init(
                    place: sign.place, glyph: sign.glyph,
                    frame: frame(
                        sign.glyph.box, place: sign.place,
                        x: x + CGFloat(index) * Self.keyStep * space))
            }
        }

        var staff = TabLayout.Staff(
            frame: CGRect(
                x: line.staffLeft, y: top, width: line.staffRight - line.staffLeft,
                height: room.above + room.below))
        staff.lineYs = (0..<5).map { bottomLine - CGFloat(4 - $0) * space }
        staff.rhythm = rhythm.placed(space: space, bottomLine: bottomLine)
        staff.techniques = techniques.placed(space: space, bottomLine: bottomLine)
        staff.clef = frame(
            StaffGlyph.clef.box, place: 2, x: line.staffLeft + Self.clefLead * space)
        staff.keySigns = keySigns(
            Self.keySigns(notation.keys[first], after: StaffKey(sharps: 0)),
            from: staff.clef.maxX + Self.keyGap * space)

        for (bar, plan) in zip(bars, plans) {
            let index = bar.measured.index
            if plan.keyRoom > 0 {
                staff.keySigns += keySigns(
                    Self.keySigns(notation.keys[index], after: notation.keys[index - 1]),
                    from: bar.left + (plan.repeatOpen ? style.repeatSignRoom : 0)
                        + Self.keyGap * space)
            }
            guard let measured = bar.measured.staff else { continue }
            for head in measured.heads {
                guard let x = bar.x(atTick: head.tick) else { continue }
                let frame = frame(head.glyph.box, place: head.place, x: x + head.left * space)
                staff.heads.append(
                    .init(
                        bar: index, tick: head.tick, voice: head.voice, string: head.string,
                        place: head.place, glyph: head.glyph, frame: frame))
                staff.ledgerLines += ledgerLines(head, frame: frame, bottomLine: bottomLine)
                    .filter { !staff.ledgerLines.contains($0) }
            }
            for sign in measured.signs {
                guard let x = bar.x(atTick: sign.tick) else { continue }
                staff.signs.append(
                    .init(
                        place: sign.place, glyph: sign.glyph, isReminder: sign.isReminder,
                        frame: frame(sign.box, place: sign.place, x: x + sign.x * space)))
            }
        }
        staff.heads.sort {
            ($0.bar, $0.tick, $0.voice, $0.place) < ($1.bar, $1.tick, $1.voice, $1.place)
        }
        staff.timeSignatures = line.marks.timeSignatures.map {
            staffTimeSignature($0, lineYs: staff.lineYs)
        }
        // The two spaces either side of the middle line; the tab has two dots per repeat sign.
        for x in Set(line.marks.repeatDots.map(\.x)).sorted() {
            staff.repeatDots += [3, 5].map {
                CGPoint(x: x, y: bottomLine - CGFloat($0) * space / 2)
            }
        }
        return staff
    }

    /// The short lines a head beyond the staff needs, out to its own place.
    private func ledgerLines(
        _ head: StaffBar.Head, frame: CGRect, bottomLine: CGFloat
    ) -> [CGRect] {
        let places =
            head.place < 0
            ? Array(stride(from: -2, through: head.place, by: -2))
            : Array(stride(from: 10, through: head.place, by: 2))
        let space = style.staffSpace
        return places.map { place in
            CGRect(
                x: frame.minX - Self.ledgerReach * space,
                y: bottomLine - (CGFloat(place) + Self.ledgerThickness) * space / 2,
                width: frame.width + 2 * Self.ledgerReach * space,
                height: Self.ledgerThickness * space)
        }
    }

    /// The tab's time signature again, each number filling half the staff.
    private func staffTimeSignature(
        _ mark: Marks.TimeSignature, lineYs: [CGFloat]
    ) -> Marks.TimeSignature {
        let font = fonts.symbols(size: 4 * style.staffSpace)
        let frame = { (number: Int, line: Int) -> CGRect in
            let text = TabFonts.line(Self.timeSignatureDigits(number), font: font, color: nil)
            let size = CTLineGetBoundsWithOptions(text, .useGlyphPathBounds)
            return CGRect(
                x: mark.upper.midX - size.width / 2, y: lineYs[line] - size.height / 2,
                width: size.width, height: size.height)
        }
        return .init(
            bar: mark.bar, numerator: mark.numerator, denominator: mark.denominator,
            upper: frame(mark.numerator, 1), lower: frame(mark.denominator, 3))
    }
}
