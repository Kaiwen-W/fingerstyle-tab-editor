import CoreGraphics
import CoreText
import TabKit

extension LayoutBuilder {
    struct BeatMarks {
        var hit: String?
        var rasgueado: Bool
        var direction: StrumDirection?
        var rolled: Bool
        var chord: Chord?
        var ring: Bool
        var mute: Bool
        var hits: [GuitarHit]

        init(_ beat: Beat) {
            let effects = beat.effects
            hit =
                switch effects?.slap {
                case 1: "Tap"
                case 2: "Slap"
                case 3: "Pop"
                default: nil
                }
            rasgueado = effects?.isRasgueado == true
            direction = beat.strum
            rolled = beat.isRolled
            chord = beat.shownChord
            ring = beat.notes.contains { $0.effects?.isLetRing == true }
            mute = beat.notes.contains { $0.effects?.isPalmMute == true }
            hits = beat.hits
        }

        func labelWidth(_ fonts: TabFonts, _ look: HitLook) -> CGFloat {
            let width = max(
                hit.map { TabFonts.width($0, font: fonts.technique) } ?? 0,
                hits.map { LayoutBuilder.size($0, look, fonts).width + 1.2 }.max() ?? 0)
            return rasgueado
                ? max(width, TabFonts.width("Rasg.", font: fonts.techniqueItalic)) : width
        }
    }

    struct TechniqueRows {
        var chord: CGFloat = 0
        var diagram: CGFloat = 0
        var ring: CGFloat = 0
        var mute: CGFloat = 0
        var above: CGFloat { chord + diagram + ring }
    }

    func techniqueRows(_ bars: [MeasuredBar]) -> TechniqueRows {
        var rows = TechniqueRows()
        for bar in bars {
            for beat in bar.voices.joined() {
                if beat.marks.ring { rows.ring = style.rangeRowHeight }
                if beat.marks.mute { rows.mute = style.rangeRowHeight }
                if let chord = beat.marks.chord {
                    if !chord.name.isEmpty { rows.chord = style.chordRowHeight }
                    if chord.diagramFret != nil { rows.diagram = style.diagramHeight }
                }
            }
        }
        return rows
    }

    /// Where names without a diagram stand, or would stand if the line had one. (A line with an
    /// unnamed diagram has no row for names yet; one is made for the first.)
    func chordBaseline(rowsTop: CGFloat, rows: TechniqueRows) -> CGFloat {
        rowsTop + style.chordRowHeight + rows.diagram - 6
    }

    /// A name can span several note columns. Only widen a gap where the next chord needs it.
    func reserveChords(in spacing: inout BarSpacing, ticks: [Int], voices: [[MeasuredBar.Beat]]) {
        var widths: [Int: CGFloat] = [:]
        for beat in voices.joined() {
            guard let chord = beat.marks.chord else { continue }
            let width = max(
                TabFonts.width(chord.name, font: fonts.section), chord.diagramFret == nil ? 0 : 46)
            widths[beat.tick] = max(widths[beat.tick] ?? 0, width)
        }
        reserve(widths.mapValues { ($0, 4) }, in: &spacing, ticks: ticks)
    }

    /// Room for text centred on some of the columns, with `after` free behind it.
    func reserve(
        _ widths: [Int: (width: CGFloat, after: CGFloat)], in spacing: inout BarSpacing,
        ticks: [Int]
    ) {
        guard !widths.isEmpty else { return }
        var required: CGFloat = 0
        var x = spacing.lead
        for (i, tick) in ticks.enumerated() {
            if let (width, after) = widths[tick] {
                let extra = max(0, required + width / 2 - x)
                if i == 0 {
                    spacing.lead += extra
                } else {
                    spacing.gaps[i - 1].minimum += extra
                    spacing.gaps[i - 1].natural = max(
                        spacing.gaps[i - 1].natural, spacing.gaps[i - 1].minimum)
                }
                x += extra
                required = x + width / 2 + after
            }
            x += spacing.gaps[i].minimum
        }
        if x < required { spacing.reserve(lead: 0, tail: required - x, width: 0) }
    }

    private func fingerNames(_ note: Note) -> (left: String?, right: String?) {
        guard style.showTabFingering, let f = note.fingering else { return (nil, nil) }
        return (
            Finger(hand: .left, value: f.left).label, Finger(hand: .right, value: f.right).label
        )
    }

    func fingerRoom(_ note: Note) -> (left: CGFloat, right: CGFloat) {
        let names = fingerNames(note)
        return (
            names.left.map { TabFonts.width($0, font: fonts.finger) + 2 } ?? 0,
            names.right.map { TabFonts.width($0, font: fonts.pickingFinger) + 2 } ?? 0
        )
    }

    private struct Span {
        var from: CGFloat
        var to: CGFloat
        var end: Int
    }

