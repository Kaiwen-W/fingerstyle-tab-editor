import CoreGraphics
import CoreText
import TabKit

/// Where everything in one track's tab goes, as plain numbers (points, top-left origin, y down).
/// Drawing (`TabDrawing`) only paints what this says, so the layout can be tested without pixels.
public struct TabLayout: Sendable, Equatable {
    /// One line of tab: a label row (bar numbers, section name), the strings, and room for rhythm.
    public struct Line: Sendable, Equatable {
        public var top: CGFloat
        public var height: CGFloat
        /// x where the strings start (right of the string names) and end (the last bar line).
        public var staffLeft: CGFloat
        public var staffRight: CGFloat
        /// y of each string, highest string first.
        public var stringYs: [CGFloat]
        /// The parts of each string's line that are drawn: gaps are left around numbers.
        public var stringSegments: [[ClosedRange<CGFloat>]]
        public var bars: [Bar]
        public var labels: [Label]
        public var rhythm = Rhythm()
        public var marks = Marks()
        public var techniques = Techniques()
        public var lyrics = Lyrics()
        /// Dynamic letters (DynamicsLayout.swift).
        public var dynamics: [Dynamics] = []
        /// The baseline of chord names, also on a line that has none (S4.3).
        public var chordBaseline: CGFloat = 0
        /// Room kept free above the rhythm for words or a ruler about bars that don't add up.
        public var warningRow: ClosedRange<CGFloat>?
        /// The staff above the tab, when it is shown (S6.1).
        public var staff: Staff?

        /// Top and bottom of the tab: its highest and lowest string.
        public var staffTop: CGFloat { stringYs.first ?? top }
        public var staffBottom: CGFloat { stringYs.last ?? top }
    }

    public struct Bar: Sendable, Equatable {
        /// 0-based bar number in the song.
        public var index: Int
        /// x of the bar lines before and after it.
        public var left: CGFloat
        public var right: CGFloat
        public var notes: [NoteMark]
        /// Every moment a beat starts in either voice, left to right, and where its numbers are
        /// centred. An empty bar has one, at its start.
        public var moments: [Moment] = []

        /// How long the bar should last, in ticks.
        var ticks = 3840

        /// Where a moment is. One with no beat of its own goes between its neighbours, by time,
        /// clear of the numbers before it.
        public func x(atTick tick: Int) -> CGFloat {
            guard let before = moments.last(where: { $0.tick <= tick }) ?? moments.first else {
                return left
            }
            guard tick > before.tick else { return before.x }
            let next = moments.first { $0.tick > tick }
            let (end, room) = (next?.tick ?? max(ticks, tick), (next?.x ?? right) - before.x)
            let share = CGFloat(tick - before.tick) / CGFloat(max(1, end - before.tick))
            return before.x + min(max(room * share, 20), max(room - 12, room / 2))
        }
    }

    public struct Moment: Sendable, Equatable {
        /// Ticks from the bar's start.
        public var tick: Int
        public var x: CGFloat
    }

    /// What a click points at. `voice` is 0 above the strings, 1 below, nil on them (the cursor
    /// then follows the number's voice).
    public struct Target: Sendable, Equatable {
        public var bar: Int
        public var tick: Int
        public var string: Int
        public var voice: Int?

        public init(bar: Int, tick: Int, string: Int, voice: Int?) {
            self.bar = bar
            self.tick = tick
            self.string = string
            self.voice = voice
        }
    }

