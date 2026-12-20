import CoreGraphics
import CoreText
import TabKit

/// Playing techniques for a line (S2.6, option A): what's written in the numbers, the room the
/// techniques need, and where their marks go.
extension LayoutBuilder {
    /// A note drawn in a bar, with what its techniques need.
    struct PlayedNote {
        var voice: Int
        var tick: Int
        /// When the note's beat ends (ticks from the bar's start).
        var end: Int
        var string: Int
        var fret: Int
        var note: Note
        /// The beat has wide vibrato.
        var isWideVibrato: Bool

        var isArtificialHarmonic: Bool {
            if case .artificial = note.effects?.harmonic { return true }
            return false
        }
    }

    struct NoteFrames {
        var fret: CGRect
        var touch: CGRect?
        var right: CGFloat { touch?.maxX ?? fret.maxX }
    }

    /// Where a number is: bar (0-based in the song), moment in the bar, string.
    struct NoteKey: Hashable, Comparable {
        var bar: Int
        var tick: Int
        var string: Int

        static func < (a: NoteKey, b: NoteKey) -> Bool {
            (a.bar, a.tick, a.string) < (b.bar, b.tick, b.string)
        }
    }

    /// A hammer-on/pull-off or a slide from a note to the next note on its string.
    struct Link: Equatable {
        enum Kind { case hammer, slide }
        var kind: Kind
        var from: NoteKey
        var to: NoteKey
        var fromFret: Int
        var toFret: Int
    }

    // MARK: Numbers and room

    /// `X` for a dead note, `(5)` for a ghost note, `<12>` for a natural harmonic.
    static func noteText(_ note: Note, fret: Int) -> String {
        var text = note.value?.isDead == true ? "X" : "\(fret)"
        if note.isGhost { text = "(\(text))" }
        if note.effects?.harmonic == .natural { text = "<\(text)>" }
        return text
    }

    /// Room a note's techniques need beside its number: before it (a grace note, a slide in),
    /// after it (a slide out, a bend arrow), and the width of a harmonic's name above it.
    func techniqueRoom(_ note: Note) -> (before: CGFloat, after: CGFloat, label: CGFloat) {
        let effects = note.effects
        var before: CGFloat = 0
        var after: CGFloat = 0
        if let grace = effects?.grace {
            let width = TabFonts.width(Self.graceText(grace), font: fonts.grace)
            before = width + Self.graceGap(grace) + 3
        }
        let slide = effects?.slide ?? 0
        if slide & Self.slideInBits != 0 { before = max(before, Self.slideDash + 2) }
        if slide & Self.slideOutBits != 0 { after = max(after, Self.slideDash + 2) }
        if let shape = Self.bendShape(effects?.bend) {
            after = max(
                after, shape.isPreBend ? (shape.isReleased ? 10 : 0) : (shape.isReleased ? 14 : 7))
        }
        let name: String?
        if case .artificial = effects?.harmonic {
            name = Self.artificialHarmonicLabel
        } else {
            name = tappedHarmonicName(effects?.harmonic)
        }
        let label = name.map {
            TabFonts.width($0, font: fonts.technique)
        }
        let fingers = fingerRoom(note)
        return (before + fingers.left, after + fingers.right, label ?? 0)
    }

    /// Slide bits: shift 0x01, legato 0x02 (to the next note), out down 0x04, out up 0x08,
    /// in from below 0x10, in from above 0x20.
    static let slideToNextBits: UInt8 = 0x03
    static let slideOutBits: UInt8 = 0x0C
    static let slideInBits: UInt8 = 0x30
    /// How long a slide into or out of a note is, across.
    static let slideDash: CGFloat = 7

    static func graceText(_ grace: Grace) -> String {
        grace.flags & 0x01 != 0 ? "X" : "\(grace.fret)"
    }

    /// Space between a grace number and its note: more when a slide line goes between them.
    static func graceGap(_ grace: Grace) -> CGFloat {
        grace.transition == 1 ? 6 : 3
    }

    private func tappedHarmonicName(_ harmonic: Harmonic?) -> String? {
        guard case .tapped(let fret) = harmonic else { return nil }
        return "T.H. \(fret)"
    }

    /// A bend's highest point (25 per semitone), whether it's bent before the note is played,
    /// and whether it comes back down after its highest point.
    static func bendShape(_ bend: Bend?) -> (peak: Int32, isPreBend: Bool, isReleased: Bool)? {
        guard let points = bend?.points, let peak = points.map(\.value).max(), peak > 0 else {
            return nil
        }
        let top = points.firstIndex { $0.value == peak } ?? 0
        let released = points[top...].contains { $0.value < peak }
        return (peak, (points.first?.value ?? 0) > 0, released)
    }