    func placeRightHand(
        _ bars: [PlacedBar], frames: [NoteKey: NoteFrames], rows: TechniqueRows,
        top: CGFloat, stringYs: [CGFloat], staffRight: CGFloat,
        into marks: inout TabLayout.Techniques
    ) {
        var rings: [Span] = []
        var mutes: [Span] = []
        var start = 0
        for bar in bars {
            let index = bar.measured.index
            for note in bar.measured.played
            where style.showTabFingering && note.note.fingering != nil {
                guard
                    let noteFrames = frames[
                        NoteKey(bar: index, tick: note.tick, string: note.string)]
                else { continue }
                let box = noteFrames.fret
                let names = fingerNames(note.note)
                for picking in [false, true] {
                    guard let text = picking ? names.right : names.left else { continue }
                    let font = picking ? fonts.pickingFinger : fonts.finger
                    let width = TabFonts.width(text, font: font)
                    let height = CTFontGetCapHeight(font)
                    let x = picking ? noteFrames.right + 2 : box.minX - width - 2
                    marks.fingers.append(
                        .init(
                            text: text, picking: picking, string: note.string,
                            frame: CGRect(
                                x: x, y: box.midY - height / 2, width: width, height: height)))
                }
            }

            // Union overlapping intervals from both voices. A gap in one voice does not
            // interrupt a marked note that is still sounding in the other.
            let beats = bar.measured.voices.joined().sorted { $0.tick < $1.tick }
            var chordTicks: Set<Int> = []
            for beat in beats {
                guard let x = bar.x(atTick: beat.tick) else { continue }
                let tick = start + beat.tick
                func extend(_ spans: inout [Span]) {
                    if let last = spans.last, last.end >= tick {
                        spans[spans.count - 1] = Span(
                            from: last.from, to: x, end: max(last.end, tick + beat.ticks))
                    } else {
                        spans.append(Span(from: x, to: x, end: tick + beat.ticks))
                    }
                }
                if beat.marks.ring { extend(&rings) }
                if beat.marks.mute { extend(&mutes) }
                if let chord = beat.marks.chord, chordTicks.insert(beat.tick).inserted {
                    let width = TabFonts.width(chord.name, font: fonts.section)
                    let h = CTFontGetCapHeight(fonts.section)
                    let grid = diagram(chord, x: x, top: top + rows.chord)
                    let baseline =
                        chordBaseline(rowsTop: top, rows: rows) - (grid == nil ? 0 : rows.diagram)
                    marks.chords.append(
                        .init(
                            name: chord.name,
                            frame: CGRect(
                                x: x - width / 2, y: baseline - h, width: width, height: h),
                            diagram: grid))
                }
                guard let direction = beat.marks.direction,
                    let first = beat.played.min(), let last = beat.played.max()
                else { continue }
                let edge =
                    bar.measured.played.filter { $0.tick == beat.tick }.compactMap {
                        played -> CGFloat? in
                        let key = NoteKey(bar: index, tick: played.tick, string: played.string)
                        guard let box = frames[key]?.fret else { return nil }
                        return box.minX - techniqueRoom(played.note, isWideVibrato: false).before
                    }.min() ?? x
                let up = direction == .down
                let inset: CGFloat = first == last ? 5 : 0
                let a = CGPoint(x: edge - 5, y: stringYs[first - 1] - inset)
                let b = CGPoint(x: edge - 5, y: stringYs[last - 1] + inset)
                marks.strums.append(
                    .init(from: up ? b : a, to: up ? a : b, rolled: beat.marks.rolled))
            }
            start += bar.measured.length
        }
        let y = top + rows.chord + rows.diagram
        let below = (stringYs.last ?? top) + rhythmRoom.below
        for (spans, text, rowTop, hook) in [
            (rings, "let ring", y, CGFloat(4)), (mutes, "P.M.", below, CGFloat(-5)),
        ]
        where !spans.isEmpty {
            let width = TabFonts.width(text, font: fonts.techniqueItalic)
            let height = CTFontGetCapHeight(fonts.techniqueItalic)
            for span in spans {
                let left = min(
                    staffRight - width, max(style.stringNamesWidth, span.from - width / 2))
                let frame = CGRect(x: left, y: rowTop + 2, width: width, height: height)
                marks.ranges.append(
                    .init(text: text, frame: frame, hookOffset: hook, from: span.from, to: span.to))
            }
        }
    }

    private func diagram(_ chord: Chord, x: CGFloat, top: CGFloat) -> TabLayout.Techniques.Diagram?
    {
        guard let fret = chord.diagramFret else { return nil }
        let frets = chord.frets(strings: stringCount).reversed().map(Int.init)
        let box = CGRect(x: x - 15, y: top + 6, width: 30, height: 30)
        var bars: [CGRect] = []
        if case .new(let c) = chord.format {
            for i
                in 0..<min(
                    Int(c.barreCount), c.barreStarts.count, c.barreEnds.count, c.barreFrets.count)
            {
                let a = Int(c.barreStarts[i])
                let b = Int(c.barreEnds[i])
                let row = Int(c.barreFrets[i]) - fret
                guard (1...stringCount).contains(a), (1...stringCount).contains(b), a != b,
                    (0..<5).contains(row)
                else { continue }
                // Open strings and notes below the barre cannot be underneath it.
                let covered = frets[(stringCount - max(a, b))...(stringCount - min(a, b))]
                guard covered.allSatisfy({ $0 < 0 || $0 >= fret + row }) else { continue }
                let pitch = box.width / CGFloat(max(1, stringCount - 1))
                bars.append(
                    CGRect(
                        x: box.maxX - CGFloat(max(a, b) - 1) * pitch - 2,
                        y: box.minY + CGFloat(row) * 6 + 1, width: CGFloat(abs(a - b)) * pitch + 4,
                        height: 4))
            }
        }
        return .init(frame: box, firstFret: fret, frets: frets, barres: bars)
    }
}

extension Chord {
    fileprivate var diagramFret: Int? {
        switch format {
        case .old(let first, _): first > 0 ? Int(first) : nil
        case .new(let c): c.show && c.firstFret > 0 ? Int(c.firstFret) : nil
        }
    }
}