    /// A fret number on a string: `X` for a dead note, `(5)` for a ghost note, `<12>` for a
    /// natural harmonic, a grace note's small number before the note, or an artificial
    /// harmonic's small touch fret after the played note.
    public struct NoteMark: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case fret, grace, touchFret
        }

        /// 1 = highest string.
        public var string: Int
        public var text: String
        /// The number's box: as wide as the text, as tall as a digit, centred on the string.
        /// Its bottom edge is the text's baseline.
        public var frame: CGRect
        public var kind = Kind.fret
    }

    public struct Label: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case barNumber, sectionName, stringName
        }

        public var kind: Kind
        public var text: String
        /// The text's box (as tall as a capital letter); its bottom edge is the baseline.
        public var frame: CGRect
        /// A box drawn around the label (none since S2.5a: section names are bold instead).
        public var box: CGRect?
    }

    public var width: CGFloat
    public var style: TabStyle
    public var lines: [Line] = []

    /// Lays out track `track` of `song` in lines `width` points wide, with rhythm drawn in
    /// `rhythm`'s style (none when nil). `warningRows` asks for room above some bars (0-based),
    /// in points, for words or a ruler about bars that don't add up. `bars` lays out only those
    /// (0-based, in order): bars that aren't neighbours go on lines of their own.
    public init(
        song: Song, track: Int, width: CGFloat, style: TabStyle = .standard,
        rhythm: RhythmStyle? = nil, warningRows: [Int: CGFloat] = [:], bars: [Int]? = nil
    ) {
        self.width = width
        self.style = style
        guard song.tracks.indices.contains(track) else { return }
        var builder = LayoutBuilder(
            song: song, track: song.tracks[track], style: style,
            // The staff shows the rhythm, so the tab doesn't repeat it.
            rhythm: style.showNotation ? nil : rhythm,
            words: song.lyricWords(track: track), warningRows: warningRows,
            notation: style.showNotation ? StaffNotes(song: song, track: track) : nil)
        lines = builder.lines(width: width, only: bars)
    }

    public var height: CGFloat { lines.last.map { $0.top + $0.height } ?? 0 }

    /// The bar whose section name is drawn at a point.
    public func namedBar(at point: CGPoint) -> Int? {
        for line in lines {
            for label in line.labels
            where label.kind == .sectionName && label.frame.insetBy(dx: -3, dy: -4).contains(point)
            {
                return line.bars.last { $0.left <= label.frame.minX }?.index
            }
        }
        return nil
    }

    /// The moment whose chord name is drawn at a point.
    public func namedChord(at point: CGPoint) -> (bar: Int, tick: Int)? {
        for line in lines {
            for chord in line.techniques.chords
            where !chord.name.isEmpty && chord.frame.insetBy(dx: -3, dy: -4).contains(point) {
                let x = chord.frame.midX
                guard let bar = line.bars.last(where: { $0.left <= x }),
                    let moment = bar.moments.min(by: { abs($0.x - x) < abs($1.x - x) })
                else { continue }
                return (bar.index, moment.tick)
            }
        }
        return nil
    }

    public func lineIndex(ofBar bar: Int) -> Int? {
        lines.firstIndex { line in line.bars.contains { $0.index == bar } }
    }

    /// The line at height `y` (the first or last line when `y` is above or below them all).
    public func lineIndex(atY y: CGFloat) -> Int? {
        guard !lines.isEmpty else { return nil }
        return lines.firstIndex { y < $0.top + $0.height } ?? lines.count - 1
    }

    /// The nearest bar, moment and string to `point` on the line under it.
    public func target(at point: CGPoint) -> Target? {
        guard let line = lineIndex(atY: point.y).map({ lines[$0] }),
            let bar = line.bars.first(where: { point.x < $0.right }) ?? line.bars.last,
            let moment = bar.moments.min(by: { abs($0.x - point.x) < abs($1.x - point.x) }),
            let string = line.stringYs.indices.min(by: {
                abs(line.stringYs[$0] - point.y) < abs(line.stringYs[$1] - point.y)
            })
        else { return nil }
        let half = style.stringSpacing / 2
        let voice: Int? =
            point.y < line.staffTop - half ? 0 : (point.y > line.staffBottom + half ? 1 : nil)
        return Target(bar: bar.index, tick: moment.tick, string: string + 1, voice: voice)
    }

    /// The area a bar covers, from its label row to its lowest string.
    public func barFrame(_ bar: Int) -> CGRect? {
        guard let line = lineIndex(ofBar: bar).map({ lines[$0] }),
            let found = line.bars.first(where: { $0.index == bar })
        else { return nil }
        return CGRect(
            x: found.left, y: line.top, width: found.right - found.left,
            height: line.staffBottom + 4 - line.top)
    }
}

/// Builds the lines: measures each bar, breaks the bars into lines, places everything.
/// (Rhythm marks: RhythmLayout.swift.)
struct LayoutBuilder {
    /// A bar measured but not yet placed on a line.
    struct MeasuredBar {
        struct Note {
            var string: Int
            var text: String
            var width: CGFloat
            var touch: (text: String, width: CGFloat)?
        }

        /// One beat of one voice, for drawing its rhythm.
        struct Beat {
            var tick: Int
            var ticks: Int
            /// As stored: -2 whole, -1 half, 0 quarter, 1 eighth…
            var duration: Int8
            var isDotted: Bool
            var tuplet: (enters: Int, times: Int)
            var isRest: Bool
            /// Strings with a note played on this beat, and strings only held from before.
            var played: [Int]
            var held: [Int]
            var marks: BeatMarks
        }

