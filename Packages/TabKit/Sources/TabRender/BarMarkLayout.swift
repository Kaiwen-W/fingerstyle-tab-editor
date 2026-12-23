import CoreGraphics
import CoreText
import Foundation
import TabKit

/// Bar-level marks (S2.5, option A): what each bar shows, the room it needs, and where the marks
/// go on a line. Rows above the bar numbers, top to bottom: tuning and capo (first line only),
/// marks (tempo, Segno/Coda, triplet feel, key changes; Fine and D.S. at the bar's end), endings.
extension LayoutBuilder {
    typealias Marks = TabLayout.Marks

    /// What one bar shows, worked out before the bars are spaced.
    struct BarPlan {
        var timeSignature: TimeSignature?
        var repeatOpen = false
        /// Room for a key change on the staff, before any time signature.
        var keyRoom: CGFloat = 0
        /// How often the passage is played, when the bar closes a repeat.
        var repeatClose: Int?
        /// Alternate endings as a bitmask (1 = 1st ending, 2 = 2nd, 5 = 1st and 3rd…).
        var endings: UInt8 = 0
        /// At the bar's end; the song's last bar gets a final bar instead.
        var doubleBar = false
        var isLast = false
        var startSigns: [Marks.Symbol.Kind] = []
        var endDirections: [String] = []
        var key: String?
        var swing: Marks.Symbol.Kind?
        var tempos: [Tempo] = []
        /// Room for the marks: before the first column, after the last, and in all.
        var lead: CGFloat = 0
        var tail: CGFloat = 0
        var width: CGFloat = 0

        var hasMarksRow: Bool {
            !tempos.isEmpty || !startSigns.isEmpty || !endDirections.isEmpty || key != nil
                || swing != nil
        }
    }

    struct Tempo {
        var tick: Int
        /// The song's tempo name ("Relaxed", bold) or a change's word ("rit.", italics).
        var name: String
        var bpm: Int
        var isSongTempo: Bool
    }

    /// One thing in the marks row, with the room after it.
    private enum RowItem {
        case text(Marks.Text.Kind, String, CTFont)
        case symbol(Marks.Symbol.Kind)
    }

    /// The 19 directions in file order: signs drawn at the start of their bar, words at its end.
    private enum Direction {
        case sign(Marks.Symbol.Kind)
        case words(String)
    }

    private static let directions: [Direction] = [
        .sign(.coda), .sign(.doubleCoda), .sign(.segno), .sign(.segnoSegno), .words("Fine"),
        .words("D.C."), .words("D.C. al Coda"), .words("D.C. al Double Coda"),
        .words("D.C. al Fine"), .words("D.S."), .words("D.S. al Coda"),
        .words("D.S. al Double Coda"), .words("D.S. al Fine"), .words("D.S.S."),
        .words("D.S.S. al Coda"), .words("D.S.S. al Double Coda"), .words("D.S.S. al Fine"),
        .words("To Coda"), .words("To Double Coda"),
    ]

    private static let circledNumbers = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨"]
    /// E4 B3 G3 D3 A2 E2, highest string first (as `Track.tuning`).
    private static let standardTuning: [Int32] = [64, 59, 55, 50, 45, 40]

    // MARK: Planning

    func barPlans(count: Int) -> [BarPlan] {
        let headers = song.measureHeaders
        let changes = tempoChanges(count: count)
        return (0..<count).map { index in
            let header = headers[index]
            var plan = BarPlan()
            let signature = song.timeSignature(ofBar: index)
            if index == 0 || signature != song.timeSignature(ofBar: index - 1) {
                plan.timeSignature = signature
            }
            plan.repeatOpen = header.isRepeatOpen
            plan.repeatClose = header.repeatClose.map(Int.init)
            plan.endings = header.repeatAlternative ?? 0
            plan.isLast = index == count - 1
            plan.doubleBar = header.hasDoubleBar && !plan.isLast
            for (direction, target) in zip(Self.directions, song.header.directions)
            where Int(target) == index + 1 {
                switch direction {
                case .sign(let kind): plan.startSigns.append(kind)
                case .words(let words): plan.endDirections.append(words)
                }
            }
            if index > 0, let change = header.keyChange {
                let before = keyInEffect(before: index)
                if change.root != before.root || change.type != before.type {
                    plan.key =
                        "Key: "
                        + SongOverview.keyName(sharps: Int(change.root), minor: change.type == 1)
                }
            }
            let feelBefore = index > 0 ? headers[index - 1].tripletFeel : 0
            if header.tripletFeel != feelBefore {
                plan.swing =
                    switch header.tripletFeel {
                    case 0: .straight
                    case 2: .swingSixteenths
                    default: .swingEighths
                    }
            }
            plan.tempos = changes[index] ?? []
            if index == 0, !song.header.hideTempo, !plan.tempos.contains(where: { $0.tick == 0 }) {
                let name = song.header.tempoName.trimmingCharacters(in: .whitespaces)
                plan.tempos.insert(
                    Tempo(tick: 0, name: name, bpm: Int(song.header.tempo), isSongTempo: true),
                    at: 0)
            }
            reserveRoom(&plan, bar: index)
            return plan
        }
    }

