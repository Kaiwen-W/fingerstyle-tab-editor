import CoreGraphics
import TabKit

/// What the staff's rhythm needs to know before lines are broken: which notes share a beam, which
/// way stems point, and the room it takes beside each moment. In staff spaces.
extension LayoutBuilder {
    /// One beat of one voice on the staff.
    struct StaffEvent {
        var tick: Int
        var ticks: Int
        var voice: Int
        /// As stored: -2 semibreve, -1 minim, 0 crotchet, 1 quaver…
        var duration: Int8
        var isDotted: Bool
        var tuplet: (enters: Int, times: Int)
        var isRest: Bool
        /// Strings held from before.
        var held: [Int]
        /// Quavers and shorter: which beam it hangs on, numbered through the bar. Alone on its
        /// beam it has a flag instead.
        var run: Int?
        var stemUp = true
    }

    /// The shortest a tie is drawn.
    static let shortestTie: CGFloat = 1.2
    static let stemThickness: CGFloat = 0.12
    static let dotGap: CGFloat = 0.3

    /// A bar's beats for the staff, given its notes and where its beam groups end.
    static func staffEvents(
        _ notes: [StaffNotes.Beat], voices: [[MeasuredBar.Beat]], beamGroupEnds: [Int]
    ) -> [StaffEvent] {
        var events: [StaffEvent] = []
        var run = 0
        for (voice, beats) in voices.enumerated() {
            // Neighbours in one beam group share a beam; a rest or a longer note ends it.
            var openGroup: Int?
            for beat in beats {
                let isEmpty =
                    notes.first { $0.voice == voice && $0.tick == beat.tick }?.notes.isEmpty ?? true
                var event = StaffEvent(
                    tick: beat.tick, ticks: beat.ticks, voice: voice, duration: beat.duration,
                    isDotted: beat.isDotted, tuplet: beat.tuplet, isRest: beat.isRest || isEmpty,
                    held: beat.held)
                if !event.isRest && event.duration >= 1 {
                    let group =
                        beamGroupEnds.firstIndex { beat.tick < $0 } ?? beamGroupEnds.count
                    if openGroup != group { run += 1 }
                    openGroup = group
                    event.run = run
                } else {
                    openGroup = nil
                }
                events.append(event)
            }
        }
        // Two voices point away from each other. Alone, a voice points towards the middle line,
        // and notes on one beam go together.
        let hasTwoVoices = Set(events.map(\.voice)).count > 1
        for index in events.indices {
            let event = events[index]
            guard !hasTwoVoices else {
                events[index].stemUp = event.voice == 0
                continue
            }
            let together = events.filter {
                $0.tick == event.tick || (event.run != nil && $0.run == event.run)
            }.map(\.tick)
            let places = notes.filter { together.contains($0.tick) }.flatMap(\.notes)
                .map(\.pitch.place)
            events[index].stemUp = 4 - (places.min() ?? 4) > (places.max() ?? 4) - 4
        }
        return events
    }

    /// Adds the room that rests, flags and dots take.
    static func addRhythmRoom(to bar: inout StaffBar) {
        for event in bar.events {
            var need = bar.needs[event.tick] ?? (0, 0)
            if event.isRest {
                let half = StaffGlyph.rest(event.duration).box.width / 2
                need.left = max(need.left, half)
                need.right = max(
                    need.right,
                    half + (event.isDotted ? dotGap + StaffGlyph.dot.box.width : 0))
            } else {
                let together = bar.heads.filter { $0.tick == event.tick }
                let own = together.filter { $0.voice == event.voice }
                let isAlone = bar.events.filter { $0.run == event.run }.count == 1
                if event.run != nil, isAlone {
                    let stem =
                        event.stemUp
                        ? (own.map(\.right).min() ?? 0) - stemThickness
                        : own.map(\.left).max() ?? 0
                    let flag = StaffGlyph.flag(event)
                    need.right = max(need.right, stem + flag.box.width)
                }
                if event.isDotted {
                    need.right = max(
                        need.right,
                        (together.map(\.right).max() ?? 0) + dotGap + StaffGlyph.dot.box.width)
                }
            }
            bar.needs[event.tick] = need
        }
    }

    /// Ties between whole chords can't all find a free side, so those get room for a short arc.
    func shareTies(_ spacing: inout BarSpacing, with bar: StaffBar, ticks: [Int]) {
        for (index, (tick, next)) in zip(ticks, ticks.dropFirst()).enumerated() {
            let isTied = bar.events.contains { event in
                event.tick == next && !event.isRest && event.held.count > 1
                    && bar.heads.contains {
                        $0.tick == tick && $0.voice == event.voice
                            && event.held.contains($0.string)
                    }
            }
            guard isTied else { continue }
            let marks = (bar.needs[tick]?.right ?? 0) + (bar.needs[next]?.left ?? 0)
            let needed = (marks + Self.shortestTie + 0.2) * style.staffSpace
            spacing.gaps[index].minimum = max(spacing.gaps[index].minimum, needed)
            spacing.gaps[index].natural = max(spacing.gaps[index].natural, needed)
        }
    }

    // MARK: Ties

    /// A held note and the note it continues.
    struct StaffTie {
        var string: Int
        var from: StaffRhythm.Beat
        var to: StaffRhythm.Beat
    }

    /// Every tie of the track: a held note continues the last note on its string in its voice.
    static func staffTies(_ notes: StaffNotes) -> [StaffTie] {
        struct Place: Hashable {
            var voice: Int
            var string: Int
        }
        var last: [Place: StaffRhythm.Beat] = [:]
        var ties: [StaffTie] = []
        for (bar, beats) in notes.bars.enumerated() {
            for beat in beats.sorted(by: { ($0.voice, $0.tick) < ($1.voice, $1.tick) }) {
                let here = StaffRhythm.Beat(bar: bar, tick: beat.tick, voice: beat.voice)
                for note in beat.notes {
                    let place = Place(voice: beat.voice, string: note.string)
                    if note.isHeld, let from = last[place] {
                        ties.append(.init(string: note.string, from: from, to: here))
                    }
                    last[place] = here
                }
            }
        }
        return ties
    }
}

extension StaffGlyph {
    static func flag(_ event: LayoutBuilder.StaffEvent) -> StaffGlyph {
        event.stemUp ? .flagUp(Int(event.duration)) : .flagDown(Int(event.duration))
    }

    /// Where a stem meets this head: this far above its middle on the right side, and as far
    /// below it on the left.
    var stemAnchor: CGFloat {
        switch self {
        case .deadHead: 0.444
        case .halfDiamond, .blackDiamond: 0
        default: 0.168
        }
    }

    /// How far this flag's own zero is from the end of its stem.
    var flagAnchor: CGFloat {
        switch self {
        case .flagUp(let count): [-0.04, -0.088, 0.376, 1.172][min(max(count, 1), 4) - 1]
        case .flagDown(let count): [0.132, 0.128, -0.448, -1.244][min(max(count, 1), 4) - 1]
        default: 0
        }
    }
}