    /// A bend's amount over its arrow, from quarter tones: "¼", "½", "full", "1½", "2"…
    static func bendLabel(quarterTones: Int) -> String {
        if quarterTones == 4 { return "full" }
        let whole = quarterTones / 4
        let part = ["", "¼", "½", "¾"][quarterTones % 4]
        return (whole > 0 ? "\(whole)" : "") + part
    }

    // MARK: Links

    /// Every hammer-on/pull-off and slide, from its note to the next note on the same string in
    /// the same voice. A held (tied) note ends nothing and starts nothing.
    func techniqueLinks(frets: [[[[Int]]]], count: Int) -> [Link] {
        var links: [Link] = []
        for voice in 0..<2 {
            var pending: [Int: (key: NoteKey, fret: Int, kinds: [Link.Kind])] = [:]
            for bar in 0..<count where voice < track.measures[bar].voices.count {
                let beats = track.measures[bar].voices[voice].beats
                let barFrets = voice < frets[bar].count ? frets[bar][voice] : []
                var tick = 0
                for (beat, beatFrets) in zip(beats, barFrets) where beat.status != 0 {
                    for (note, fret) in zip(beat.notes, beatFrets)
                    where (1...stringCount).contains(note.string) {
                        let key = NoteKey(bar: bar, tick: tick, string: note.string)
                        let isTie = note.value?.isTie == true
                        if let from = pending.removeValue(forKey: note.string), !isTie {
                            for kind in from.kinds {
                                links.append(
                                    Link(
                                        kind: kind, from: from.key, to: key, fromFret: from.fret,
                                        toFret: fret))
                            }
                        }
                        var kinds: [Link.Kind] = []
                        if note.effects?.isHammer == true { kinds.append(.hammer) }
                        if (note.effects?.slide ?? 0) & Self.slideToNextBits != 0 {
                            kinds.append(.slide)
                        }
                        if !kinds.isEmpty && !isTie { pending[note.string] = (key, fret, kinds) }
                    }
                    tick += beat.ticks
                }
            }
        }
        return links
    }

    // MARK: The row

    /// A line needs the row above the tab when one of its notes starts a hammer-on, pull-off
    /// or slide, or has vibrato, a bend, an accent, staccato or a harmonic that's named.
    func needsTechniqueRow(_ group: [MeasuredBar], links: [Link]) -> Bool {
        !links.isEmpty
            || group.contains { bar in
                bar.played.contains(where: writesInRow)
                    || bar.voices.contains { voice in
                        voice.contains { $0.marks.hit != nil || $0.marks.rasgueado }
                    }
            }
    }

    private func writesInRow(_ played: PlayedNote) -> Bool {
        let note = played.note
        let effects = note.effects
        return played.isWideVibrato || effects?.isVibrato == true || effects?.isStaccato == true
            || note.isAccent || note.isHeavyAccent || Self.bendShape(effects?.bend) != nil
            || tappedHarmonicName(effects?.harmonic) != nil
    }

    // MARK: Placing

    static let techniqueTextBaselineOffset: CGFloat = 12.5