    private func keyInEffect(before index: Int) -> (root: Int8, type: Int8) {
        if let key = song.measureHeaders.prefix(index).last(where: { $0.keyChange != nil })?
            .keyChange
        {
            return (key.root, key.type)
        }
        return (song.header.key, 0)
    }

    /// Tempo changes stored in any track's beats (mix table), by bar, unless marked hidden.
    private func tempoChanges(count: Int) -> [Int: [Tempo]] {
        var result: [Int: [Tempo]] = [:]
        for track in song.tracks {
            for (index, measure) in track.measures.prefix(count).enumerated() {
                for voice in measure.voices {
                    var tick = 0
                    for beat in voice.beats where beat.status != 0 {
                        if let mix = beat.mixTableChange, mix.tempo >= 0, !mix.hideTempo,
                            !(result[index] ?? []).contains(where: { $0.tick == tick })
                        {
                            result[index, default: []].append(
                                Tempo(
                                    tick: tick,
                                    name: mix.tempoName.trimmingCharacters(in: .whitespaces),
                                    bpm: Int(mix.tempo), isSongTempo: false))
                        }
                        tick += beat.ticks
                    }
                }
            }
        }
        return result.mapValues { $0.sorted { $0.tick < $1.tick } }
    }

    private func reserveRoom(_ plan: inout BarPlan, bar index: Int) {
        if plan.repeatOpen { plan.lead += style.repeatSignRoom }
        plan.keyRoom = keyChangeRoom(bar: index)
        plan.lead += plan.keyRoom
        if let signature = plan.timeSignature {
            plan.lead += timeSignatureRoom(signature)
        }
        if plan.repeatClose != nil {
            plan.tail += style.repeatSignRoom
        } else if plan.isLast {
            plan.tail += 6
        }
        if plan.doubleBar { plan.tail += 4 }
        let items = rowItems(plan)
        let left = items.left.reduce(0) { $0 + width(of: $1.items) }
        let right = width(of: items.right)
        plan.width = items.left.isEmpty && items.right.isEmpty ? 0 : 3 + left + right + 7
        if let count = repeatCountText(plan) {
            let number = TabFonts.width("\(index + 1)", font: fonts.label)
            plan.width = max(
                plan.width, 3 + number + 8 + TabFonts.width(count, font: fonts.mark) + 4)
        }
        if plan.endings != 0 {
            let label = TabFonts.width(endingLabel(Int(plan.endings)), font: fonts.mark)
            plan.width = max(plan.width, 2 + 4 + label + 6)
        }
    }

    private func repeatCountText(_ plan: BarPlan) -> String? {
        guard let times = plan.repeatClose, times > 2 else { return nil }
        return "×\(times)"
    }

    /// The marks row's contents: groups from the bar's start (a tempo change starts at its beat,
    /// `tick`), and words back from its end.
    private func rowItems(_ plan: BarPlan) -> (
        left: [(items: [RowItem], tick: Int?)], right: [RowItem]
    ) {
        var left: [(items: [RowItem], tick: Int?)] = []
        func tempo(_ tempo: Tempo, nameKind: Marks.Text.Kind, font: CTFont) -> [RowItem] {
            (tempo.name.isEmpty ? [] : [.text(nameKind, tempo.name, font)])
                + [.symbol(.quarterNote), .text(.tempoValue, "= \(tempo.bpm)", fonts.markBold)]
        }
        for song in plan.tempos where song.isSongTempo {
            left.append((tempo(song, nameKind: .tempoName, font: fonts.markBold), nil))
        }
        var marks: [RowItem] = plan.startSigns.map { .symbol($0) }
        if let swing = plan.swing { marks.append(.symbol(swing)) }
        if let key = plan.key { marks.append(.text(.key, key, fonts.expression)) }
        if !marks.isEmpty { left.append((marks, nil)) }
        for change in plan.tempos where !change.isSongTempo {
            left.append((tempo(change, nameKind: .tempoWord, font: fonts.expression), change.tick))
        }
        let right = plan.endDirections.reversed().map {
            RowItem.text(.direction, $0, fonts.direction)
        }
        return (left, right)
    }