        var index: Int
        /// The notes drawn in each column, left to right, and the moment each column starts.
        var columns: [[Note]]
        var ticks: [Int]
        var spacing: BarSpacing
        /// The bar's length in ticks, and each voice's beats.
        var length: Int
        var voices: [[Beat]]
        /// Where each beam group ends (ticks from the bar's start).
        var beamGroupEnds: [Int]
        /// The notes drawn, for their techniques (TechniqueLayout.swift).
        var played: [PlayedNote] = []
        /// Its notes on the staff, when that is shown (StaffLayout.swift).
        var staff: StaffBar?
    }

    let song: Song
    let track: Track
    let style: TabStyle
    let rhythm: RhythmStyle?
    let fonts: TabFonts
    let stringCount: Int
    let warningRows: [Int: CGFloat]
    /// The track on the staff; nil when only the tab is shown.
    let notation: StaffNotes?
    let staffTies: [StaffTie]
    /// The words by bar (LyricsLayout.swift).
    let words: [Int: [LyricWord]]
    /// The dynamic letters by bar (DynamicsLayout.swift).
    let dynamicMarks: [Int: DynamicMark]
    private var widths: [String: CGFloat] = [:]
    private var touchWidths: [String: CGFloat] = [:]

    init(
        song: Song, track: Track, style: TabStyle, rhythm: RhythmStyle?,
        words: [LyricWord] = [], warningRows: [Int: CGFloat] = [:], notation: StaffNotes? = nil
    ) {
        self.notation = notation
        staffTies = notation.map(Self.staffTies) ?? []
        self.words = Dictionary(grouping: words, by: \.note.bar)
        dynamicMarks = Dictionary(
            uniqueKeysWithValues: (style.showDynamics ? DynamicMarks.marks(in: track) : [])
                .map { ($0.bar, $0) })
        self.warningRows = warningRows
        self.song = song
        self.track = track
        self.style = style
        self.rhythm = rhythm
        fonts = TabFonts(style: style)
        stringCount = track.openStrings.count
    }

    mutating func lines(width: CGFloat, only wanted: [Int]? = nil) -> [TabLayout.Line] {
        guard stringCount > 0 else { return [] }
        let frets = track.resolvedFrets()
        let count = min(song.measureHeaders.count, track.measures.count)
        let allLinks = techniqueLinks(frets: frets, count: count)
        let links = Dictionary(grouping: allLinks, by: \.from.bar)
        // The staff also draws what arrives from the line before.
        let arriving = Dictionary(grouping: allLinks, by: \.to.bar)
        var bars = (0..<count).map {
            measure(bar: $0, frets: frets[$0], links: links[$0] ?? [])
        }
        let plans = barPlans(count: count)
        for (index, plan) in plans.enumerated() {
            bars[index].spacing.reserve(
                lead: plan.lead, tail: plan.tail,
                width: max(plan.width, runningNameWidth(bar: index)))
        }
        // Lines are broken for the longest key signature; each then uses the room its own leaves.
        let longest = notation?.keys.max { abs($0.sharps) < abs($1.sharps) }
        let header = longest.map(staffHeader) ?? 0
        let available = max(1, width - style.stringNamesWidth)
        var lines: [TabLayout.Line] = []
        var top: CGFloat = 0
        let shown = wanted.map { $0.filter(bars.indices.contains) } ?? Array(bars.indices)
        for group in groups(of: shown, in: bars, available: max(1, available - header)) {
            var (measured, plans) = (group.map { bars[$0] }, group.map { plans[$0] })
            if let first = plans.first, first.keyRoom > 0 {
                // The line's own key signature shows the change.
                plans[0].keyRoom = 0
                measured[0].spacing.reserve(lead: -first.keyRoom, tail: 0, width: first.width)
            }
            let line = place(
                measured, plans: plans,
                links: group.flatMap { links[$0] ?? [] },
                arriving: group.flatMap { arriving[$0] ?? [] }.filter {
                    !group.contains($0.from.bar)
                }, top: top, available: available,
                isFirstLine: group.first == 0)
            lines.append(line)
            top += line.height
        }
        return lines
    }

    // MARK: Measuring a bar

