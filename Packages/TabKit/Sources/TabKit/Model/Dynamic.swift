/// How loud a note is, as .gp5 stores it: 1 ppp … 8 fff.
public enum Dynamic: Int8, CaseIterable, Sendable {
    case ppp = 1
    case pp, p, mp, mf, f, ff, fff

    /// Those offered in the panel and the menu.
    public static let offered: [Dynamic] = [.pp, .p, .mp, .mf, .f, .ff]

    public var label: String { String(describing: self) }
}

extension Note {
    /// What it plays at: f when the file stores nothing, as in playback; the nearest level when a
    /// damaged file stores an impossible one.
    var level: Dynamic { Dynamic(rawValue: min(8, max(1, dynamic ?? 6))) ?? .f }

    var isStruck: Bool { value?.isTie != true }
}

extension Beat {
    /// The notes plucked on it, not those held from before.
    var struckNotes: [Note] {
        status == 0 || status == 2 ? [] : notes.filter(\.isStruck)
    }
}

/// The start of a passage: the first moment played in the bar where its letter goes.
public struct DynamicMark: Equatable, Sendable {
    public var bar: Int
    public var tick: Int
    public var level: Dynamic
}

/// The letters on the page (S8.1, A): the melody's usual level, passage by passage. They are worked
/// out from the notes, never stored.
public enum DynamicMarks {
    /// What a new letter costs, in notes that are one level away from the letter in force. The
    /// user's songs get the approved letters with anything from 2 to 4; 2 shows the most.
    private static let changeCost = 2

    /// The level that is closest to all of these together; the softer of two that are as close.
    static func usual(_ levels: [Dynamic]) -> Dynamic? {
        guard !levels.isEmpty else { return nil }
        return Dynamic.allCases.min { distance($0, levels) < distance($1, levels) }
    }

    private static func distance(_ level: Dynamic, _ levels: [Dynamic]) -> Int {
        levels.reduce(0) { $0 + abs(Int($1.rawValue) - Int(level.rawValue)) }
    }

    /// Letters change only at bar lines, where the new level fits the notes better by more than a
    /// letter costs. In a song with no melody the thumb decides.
    public static func marks(in track: Track) -> [DynamicMark] {
        func levels(_ voice: Int) -> [[Dynamic]] {
            track.measures.map { measure in
                guard measure.voices.indices.contains(voice) else { return [] }
                return measure.voices[voice].beats.flatMap { $0.struckNotes.map(\.level) }
            }
        }
        var bars = levels(0)
        if bars.allSatisfy(\.isEmpty) { bars = levels(1) }
        guard !bars.allSatisfy(\.isEmpty) else { return [] }

        // For each bar and each level it could have: the least cost so far (distance, then number
        // of letters), and the level of the bar before that gives it.
        typealias Cost = (distance: Int, letters: Int)
        let all = Dynamic.allCases
        var costs: [Cost] = all.map { (distance($0, bars[0]), 0) }
        var steps: [[Int]] = []
        for bar in bars.dropFirst() {
            let best = costs.indices.min { costs[$0] < costs[$1] } ?? 0
            let changed: Cost = (costs[best].distance + changeCost, costs[best].letters + 1)
            steps.append(costs.indices.map { costs[$0] <= changed ? $0 : best })
            costs = costs.enumerated().map { index, stayed in
                let least = stayed <= changed ? stayed : changed
                return (least.distance + distance(all[index], bar), least.letters)
            }
        }
        var level = costs.indices.min { costs[$0] < costs[$1] } ?? 0
        var chosen = [level]
        for step in steps.reversed() {
            level = step[level]
            chosen.append(level)
        }
        chosen.reverse()

        var marks: [DynamicMark] = []
        for (bar, level) in chosen.enumerated()
        where !bars[bar].isEmpty && marks.last?.level != all[level] {
            marks.append(
                DynamicMark(
                    bar: bar, tick: firstMoment(of: track.measures[bar]), level: all[level]))
        }
        return marks
    }

    /// Where either voice first plays something.
    private static func firstMoment(of measure: Measure) -> Int {
        measure.voices.compactMap { voice -> Int? in
            var tick = 0
            for beat in voice.beats where beat.status != 0 {
                if !beat.struckNotes.isEmpty { return tick }
                tick += beat.ticks
            }
            return nil
        }.min() ?? 0
    }
}