    private func width(of items: [RowItem]) -> CGFloat {
        items.reduce(0) { $0 + width(of: $1) + gap(after: $1) }
    }

    private func width(of item: RowItem) -> CGFloat {
        switch item {
        case .text(_, let text, let font): TabFonts.width(text, font: font)
        case .symbol(let kind): symbolSize(kind).width
        }
    }

    /// Room after an item: tight within a tempo ("Relaxed ♩ = 106"), wider between marks.
    private func gap(after item: RowItem) -> CGFloat {
        switch item {
        case .text(.tempoName, _, _), .text(.tempoWord, _, _): 4
        case .symbol(.quarterNote): 4
        default: 10
        }
    }

    // MARK: Symbols and time signatures

    /// Bravura sizes: SMuFL glyphs are drawn at these sizes in points.
    static let quarterNoteSize: CGFloat = 12
    static let segnoSize: CGFloat = 18
    static let codaSize: CGFloat = 12

    func symbolSize(_ kind: Marks.Symbol.Kind) -> CGSize {
        switch kind {
        case .quarterNote:
            return glyphBounds(0xECA5, size: Self.quarterNoteSize).size
        case .segno, .segnoSegno:
            let one = glyphBounds(0xE047, size: Self.segnoSize).size
            return kind == .segno ? one : CGSize(width: one.width * 2 + 2, height: one.height)
        case .coda, .doubleCoda:
            let one = glyphBounds(0xE048, size: Self.codaSize).size
            return kind == .coda ? one : CGSize(width: one.width * 2 + 2, height: one.height)
        case .swingEighths, .swingSixteenths, .straight:
            return CGSize(width: 38, height: 15)
        }
    }

    /// A Bravura glyph's outline, relative to its origin on the baseline (y up).
    private func glyphBounds(_ code: Int, size: CGFloat) -> CGRect {
        guard let scalar = Unicode.Scalar(code) else { return .zero }
        let line = TabFonts.line(
            String(Character(scalar)), font: fonts.symbols(size: size), color: nil)
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }

    /// Bravura's time-signature digits are two staff spaces (half the font size) tall.
    var timeSignatureFont: CTFont {
        fonts.symbols(
            size: CGFloat(max(stringCount - 1, 1)) * style.stringSpacing * style.timeSignatureScale)
    }

    /// A number in time-signature digits (U+E080…), as text.
    static func timeSignatureDigits(_ number: Int) -> String {
        String(
            String(number).compactMap { $0.wholeNumberValue }.compactMap {
                Unicode.Scalar(0xE080 + $0).map(Character.init)
            })
    }

    private func timeSignatureBounds(_ number: Int) -> CGRect {
        let line = TabFonts.line(
            Self.timeSignatureDigits(number), font: timeSignatureFont, color: nil)
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }

    private func timeSignatureRoom(_ signature: TimeSignature) -> CGFloat {
        max(
            timeSignatureBounds(Int(signature.numerator)).width,
            timeSignatureBounds(Int(signature.denominator)).width) + 8
    }

    // MARK: Endings

    /// Runs of consecutive plans with the same endings, as (first, last) positions.
    private func endingRuns(_ plans: [BarPlan]) -> [(Int, Int)] {
        var runs: [(Int, Int)] = []
        var position = 0
        while position < plans.count {
            let mask = plans[position].endings
            guard mask != 0 else {
                position += 1
                continue
            }
            var end = position
            while end + 1 < plans.count && plans[end + 1].endings == mask { end += 1 }
            runs.append((position, end))
            position = end + 1
        }
        return runs
    }

    private func endingLabel(_ mask: Int) -> String {
        (0..<8).filter { mask & (1 << $0) != 0 }.map { "\($0 + 1)." }.joined(separator: " ")
    }

    // MARK: Rows