    /// The bar's columns: every moment a beat starts, in either voice. Held (tied) notes are not
    /// drawn; where both voices play the same string at once, voice 1's note is shown.
    private mutating func measure(
        bar index: Int, frets: [[[Int]]], links: [Link]
    ) -> MeasuredBar {
        let signature = song.timeSignature(ofBar: index)
        let barDuration = Int(signature.numerator) * 3840 / max(1, Int(signature.denominator))
        var notesByTick: [Int: [Int: MeasuredBar.Note]] = [:]  // tick -> string -> note
        var room: [Int: (before: CGFloat, after: CGFloat, label: CGFloat)] = [:]  // by tick
        var played: [PlayedNote] = []
        var voices: [[MeasuredBar.Beat]] = []
        for (voiceIndex, (voice, voiceFrets)) in zip(track.measures[index].voices, frets)
            .enumerated()
        {
            var tick = 0
            var beats: [MeasuredBar.Beat] = []
            for (beat, beatFrets) in zip(voice.beats, voiceFrets) where beat.status != 0 {
                var column = notesByTick[tick] ?? [:]
                let marks = BeatMarks(beat)
                var extra = room[tick] ?? (0, 0, 0)
                extra.label = max(extra.label, marks.labelWidth(fonts, style.hitLook))
                room[tick] = extra
                for (note, fret) in zip(beat.notes, beatFrets)
                where (1...stringCount).contains(note.string) && column[note.string] == nil
                    && note.value?.isTie != true
                {
                    let text = Self.noteText(note, fret: fret)
                    let touch = artificialTouchText(note, fret: fret).map { ($0, touchWidth($0)) }
                    column[note.string] = .init(
                        string: note.string, text: text, width: fretWidth(text), touch: touch)
                    played.append(
                        .init(
                            voice: voiceIndex, tick: tick, end: tick + beat.ticks,
                            string: note.string, fret: fret, note: note,
                            isWideVibrato: beat.effects?.isVibrato == true))
                    let needed = techniqueRoom(
                        note, isWideVibrato: beat.effects?.isVibrato == true)
                    // Keep the wider gap after the touch fret even if the bar is squeezed.
                    let touchRoom = touch.map { $0.1 + harmonicTouchGap + style.numberGap } ?? 0
                    let known = room[tick] ?? (0, 0, 0)
                    room[tick] = (
                        max(known.before, needed.before + (marks.direction == nil ? 0 : 8)),
                        max(known.after, needed.after + touchRoom),
                        max(known.label, needed.label)
                    )
                }
                notesByTick[tick] = column
                let strings = beat.notes.filter { (1...stringCount).contains($0.string) }
                beats.append(
                    .init(
                        tick: tick, ticks: beat.ticks, duration: beat.duration,
                        isDotted: beat.isDotted, tuplet: beat.tupletRatio, isRest: beat.status == 2,
                        played: strings.filter { $0.value?.isTie != true }.map(\.string),
                        held: strings.filter { $0.value?.isTie == true }.map(\.string), marks: marks
                    ))
                tick += beat.ticks
            }
            voices.append(beats)
        }
        let ticks = notesByTick.keys.sorted()
        var columns: [[MeasuredBar.Note]] = []
        var spacingColumns: [BarSpacing.Column] = []
        for (position, tick) in ticks.enumerated() {
            let next = position + 1 < ticks.count ? ticks[position + 1] : max(barDuration, tick)
            let notes = (notesByTick[tick] ?? [:]).values.sorted { $0.string < $1.string }
            columns.append(notes)
            let extra = room[tick] ?? (0, 0, 0)
            // A harmonic's name above the beat needs as much room as a number that wide.
            spacingColumns.append(
                .init(
                    duration: next - tick,
                    textWidth: max(notes.map(\.width).max() ?? 0, extra.label),
                    before: extra.before, after: extra.after))
        }
        var spacing = BarSpacing(columns: spacingColumns, barDuration: barDuration, style: style)
        reserveChords(in: &spacing, ticks: ticks, voices: voices)
        reserveWords(in: &spacing, ticks: ticks, bar: index)
        let groupEnds = beamGroupEnds(bar: index, length: barDuration, last: ticks.last ?? 0)
        let staff = notation.map { notation in
            var staff = staffBar(
                notation.bars[index],
                events: Self.staffEvents(
                    notation.bars[index], voices: voices, beamGroupEnds: groupEnds))
            addTechniques(
                struckNotes(bar: index, frets: frets), to: &staff, key: notation.keys[index])
            return staff
        }
        if let staff {
            share(&spacing, with: staff, ticks: ticks)
            shareTies(&spacing, with: staff, ticks: ticks)
            shareSlides(&spacing, with: staff, index: index, ticks: ticks, links: links)
        }
        return MeasuredBar(
            index: index, columns: columns, ticks: ticks,
            spacing: spacing,
            length: barDuration, voices: voices,
            beamGroupEnds: groupEnds, played: played,
            staff: staff)
    }

