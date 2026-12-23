import CoreGraphics
import TabKit

/// What techniques need on the staff before lines are broken: grace notes' pitches, and the room
/// beside each moment. In staff spaces.
extension LayoutBuilder {
    /// A grace note as the staff writes it.
    struct StaffGrace {
        var tick: Int
        var voice: Int
        var string: Int
        var place: Int
        var sign: StaffGlyph?
        var glyph: StaffGlyph
        var join: GraceJoin
        /// The fret goes up to the note.
        var rises: Bool
    }

    /// From one column of fretting-hand numbers to the next, and how far a slide in or out goes.
    static let fingerStep: CGFloat = 0.95
    static let slideReach: CGFloat = 1.2
    static let graceSignScale: CGFloat = 0.65

    /// Every note struck in a bar, in both voices.
    func struckNotes(bar index: Int, frets: [[[Int]]]) -> [PlayedNote] {
        zip(track.measures[index].voices, frets).enumerated().flatMap { voice, pair in
            var tick = 0
            var notes: [PlayedNote] = []
            for (beat, beatFrets) in zip(pair.0.beats, pair.1) where beat.status != 0 {
                if beat.status != 2 {
                    for (note, fret) in zip(beat.notes, beatFrets)
                    where (1...stringCount).contains(note.string) && note.value?.isTie != true {
                        notes.append(
                            .init(
                                voice: voice, tick: tick, end: tick + beat.ticks,
                                string: note.string, fret: fret, note: note, isWideVibrato: false))
                    }
                }
                tick += beat.ticks
            }
            return notes
        }
    }

    /// Adds a bar's techniques to its staff, with the room they take.
    func addTechniques(_ struck: [PlayedNote], to bar: inout StaffBar, key: StaffKey) {
        bar.struck = struck
        bar.graces = struck.compactMap { staffGrace($0, key: key) }
        for tick in Set(struck.map(\.tick)) {
            let here = struck.filter { $0.tick == tick }
            let slides = here.map { $0.note.effects?.slide ?? 0 }
            var need = bar.needs[tick] ?? (0, 0)
            let numbered = here.filter { $0.note.staffFinger(.left) != nil }
            let places = bar.heads.filter { head in
                head.tick == tick
                    && numbered.contains { $0.voice == head.voice && $0.string == head.string }
            }.map(\.place)
            if let furthest = Self.fingerColumns(places).values.max() {
                need.left += CGFloat(furthest + 1) * Self.fingerStep + 0.2
            }
            if slides.contains(where: { $0 & Self.slideInBits != 0 }) {
                need.left += Self.slideReach + 0.5
            }
            if slides.contains(where: { $0 & Self.slideOutBits != 0 }) {
                need.right += Self.slideReach + 0.5
            }
            let graces = bar.graces.filter { $0.tick == tick }
            need.left +=
                graces.map { grace in
                    let sign = grace.sign.map { $0.box.width * Self.graceSignScale + 0.15 } ?? 0
                    return Self.graceGap(grace.join) + grace.glyph.box.width + sign
                }.max() ?? 0
            bar.needs[tick] = need
        }
    }

    /// Between a grace note and what is before its note: more when something joins them.
    static func graceGap(_ join: GraceJoin) -> CGFloat {
        join == .slide || join == .hammer ? 0.9 : 0.35
    }

    private func staffGrace(_ struck: PlayedNote, key: StaffKey) -> StaffGrace? {
        guard let grace = struck.note.effects?.grace,
            track.tuning.indices.contains(struck.string - 1)
        else { return nil }
        let pitch = key.usualPitch(Int(track.tuning[struck.string - 1]) + Int(grace.fret) + 12)
        let isInKey = pitch.alteration == key.alteration(ofLetter: pitch.letter)
        return StaffGrace(
            tick: struck.tick, voice: struck.voice, string: struck.string, place: pitch.place,
            sign: isInKey ? nil : StaffGlyph(alteration: pitch.alteration),
            glyph: .grace(isSlashed: grace.flags & 0x02 == 0),
            join: GraceJoin(rawValue: grace.transition) ?? .plain,
            rises: struck.fret >= Int(grace.fret))
    }

    /// Columns for the numbers beside a chord, 0 nearest: neighbours stand further left.
    static func fingerColumns(_ places: [Int]) -> [Int: Int] {
        var last: [Int: Int] = [:]
        var columns: [Int: Int] = [:]
        for place in places.sorted(by: >) {
            var column = 0
            while let above = last[column], above - place < 2 { column += 1 }
            last[column] = place
            columns[place] = max(columns[place] ?? 0, column)
        }
        return columns
    }

    /// A slide's line needs some length between its two heads.
    func shareSlides(
        _ spacing: inout BarSpacing, with bar: StaffBar, index: Int, ticks: [Int], links: [Link]
    ) {
        for (position, (tick, next)) in zip(ticks, ticks.dropFirst()).enumerated() {
            let isSlid = links.contains {
                $0.kind == .slide && $0.from.bar == index && $0.to.bar == index
                    && $0.from.tick == tick && $0.to.tick == next
            }
            guard isSlid else { continue }
            let marks = (bar.needs[tick]?.right ?? 0) + (bar.needs[next]?.left ?? 0)
            let needed = (marks + 1.6) * style.staffSpace
            spacing.gaps[position].minimum = max(spacing.gaps[position].minimum, needed)
            spacing.gaps[position].natural = max(spacing.gaps[position].natural, needed)
        }
    }
}

extension Note {
    func staffFinger(_ hand: Technique.Hand) -> String? {
        fingering.flatMap { Finger(hand: hand, value: hand == .left ? $0.left : $0.right).label }
    }
}