    /// The line's technique marks, and each bar's grace numbers (to be added to its notes).
    func placeTechniques(
        _ bars: [PlacedBar], placed: [TabLayout.Bar], frames: [NoteKey: NoteFrames], links: [Link],
        row: ClosedRange<CGFloat>?, stringYs: [CGFloat], staffRight: CGFloat
    ) -> (TabLayout.Techniques, [[TabLayout.NoteMark]]) {
        var marks = TabLayout.Techniques()
        marks.row = row
        let textBaseline = (row?.upperBound ?? 0) - Self.techniqueTextBaselineOffset
        let markY = (row?.upperBound ?? 0) - 15.5
        let tipY = (row?.upperBound ?? 0) - 10
        var written: Set<String> = []
        func write(_ text: String, _ kind: TabLayout.Techniques.Text.Kind, at x: CGFloat) {
            guard written.insert("\(text)@\(Int((x * 10).rounded()))").inserted else { return }
            if kind == .hit && style.boxedHits {
                let letter = String(text.prefix(1))
                let box = CGRect(x: x - 6.5, y: (row?.lowerBound ?? 0) + 0.5, width: 13, height: 13)
                let width = TabFonts.width(letter, font: fonts.hitInitial)
                let height = CTFontGetCapHeight(fonts.hitInitial)
                let frame = CGRect(
                    x: x - width / 2, y: box.midY - height / 2, width: width, height: height)
                marks.texts.append(.init(kind: kind, text: letter, frame: frame, box: box))
                return
            }
            let font =
                kind == .slide || kind == .rasgueado ? fonts.techniqueItalic : fonts.technique
            let width = TabFonts.width(text, font: font)
            let height = CTFontGetCapHeight(font)
            marks.texts.append(
                .init(
                    kind: kind, text: text,
                    frame: CGRect(
                        x: x - width / 2, y: textBaseline - height, width: width, height: height)))
        }
        /// Where a link ends: its target's number, or the end of the line when that's on the next.
        func end(of link: Link) -> CGRect? { frames[link.to]?.fret }

        // Hammer-ons and pull-offs: one arc over each run on a string, H or P over each step.
        var hammers: [NoteKey: Link] = [:]
        for link in links where link.kind == .hammer && frames[link.from] != nil {
            hammers[link.from] = link
        }
        let targets = Set(hammers.values.map(\.to))
        for start in hammers.keys.sorted() where !targets.contains(start) {
            guard let first = frames[start]?.fret, var link = hammers[start] else { continue }
            while end(of: link) != nil, let more = hammers[link.to] { link = more }
            let y = first.minY - 1.4
            let from = CGPoint(x: first.midX + first.width / 4, y: y)
            let to =
                end(of: link).map { CGPoint(x: $0.midX - $0.width / 4, y: y) }
                ?? CGPoint(x: staffRight - 2, y: y)
            marks.arcs.append(
                .init(
                    string: start.string, from: from, to: to,
                    lift: 4.5 + min(2.5, (to.x - from.x) / 30)))
        }
        for link in hammers.values.sorted(by: { $0.from < $1.from }) {
            guard let from = frames[link.from]?.fret else { continue }
            let toX = end(of: link)?.midX ?? staffRight
            write(
                link.toFret >= link.fromFret ? "H" : "P",
                link.toFret >= link.fromFret ? .hammer : .pull,
                at: (from.midX + toX) / 2)
        }

        // The slide runs between the outer edges of the finger labels, when present.
        var fingerEdges: [NoteKey: (left: CGFloat, right: CGFloat)] = [:]
        if style.showTabFingering && links.contains(where: { $0.kind == .slide }) {
            for bar in bars {
                for played in bar.measured.played where played.note.fingering != nil {
                    let key = NoteKey(
                        bar: bar.measured.index, tick: played.tick, string: played.string)
                    fingerEdges[key] = fingerRoom(played.note)
                }
            }
        }
        // Slides to the next note: a slanted line, rising for a higher fret, and "sl.".
        for link in links where link.kind == .slide {
            guard let from = frames[link.from] else { continue }
            let y = stringYs[link.from.string - 1]
            let rise: CGFloat = link.toFret >= link.fromFret ? 2.2 : -2.2
            let target = end(of: link)
            let left = from.right + (fingerEdges[link.from]?.right ?? 0)
            let right = (target?.minX ?? staffRight) - (fingerEdges[link.to]?.left ?? 0)
            let gap = min(2.5, (right - left) / 4)
            marks.slides.append(
                .init(
                    kind: .between, string: link.from.string,
                    from: CGPoint(x: left + gap, y: y + rise),
                    to: CGPoint(x: right - gap, y: y - rise)))
            write("sl.", .slide, at: (from.fret.midX + (target?.midX ?? staffRight)) / 2)
        }

        // Each note's own techniques.
        var graces: [[TabLayout.NoteMark]] = []
        var waves: [CGFloat: TabLayout.Techniques.Vibrato] = [:]
        var articulations: Set<String> = []
        for (position, bar) in bars.enumerated() {
            var barGraces: [TabLayout.NoteMark] = []
            for beat in bar.measured.voices.joined() {
                guard let x = bar.x(atTick: beat.tick) else { continue }
                if let hit = beat.marks.hit { write(hit, .hit, at: x) }
                if beat.marks.rasgueado { write("Rasg.", .rasgueado, at: x) }
            }
            for played in bar.measured.played {
                let key = NoteKey(bar: bar.measured.index, tick: played.tick, string: played.string)
                guard let noteFrames = frames[key] else { continue }
                let frame = noteFrames.fret
                let note = played.note
                let effects = note.effects
                let y = stringYs[played.string - 1]
                let x = frame.midX

                let fingers = fingerRoom(note)
                let left = frame.minX - fingers.left
                let right = noteFrames.right + fingers.right
                if let grace = effects?.grace {
                    let text = Self.graceText(grace)
                    let width = TabFonts.width(text, font: fonts.grace)
                    let height = CTFontGetCapHeight(fonts.grace)
                    let box = CGRect(
                        x: left - Self.graceGap(grace) - width, y: y - height / 2,
                        width: width, height: height)
                    barGraces.append(
                        .init(string: played.string, text: text, frame: box, kind: .grace))
                    if grace.transition == 3 {  // hammer-on
                        marks.arcs.append(
                            .init(
                                string: played.string,
                                from: CGPoint(x: box.midX + width * 0.1, y: box.minY - 1.5),
                                to: CGPoint(x: x - frame.width * 0.2, y: frame.minY - 1.4),
                                lift: 3))
                    } else if grace.transition == 1 {  // slide
                        let rise: CGFloat = played.fret >= Int(grace.fret) ? 1.5 : -1.5
                        marks.slides.append(
                            .init(
                                kind: .grace, string: played.string,
                                from: CGPoint(x: box.maxX + 1, y: y + rise),
                                to: CGPoint(x: left - 1, y: y - rise)))
                    }
                }

                let slide = effects?.slide ?? 0
                let dash = Self.slideDash
                // When both directions are present, they share one tip on the string.
                let inOffset: CGFloat = slide & Self.slideInBits == Self.slideInBits ? 0 : 1.5
                let outOffset: CGFloat = slide & Self.slideOutBits == Self.slideOutBits ? 0 : 1.5
                if slide & 0x10 != 0 {  // in from below
                    marks.slides.append(
                        .init(
                            kind: .into, string: played.string,
                            from: CGPoint(x: left - 2 - dash, y: y + 3),
                            to: CGPoint(x: left - 2, y: y - inOffset)))
                }
                if slide & 0x20 != 0 {  // in from above
                    marks.slides.append(
                        .init(
                            kind: .into, string: played.string,
                            from: CGPoint(x: left - 2 - dash, y: y - 3),
                            to: CGPoint(x: left - 2, y: y + inOffset)))
                }
                if slide & 0x04 != 0 {  // out downwards
                    marks.slides.append(
                        .init(
                            kind: .outOf, string: played.string,
                            from: CGPoint(x: right + 2, y: y - outOffset),
                            to: CGPoint(x: right + 2 + dash, y: y + 3)))
                }
                if slide & 0x08 != 0 {  // out upwards
                    marks.slides.append(
                        .init(
                            kind: .outOf, string: played.string,
                            from: CGPoint(x: right + 2, y: y + outOffset),
                            to: CGPoint(x: right + 2 + dash, y: y - 3)))
                }

                guard row != nil else { continue }
                if effects?.isVibrato == true || played.isWideVibrato {
                    // It stops short of the next beat, which may have an accent over it.
                    let endX = bar.x(atOrAfterTick: played.end) ?? placed[position].right
                    let wave = TabLayout.Techniques.Vibrato(
                        from: x - 3, to: max(x + 12, endX - 6.5), y: markY,
                        isWide: played.isWideVibrato)
                    if let known = waves[x] {
                        waves[x] = .init(
                            from: known.from, to: max(known.to, wave.to), y: markY,
                            isWide: known.isWide || wave.isWide)
                    } else {
                        waves[x] = wave
                    }
                }
                if let shape = Self.bendShape(effects?.bend) {
                    let start =
                        shape.isPreBend
                        ? CGPoint(x: x, y: frame.minY - 1) : CGPoint(x: right + 0.5, y: y - 1)
                    let tip = CGPoint(x: shape.isPreBend ? x : right + 7, y: tipY)
                    marks.bends.append(
                        .init(
                            string: played.string, start: start, tip: tip,
                            release: shape.isReleased ? CGPoint(x: tip.x + 8, y: y - 3.5) : nil))
                    let quarterTones = Int((Double(shape.peak) / 12.5).rounded())
                    write(Self.bendLabel(quarterTones: quarterTones), .bend, at: tip.x)
                }
                var kinds: [TabLayout.Techniques.Articulation.Kind] = []
                if note.isHeavyAccent {
                    kinds.append(.heavyAccent)
                } else if note.isAccent {
                    kinds.append(.accent)
                }
                if effects?.isStaccato == true { kinds.append(.staccato) }
                for kind in kinds where articulations.insert("\(kind)@\(x)").inserted {
                    // Under an accent on the same beat, a staccato dot moves down a little.
                    let lower = kind == .staccato && kinds.count > 1
                    marks.articulations.append(
                        .init(kind: kind, center: CGPoint(x: x, y: markY + (lower ? 5 : 0))))
                }
                if let name = tappedHarmonicName(effects?.harmonic) {
                    write(name, .harmonic, at: x)
                }
            }
            graces.append(barGraces)
        }
        marks.vibratos = waves.keys.sorted().compactMap { waves[$0] }
        return (marks, graces)
    }
}

extension LayoutBuilder.PlacedBar {
    /// x of the first column at or after `tick`; nil when none is left in the bar.
    func x(atOrAfterTick tick: Int) -> CGFloat? {
        measured.ticks.firstIndex { $0 >= tick }.map { left + positions[$0] }
    }
}