    /// Beam groups as the file stores them (eighth notes per group, kept from the bar where the
    /// time signature was set), else one group per beat.
    /// Past the end of an overfull bar, up to its `last` moment, the last group's length repeats.
    private func beamGroupEnds(bar index: Int, length: Int, last: Int) -> [Int] {
        let stored = song.measureHeaders.prefix(index + 1).last { !$0.beams.isEmpty }?.beams ?? []
        var ends: [Int] = []
        var tick = 0
        for eighths in stored where eighths > 0 && tick < length {
            tick += Int(eighths) * 480
            ends.append(tick)
        }
        if ends.isEmpty {
            let signature = song.timeSignature(ofBar: index)
            let compound = signature.denominator == 8 && signature.numerator % 3 == 0
            let beat = compound ? 1440 : 3840 / max(1, Int(signature.denominator))
            tick = 0
            while tick < length {
                tick += beat
                ends.append(tick)
            }
        }
        if last >= length, let end = ends.last {
            let group = max(120, end - (ends.dropLast().last ?? 0))
            ends += stride(from: end + group, through: last + group, by: group)
        }
        return ends
    }

    private mutating func fretWidth(_ text: String) -> CGFloat {
        if let known = widths[text] { return known }
        let width = TabFonts.width(text, font: fonts.fret)
        widths[text] = width
        return width
    }

    private mutating func touchWidth(_ text: String) -> CGFloat {
        if let known = touchWidths[text] { return known }
        let width = TabFonts.width(text, font: fonts.harmonicTouch)
        touchWidths[text] = width
        return width
    }

    // MARK: Breaking into lines

    /// Room for a section's name after its bar's number, where it can come in the middle of a line.
    private func runningNameWidth(bar index: Int) -> CGFloat {
        guard !style.sectionsStartLines, let marker = song.measureHeaders[index].marker else {
            return 0
        }
        let number = TabFonts.width("\(index + 1)", font: fonts.label)
        let name = TabFonts.width(SongOverview.sectionName(marker), font: fonts.section)
        return 3 + number + 6 + name + 8
    }

    /// Bar indices per line, each run of neighbours for itself.
    private func groups(
        of shown: [Int], in bars: [MeasuredBar], available: CGFloat
    ) -> [[Int]] {
        var runs: [Range<Int>] = []
        for bar in shown {
            if let last = runs.last, last.upperBound == bar {
                runs[runs.count - 1] = last.lowerBound..<(bar + 1)
            } else {
                runs.append(bar..<(bar + 1))
            }
        }
        return runs.flatMap { run in
            style.sectionsStartLines
                ? sectionGroups(bars, run, available: available)
                : runningGroups(Array(bars[run]), available: available).map { line in
                    line.map { $0 + run.lowerBound }
                }
        }
    }

    /// Bar indices per line where sections run on: as few lines as hold the bars, filled as
    /// evenly as they can be.
    private func runningGroups(_ bars: [MeasuredBar], available: CGFloat) -> [[Int]] {
        /// The best way to break the bars before each place: its lines, their unevenness, and
        /// where the last of them starts.
        var best: [(lines: Int, unevenness: CGFloat, start: Int)] = [(0, 0, 0)]
        for end in bars.indices.map({ $0 + 1 }) {
            var choice: (lines: Int, unevenness: CGFloat, start: Int)?
            var width: CGFloat = 0
            for start in stride(from: end - 1, through: 0, by: -1) {
                width += bars[start].spacing.naturalWidth
                // A bar too wide for a line is squeezed into one of its own.
                guard width <= available || start == end - 1 else { break }
                let empty = max(0, 1 - width / available)
                let lines = best[start].lines + 1
                let unevenness = best[start].unevenness + empty * empty
                if choice.map({ (lines, unevenness) < ($0.lines, $0.unevenness) }) ?? true {
                    choice = (lines, unevenness, start)
                }
            }
            best.append(choice ?? (end, 0, end - 1))
        }
        var groups: [[Int]] = []
        var end = bars.count
        while end > 0 {
            groups.append(Array(best[end].start..<end))
            end = best[end].start
        }
        return groups.reversed()
    }