    /// Heights of the rows above the bar numbers on a line.
    func markRows(_ plans: [BarPlan], isFirstLine: Bool) -> (
        start: CGFloat, marks: CGFloat, endings: CGFloat
    ) {
        (
            isFirstLine && !tuningTexts().isEmpty ? style.startRowHeight : 0,
            plans.contains(where: \.hasMarksRow) ? style.marksRowHeight : 0,
            plans.contains { $0.endings != 0 } ? style.endingsRowHeight : 0
        )
    }

    /// "⑥ = D" for each string tuned away from standard (lowest first), then "Capo 2".
    func tuningTexts() -> [String] {
        var texts: [String] = []
        let tuning = Array(track.tuning.prefix(stringCount))
        if tuning.count == Self.standardTuning.count {
            for string in stride(from: tuning.count, through: 1, by: -1)
            where tuning[string - 1] != Self.standardTuning[string - 1] {
                texts.append(
                    "\(Self.circledNumbers[string - 1]) = "
                        + SongOverview.noteName(Int(tuning[string - 1])))
            }
        }
        if track.capo > 0 { texts.append("Capo \(track.capo)") }
        return texts
    }

    // MARK: Placing

    /// The marks of one line, its bars already placed.
    func placeMarks(
        _ plans: [BarPlan], bars: [PlacedBar], placed: [TabLayout.Bar], top: CGFloat,
        rows: (start: CGFloat, marks: CGFloat, endings: CGFloat), stringYs: [CGFloat],
        isFirstLine: Bool, staffLeft: CGFloat
    ) -> Marks {
        var marks = Marks()
        let staffTop = stringYs.first ?? top
        let staffBottom = stringYs.last ?? top
        let staffHeight = staffBottom - staffTop
        let marksTop = top + rows.start
        let endingsTop = marksTop + rows.marks
        let labelTop = endingsTop + rows.endings
        let markCap = CTFontGetCapHeight(fonts.mark)

        // Tuning and capo, on the first line.
        if isFirstLine && rows.start > 0 {
            var x = staffLeft
            let baseline = top + style.startRowHeight - 5
            for text in tuningTexts() {
                let width = TabFonts.width(text, font: fonts.mark)
                marks.texts.append(
                    .init(
                        kind: .tuning, bar: placed.first?.index ?? 0, text: text,
                        frame: CGRect(x: x, y: baseline - markCap, width: width, height: markCap)))
                x += width + 12
            }
        }

        let dotYs = repeatDotYs(stringYs)
        let baseline = marksTop + style.marksRowHeight - 6
        for (plan, (bar, measured)) in zip(plans, zip(placed, bars)) {
            let index = bar.index
            // The marks row: from the bar's start, tempo changes at their beat; words at the end.
            let items = rowItems(plan)
            // Words at the bar's end keep clear of what starts the next bar.
            var rightEdge = bar.right - 7
            for item in items.right {
                rightEdge -= width(of: item)
                add(item, x: rightEdge, baseline: baseline, bar: index, to: &marks)
                rightEdge -= gap(after: item)
            }
            // Lined up with the bar number: at the strings' start on a line's first bar.
            var x = bar.left == staffLeft ? staffLeft : bar.left + 3
            for group in items.left {
                if let tick = group.tick {
                    // Never past the room the bar keeps for what follows.
                    let latest = rightEdge - width(of: group.items)
                    x = max(x, min(beatX(tick, in: measured) - 3, latest))
                }
                for item in group.items {
                    add(item, x: x, baseline: baseline, bar: index, to: &marks)
                    x += width(of: item) + gap(after: item)
                }
            }

            // Repeat count, by the closing sign, in the bar-number row.
            if let count = repeatCountText(plan) {
                let width = TabFonts.width(count, font: fonts.mark)
                let countBaseline = labelTop + style.labelRowHeight - 7
                marks.texts.append(
                    .init(
                        kind: .repeatCount, bar: index, text: count,
                        frame: CGRect(
                            x: bar.right - 4 - width, y: countBaseline - markCap, width: width,
                            height: markCap)))
            }

            // Repeat signs, double and final bars.
            let half = style.thickLineWidth / 2
            if plan.repeatOpen {
                marks.barLines += [
                    .init(kind: .thick, x: bar.left + half), .init(kind: .thin, x: bar.left + 5.5),
                ]
                marks.repeatDots += dotYs.map { CGPoint(x: bar.left + 9, y: $0) }
            }
            if plan.repeatClose != nil {
                marks.barLines += [
                    .init(kind: .thin, x: bar.right - 5.5),
                    .init(kind: .thick, x: bar.right - half),
                ]
                marks.repeatDots += dotYs.map { CGPoint(x: bar.right - 9, y: $0) }
            } else if plan.isLast {
                marks.barLines += [
                    .init(kind: .thin, x: bar.right - 5.5),
                    .init(kind: .thick, x: bar.right - half),
                ]
            }
            if plan.doubleBar { marks.barLines.append(.init(kind: .thin, x: bar.right - 4)) }

            // Time signature: big numbers inside the tab, after any repeat sign.
            if let signature = plan.timeSignature {
                let room = timeSignatureRoom(signature)
                let centerX =
                    bar.left + (plan.repeatOpen ? style.repeatSignRoom : 0) + plan.keyRoom + room
                    / 2
                let frame = { (number: Int, centerY: CGFloat) -> CGRect in
                    let bounds = self.timeSignatureBounds(number)
                    return CGRect(
                        x: centerX - bounds.width / 2, y: centerY - bounds.height / 2,
                        width: bounds.width, height: bounds.height)
                }
                marks.timeSignatures.append(
                    .init(
                        bar: index, numerator: Int(signature.numerator),
                        denominator: Int(signature.denominator),
                        upper: frame(Int(signature.numerator), staffTop + staffHeight / 4),
                        lower: frame(Int(signature.denominator), staffTop + staffHeight * 3 / 4)))
            }
        }

        // Ending brackets, one piece per run of bars on this line.
        for (first, last) in endingRuns(plans) {
            let mask = plans[first].endings
            let firstBar = placed[first].index
            let lastBar = placed[last].index
            let startsHere =
                firstBar == 0 || song.measureHeaders[firstBar - 1].repeatAlternative != mask
            let endsHere =
                lastBar + 1 >= song.measureHeaders.count
                || song.measureHeaders[lastBar + 1].repeatAlternative != mask
            let closed = endsHere && plans[last].repeatClose != nil
            let y = endingsTop + 4
            let left = placed[first].left + 2
            marks.endings.append(
                .init(
                    left: left, right: placed[last].right - (closed ? 4 : 2), y: y,
                    hookLeft: startsHere, hookRight: closed))
            if startsHere {
                let label = endingLabel(Int(mask))
                marks.texts.append(
                    .init(
                        kind: .ending, bar: firstBar, text: label,
                        frame: CGRect(
                            x: left + 4, y: y + 3,
                            width: TabFonts.width(label, font: fonts.mark),
                            height: markCap)))
            }
        }
        return marks
    }