    /// Bar indices per line. Each section (from one marker to the next) starts a new line, and
    /// its bars are shared evenly between as few lines as hold them.
    private func sectionGroups(
        _ bars: [MeasuredBar], _ run: Range<Int>, available: CGFloat
    ) -> [[Int]] {
        let starts =
            [run.lowerBound]
            + run.dropFirst().filter { song.measureHeaders[$0].marker != nil }
        var groups: [[Int]] = []
        for (number, start) in starts.enumerated() {
            let end = number + 1 < starts.count ? starts[number + 1] : run.upperBound
            let section = Array(start..<end)
            let natural = section.reduce(0) { $0 + bars[$1].spacing.naturalWidth }
            var count = max(1, Int((natural / available).rounded(.up)))
            while true {
                let chunks = Self.split(section, into: count)
                let fits = chunks.allSatisfy { chunk in
                    chunk.reduce(0) { $0 + bars[$1].spacing.naturalWidth } <= available
                }
                if fits || count >= section.count {
                    groups += chunks
                    break
                }
                count += 1
            }
        }
        return groups
    }

    /// `items` in `count` runs whose lengths differ by at most one (longer runs first).
    static func split(_ items: [Int], into count: Int) -> [[Int]] {
        let count = min(max(count, 1), max(items.count, 1))
        let base = items.count / count
        let extra = items.count % count
        var runs: [[Int]] = []
        var start = 0
        for run in 0..<count {
            let length = base + (run < extra ? 1 : 0)
            runs.append(Array(items[start..<(start + length)]))
            start += length
        }
        return runs
    }

    // MARK: Placing a line

    private mutating func place(
        _ group: [MeasuredBar], plans: [BarPlan], links: [Link], arriving: [Link], top: CGFloat,
        available: CGFloat, isFirstLine: Bool, separateHarmonics: Bool = false
    ) -> TabLayout.Line {
        // The clef and key signature stand in front of the first bar.
        let header = (notation?.keys[group[0].index]).map(staffHeader) ?? 0
        let fit = LineFit.fitting(
            group.map(\.spacing), into: max(1, available - header), style: style)
        let room = rhythmRoom
        let rows = markRows(plans, isFirstLine: isFirstLine)
        let labelTop = top + rows.start + rows.marks + rows.endings
        // The row for techniques sits right above the strings; with rhythm style C, whose stems
        // start at the numbers, it goes above the rhythm instead.
        let hasOtherTechniques = needsTechniqueRow(group, links: links)
        let hasHarmonics = hasArtificialHarmonics(group)
        let techniqueHeight =
            hasOtherTechniques
            ? style.techniqueRowHeight : (hasHarmonics ? style.harmonicRowHeight : 0)
        let harmonicHeight = separateHarmonics ? style.harmonicRowHeight : 0
        // Alone, the hits' row is as high as the technique row, to clear the top string's numbers.
        let mostHits = mostHits(group)
        let stacked = CGFloat(max(0, mostHits - 1)) * style.hitSpacing
        let hitsHeight =
            mostHits == 0
            ? 0
            : stacked + (techniqueHeight > 0 ? style.thumpRowHeight : style.techniqueRowHeight)
        let rowsTop = labelTop + style.labelRowHeight
        let extra = techniqueRows(group)
        let techniqueHeightTotal = hitsHeight + techniqueHeight + harmonicHeight
        let warningTop = rowsTop + extra.above
        let warningHeight = group.compactMap { warningRows[$0.index] }.max() ?? 0
        let notationTop = warningTop + warningHeight
        let staffLeft = style.stringNamesWidth
        // Where every moment is, which decides how high beams and rests on the staff go.
        var x = staffLeft + header
        var placedBars: [PlacedBar] = []
        for measured in group {
            let placed = measured.spacing.placed(fit)
            placedBars.append(
                .init(
                    measured: measured, left: x, width: placed.width, positions: placed.positions))
            x += placed.width
        }
        let onStaff = staffMarks(
            placedBars, links: arriving + links, left: staffLeft + header, right: x)
        let notationRoom =
            notation == nil
            ? (above: 0, below: 0)
            : staffRoom(
                group, marks: onStaff.rhythm.bounds.union(onStaff.techniques.bounds))
        // Between the staff and the tab when there is a staff, else under the tab's rhythm.
        let dynamicsHeight =
            group.contains { dynamicMarks[$0.index] != nil } ? style.dynamicsRowHeight : 0
        let dynamicsAbove = notation == nil ? 0 : dynamicsHeight
        let rhythmTop = notationTop + notationRoom.above + notationRoom.below + dynamicsAbove
        let staffTop = rhythmTop + room.above + techniqueHeightTotal
        let hitsTop =
            rhythm == .onNumbers ? rhythmTop : staffTop - techniqueHeightTotal
        let rowTop = hitsTop + hitsHeight
        let harmonicRow = harmonicHeight > 0 ? rowTop...(rowTop + harmonicHeight) : nil
        let row =
            techniqueHeight > 0
            ? (rowTop + harmonicHeight)...(hitsTop + techniqueHeightTotal) : nil
        let stringYs = (0..<stringCount).map { staffTop + CGFloat($0) * style.stringSpacing }
        let digitHeight = CTFontGetCapHeight(fonts.fret)
        let touchHeight = CTFontGetCapHeight(fonts.harmonicTouch)
        var bars: [TabLayout.Bar] = []
        var frames: [NoteKey: NoteFrames] = [:]
        for placed in placedBars {
            let measured = placed.measured
            var notes: [TabLayout.NoteMark] = []
            for (column, (tick, position)) in zip(
                measured.columns, zip(measured.ticks, placed.positions))
            {
                for note in column {
                    let frame = CGRect(
                        x: placed.left + position - note.width / 2,
                        y: stringYs[note.string - 1] - digitHeight / 2, width: note.width,
                        height: digitHeight)
                    notes.append(.init(string: note.string, text: note.text, frame: frame))
                    let touch = note.touch.map {
                        CGRect(
                            x: frame.maxX + harmonicTouchGap, y: frame.midY - touchHeight / 2,
                            width: $0.width, height: touchHeight)
                    }
                    if let mark = note.touch, let touch {
                        notes.append(
                            .init(
                                string: note.string, text: mark.text, frame: touch, kind: .touchFret
                            ))
                    }
                    frames[NoteKey(bar: measured.index, tick: tick, string: note.string)] =
                        NoteFrames(fret: frame, touch: touch)
                }
            }
            let moments =
                placed.positions.isEmpty
                ? [TabLayout.Moment(tick: 0, x: placed.left + min(style.barLead, placed.width / 2))]
                : zip(measured.ticks, placed.positions).map {
                    TabLayout.Moment(tick: $0, x: placed.left + $1)
                }
            bars.append(
                .init(
                    index: measured.index, left: placed.left, right: placed.left + placed.width,
                    notes: notes, moments: moments, ticks: measured.length))
        }
        var (techniques, graces) = placeTechniques(
            placedBars, placed: bars, frames: frames, links: links, row: row, stringYs: stringYs,
            staffRight: x)
        if hasHarmonics, let row,
            !placeArtificialHarmonics(
                placedBars, row: row, harmonicRow: harmonicRow,
                sharesTechniqueRow: hasOtherTechniques, into: &techniques), !separateHarmonics
        {
            // Keep the regular row's height unless a mark actually occupies the AH span.
            return place(
                group, plans: plans, links: links, arriving: arriving, top: top,
                available: available, isFirstLine: isFirstLine, separateHarmonics: true)
        }
        if mostHits > 0 {
            placeHits(
                placedBars, y: hitsTop + stacked + style.thumpRowHeight / 2, into: &techniques)
            techniques.row = hitsTop...(techniques.row?.upperBound ?? rowTop)
        }
        let marks = placeMarks(
            plans, bars: placedBars, placed: bars, top: top, rows: rows, stringYs: stringYs,
            isFirstLine: isFirstLine, staffLeft: staffLeft)
        for (index, grace) in graces.enumerated() { bars[index].notes += grace }
        placeRightHand(
            placedBars, frames: frames, rows: extra, top: rowsTop,
            stringYs: stringYs, staffRight: x, into: &techniques)
        let notes = bars.flatMap(\.notes)
        // Strings stop around numbers, and around time signatures where they cross them.
        let signatures = marks.timeSignatures.map { $0.upper.union($0.lower) }
        let segments = (1...stringCount).map { string in
            let y = stringYs[string - 1]
            let numbers = notes.filter { $0.string == string }.map(\.frame)
            let fingers = techniques.fingers.filter { $0.string == string }.map(\.frame)
            let crossed = signatures.filter { y > $0.minY && y < $0.maxY }
            return Self.segments(
                from: staffLeft, to: x,
                avoiding: (numbers + fingers + crossed).map {
                    ($0.minX - style.lineClearance)...($0.maxX + style.lineClearance)
                })
        }
        let hasWords = group.contains { words[$0.index] != nil }
        var line = TabLayout.Line(
            top: top,
            height: staffTop - top
                + CGFloat(stringCount - 1) * style.stringSpacing + room.below + extra.mute
                + (dynamicsHeight - dynamicsAbove) + (hasWords ? style.lyricRowHeight : 0),
            staffLeft: staffLeft, staffRight: x, stringYs: stringYs, stringSegments: segments,
            bars: bars,
            labels: stringNames(at: stringYs)
                + barLabels(bars, top: labelTop, staffLeft: staffLeft))
        line.chordBaseline = chordBaseline(rowsTop: rowsTop, rows: extra)
        line.warningRow = warningHeight > 0 ? warningTop...notationTop : nil
        line.marks = marks
        line.techniques = techniques
        line.staff = placeStaff(
            placedBars, plans: plans, line: line, top: notationTop, room: notationRoom,
            rhythm: onStaff.rhythm, techniques: onStaff.techniques)
        if hasWords { line.lyrics = lyrics(bars, staffRight: x, bottom: top + line.height) }
        if dynamicsHeight > 0 {
            let wordsTop = top + line.height - (hasWords ? style.lyricRowHeight : 0)
            line.dynamics = dynamics(
                bars, left: staffLeft,
                top: (notation == nil ? wordsTop : rhythmTop) - dynamicsHeight)
        }
        if let rhythm {
            line.rhythm = rhythmMarks(rhythm, bars: placedBars, line: line)
        }
        return line
    }