    /// x of a moment in a placed bar: its column, or in proportion when nothing is drawn there.
    private func beatX(_ tick: Int, in bar: PlacedBar) -> CGFloat {
        if let x = bar.x(atTick: tick) { return x }
        let length = CGFloat(max(bar.measured.length, 1))
        return bar.left + CGFloat(tick) / length * (bar.positions.last ?? 0)
    }

    private func add(
        _ item: RowItem, x: CGFloat, baseline: CGFloat, bar: Int, to marks: inout Marks
    ) {
        switch item {
        case .text(let kind, let text, let font):
            let cap = CTFontGetCapHeight(font)
            marks.texts.append(
                .init(
                    kind: kind, bar: bar, text: text,
                    frame: CGRect(
                        x: x, y: baseline - cap, width: TabFonts.width(text, font: font),
                        height: cap)))
        case .symbol(let kind):
            let size = symbolSize(kind)
            // Notes stand on the baseline; signs sit a little below it.
            let bottom: CGFloat =
                switch kind {
                case .quarterNote: baseline - glyphBounds(0xECA5, size: Self.quarterNoteSize).minY
                case .swingEighths, .swingSixteenths, .straight: baseline + 1
                default: baseline + 2
                }
            marks.symbols.append(
                .init(
                    kind: kind, bar: bar,
                    frame: CGRect(
                        x: x, y: bottom - size.height, width: size.width, height: size.height)))
        }
    }

    /// The two spaces either side of the middle one: between strings 2–3 and 4–5 on a guitar.
    private func repeatDotYs(_ stringYs: [CGFloat]) -> [CGFloat] {
        guard stringYs.count >= 3 else { return [] }
        let middle = (stringYs.count - 2) / 2
        return [middle - 1, middle + 1].filter { $0 >= 0 && $0 + 1 < stringYs.count }.map {
            (stringYs[$0] + stringYs[$0 + 1]) / 2
        }
    }
}