    /// The parts of `left...right` outside every hole.
    static func segments(
        from left: CGFloat, to right: CGFloat, avoiding holes: [ClosedRange<CGFloat>]
    ) -> [ClosedRange<CGFloat>] {
        var result: [ClosedRange<CGFloat>] = []
        var x = left
        for hole in holes.sorted(by: { $0.lowerBound < $1.lowerBound }) where x < right {
            if hole.lowerBound > x { result.append(x...min(hole.lowerBound, right)) }
            x = max(x, hole.upperBound)
        }
        if x < right { result.append(x...right) }
        return result
    }

    /// e B G D A E (the top string in lower case), centred left of the strings.
    private func stringNames(at stringYs: [CGFloat]) -> [TabLayout.Label] {
        let capHeight = CTFontGetCapHeight(fonts.stringName)
        return zip(track.tuning.prefix(stringCount), stringYs).enumerated().map { index, pair in
            var name = SongOverview.noteName(Int(pair.0))
            if index == 0 { name = name.lowercased() }
            let width = TabFonts.width(name, font: fonts.stringName)
            let frame = CGRect(
                x: style.stringNamesWidth / 2 - width / 2, y: pair.1 - capHeight / 2,
                width: width, height: capHeight)
            return .init(kind: .stringName, text: name, frame: frame)
        }
    }

    /// A number over every bar; a section's name in bold after the number of its first bar.
    /// Numbers a long name would cover are left out.
    private func barLabels(
        _ bars: [TabLayout.Bar], top: CGFloat, staffLeft: CGFloat
    ) -> [TabLayout.Label] {
        let baseline = top + style.labelRowHeight - 7
        let numberHeight = CTFontGetCapHeight(fonts.label)
        let sectionHeight = CTFontGetCapHeight(fonts.section)
        var labels: [TabLayout.Label] = []
        var coveredUntil = -CGFloat.infinity
        for (position, bar) in bars.enumerated() {
            let text = "\(bar.index + 1)"
            let number = CGRect(
                x: position == 0 ? staffLeft : bar.left + 3, y: baseline - numberHeight,
                width: TabFonts.width(text, font: fonts.label), height: numberHeight)
            var after = number.minX
            if number.minX >= coveredUntil {
                labels.append(.init(kind: .barNumber, text: text, frame: number))
                after = number.maxX
            }
            guard let marker = song.measureHeaders[bar.index].marker else { continue }
            let name = SongOverview.sectionName(marker)
            let frame = CGRect(
                x: after + 6, y: baseline - sectionHeight,
                width: TabFonts.width(name, font: fonts.section), height: sectionHeight)
            labels.append(.init(kind: .sectionName, text: name, frame: frame))
            coveredUntil = frame.maxX + 8
        }
        return labels
    }
}
